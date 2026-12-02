'use strict';

/**
 * Listener CarSold sur Hedera (HSCS via JSON-RPC relay, ex: Hashio).
 *
 * Remplace l'ancien listener Ganache : polling des logs du contrat CarChain
 * deposes sur Hedera Testnet, reprise via curseur persistant (store).
 */

const { ethers } = require('ethers');
const { loadConfig } = require('./config');

const CARCHAIN_ABI = [
  'event CarSold(string vin, address indexed seller, address indexed buyer, uint256 price, uint256 timestamp)',
];

const iface = new ethers.Interface(CARCHAIN_ABI);

/** Convertit un log on-chain en evenement normalise pour le relayer. */
function normalizeLog(log) {
  const parsed = iface.parseLog({ topics: log.topics, data: log.data });
  if (!parsed) return null;
  return {
    vin: parsed.args.vin,
    seller: parsed.args.seller,
    buyer: parsed.args.buyer,
    price: parsed.args.price,
    timestamp: parsed.args.timestamp,
    txHash: log.transactionHash,
    blockNumber: log.blockNumber,
    logIndex: log.index,
  };
}

function eventKey(ev) {
  return `${ev.txHash}:${ev.logIndex}`;
}

/**
 * Cree un listener pollant les evenements CarSold.
 * options : { config, store, onCarSold, pollIntervalMs, lookbackBlocks, chunkSize }
 */
function createListener(options = {}) {
  const config = options.config || loadConfig();
  const store = options.store;
  const onCarSold = options.onCarSold || (() => {});
  const pollIntervalMs = options.pollIntervalMs || config.relayer.pollIntervalMs;
  const confirmations = Math.max(0, Number(config.chain.confirmations) || 1);
  const lookbackBlocks = options.lookbackBlocks || 5000;
  const chunkSize = options.chunkSize || 500;

  let timer = null;
  let polling = false;
  let provider = null;
  let contract = null;

  async function poll() {
    if (polling || !contract) return;
    polling = true;
    try {
      const latest = await provider.getBlockNumber();
      const safe = latest - confirmations;
      if (safe < 0) return;

      const cursor = store.getCursor();
      let from = cursor.blockNumber > 0 ? cursor.blockNumber + 1 : Math.max(0, safe - lookbackBlocks);
      if (from > safe) return;

      for (let start = from; start <= safe; start += chunkSize) {
        const end = Math.min(start + chunkSize - 1, safe);
        const logs = await contract.queryFilter('CarSold', start, end);
        for (const log of logs) {
          const ev = normalizeLog(log);
          if (!ev) continue;
          const key = eventKey(ev);
          if (store.isProcessed(key)) continue;
          try {
            await onCarSold(ev);
            store.markProcessed(key);
          } catch (err) {
            console.error(`[relayer] erreur traitement ${key}:`, err.message);
          }
        }
        store.setCursor({ blockNumber: end, blockHash: null });
      }
    } catch (err) {
      console.error('[relayer] erreur de polling:', err.message);
    } finally {
      polling = false;
    }
  }

  function start() {
    const address = config.hedera.contractAddress;
    if (!address) {
      console.log('[relayer] CARCHAIN_CONTRACT_ADDRESS non defini : ecoute CarSold desactivee.');
      return () => {};
    }

    // batchMaxCount:1 -> une requete par appel. Hashio rejette eth_getLogs
    // "as part of batch requests" (code -32007), donc pas de regroupement.
    provider = new ethers.JsonRpcProvider(config.chain.rpcUrl, config.chain.chainId, {
      batchMaxCount: 1,
      batchStallTime: 0,
    });
    contract = new ethers.Contract(address, CARCHAIN_ABI, provider);
    console.log(
      `[relayer] ecoute CarSold sur ${config.chain.rpcUrl} (chainId ${config.chain.chainId}, contrat ${address}, confirmations ${confirmations})`,
    );

    timer = setInterval(poll, pollIntervalMs);
    if (typeof timer.unref === 'function') timer.unref();
    poll();

    return () => {
      if (timer) clearInterval(timer);
      timer = null;
      contract = null;
      if (provider && typeof provider.destroy === 'function') provider.destroy();
      provider = null;
    };
  }

  return { start, poll, stop: () => {} };
}

module.exports = { createListener, normalizeLog, CARCHAIN_ABI, eventKey };
