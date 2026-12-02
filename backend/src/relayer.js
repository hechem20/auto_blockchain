'use strict';

/**
 * Service de relayer : ecoute CarSold sur Hedera (HSCS) -> execute sur Hedera.
 *
 * Mode "mock"  : aucune transaction Hedera reelle, le relevement est trace.
 * Mode "live"  : soumission HCS (topic) + transfert HBAR sur Hedera.
 */

const { loadConfig } = require('./config');
const hedera = require('./hedera');
const { Store } = require('./store');

const config = loadConfig();
const store = new Store();

const SALE_STATUS = {
  PENDING: 'PENDING',
  CONFIRMED: 'CONFIRMED',
  FAILED: 'FAILED',
};

function buildSaleId(vin, buyer) {
  return `${String(vin).toLowerCase()}-${String(buyer).toLowerCase()}`;
}

function buildRecord(vin, seller, buyer, price, ev) {
  const amountHbar = Math.round(Number(price) * config.hedera.hbarPerPriceUnit);
  return {
    saleId: buildSaleId(vin, buyer),
    vin: String(vin).toLowerCase(),
    seller: String(seller),
    buyer: String(buyer),
    price: Number(price),
    amountHbar,
    chain: {
      txHash: ev.txHash,
      blockNumber: ev.blockNumber,
      logIndex: ev.logIndex,
      saleDate: Number(ev.timestamp),
    },
    status: SALE_STATUS.PENDING,
    hedera: { mode: config.relayer.mode, hcs: null, payout: null },
    error: null,
    createdAt: Date.now(),
    updatedAt: Date.now(),
  };
}

async function resolvePayoutAccount(seller) {
  const accounts = (config.hedera.payoutAccounts || []).filter(
    (a) => a.ethereumAddress && a.accountId,
  );
  if (accounts.length > 0) {
    const found = accounts.find((a) => a.ethereumAddress.toLowerCase() === String(seller).toLowerCase());
    if (found) return found.accountId;
  }
  // Par defaut le relayer (opereur) detient les fonds ; on peut etendre via HEDERA_PAYOUT_ACCOUNTS.
  return config.hedera.operatorId;
}

/**
 * Soumission on Hedera (HCS + transfert). Retourne { hcs, payout, error }.
 */
async function executeHedera(record) {
  const base = {
    hcs: null,
    payout: null,
    error: null,
  };

  if (record.hedera.mode === 'mock') {
    return {
      ...base,
      hcs: { status: 'MOCKED' },
      payout: { status: 'MOCKED', amountHbar: record.amountHbar },
    };
  }

  const message = {
    saleId: record.saleId,
    vin: record.vin,
    seller: record.seller,
    buyer: record.buyer,
    price: record.price,
    chainTxHash: record.chain.txHash,
  };

  const topicId = config.hedera.topicId;
  const useHcs = Boolean(topicId);

  let hcs = null;
  if (useHcs) {
    const topicResult = await hedera.submitTopicMessage(config, {
      topicId,
      message,
      memo: `sale:${record.chain.txHash}`,
    });
    if (topicResult.status !== 'SUCCESS') {
      throw new Error(`HCS submission failed: ${topicResult.transactionId}`);
    }
    hcs = {
      status: 'CONFIRMED',
      transactionId: topicResult.transactionId,
      hashscanUrl: topicResult.hashscanUrl,
      submittedAt: Date.now(),
    };
  }

  const recipient = await resolvePayoutAccount(record.seller);
  const payout = await hedera.transferHbar(config, {
    toAccountId: recipient,
    amountHbar: record.amountHbar,
    memo: `sale:${record.chain.txHash}`,
  });

  if (payout.status !== 'SUCCESS') {
    throw new Error(`HBAR transfer failed: ${payout.transactionId}`);
  }

  return {
    ...base,
    hcs: useHcs ? hcs : { status: 'SKIPPED' },
    payout: { status: 'CONFIRMED', transactionId: payout.transactionId, hashscanUrl: payout.hashscanUrl, amountHbar: record.amountHbar, submittedAt: Date.now() },
  };
}

async function handleCarSold(ev) {
  const saleId = buildSaleId(ev.vin, ev.buyer);
  const existing = store.getSale(saleId);

  const record = existing
    ? { ...existing, chain: { ...(existing.chain || {}) } }
    : buildRecord(ev.vin, ev.seller, ev.buyer, ev.price, ev);

  record.saleId = saleId;
  record.vin = String(ev.vin).toLowerCase();
  record.seller = String(ev.seller);
  record.buyer = String(ev.buyer);
  record.price = Number(ev.price);
  record.amountHbar = Math.round(Number(ev.price) * config.hedera.hbarPerPriceUnit);
  record.chain = {
    txHash: ev.txHash,
    blockNumber: ev.blockNumber,
    logIndex: ev.logIndex,
    saleDate: Number(ev.timestamp),
  };
  record.updatedAt = Date.now();

  try {
    const result = await executeHedera(record);
    record.hedera = { ...record.hedera, ...result };
    record.status = SALE_STATUS.CONFIRMED;
    record.error = null;
  } catch (err) {
    record.hedera = { ...record.hedera, error: err.message, payout: record.hedera?.payout || null, hcs: record.hedera?.hcs || null };
    record.status = SALE_STATUS.FAILED;
    record.error = err.message;
  }

  store.saveSale(record);
  return record;
}

async function retrySale(saleId) {
  const record = store.getSale(saleId);
  if (!record) {
    const err = new Error('Sale not found');
    err.code = 'SALE_NOT_FOUND';
    throw err;
  }
  record.status = SALE_STATUS.PENDING;
  record.error = null;
  record.updatedAt = Date.now();
  store.saveSale(record);

  const ev = {
    vin: record.vin,
    seller: record.seller,
    buyer: record.buyer,
    price: BigInt(Math.round(record.price)),
    timestamp: BigInt(record.chain?.saleDate || 0),
    txHash: record.chain?.txHash || '',
    blockNumber: record.chain?.blockNumber || 0,
    logIndex: record.chain?.logIndex || 0,
  };
  const result = await handleCarSold(ev);
  return result;
}

/**
 * Publie un evenement du cycle de vie (HCS) : traçabilité ventes,
 * réparations, propriétaires, annonces. Jamais rejetant (log si échec).
 */
async function publishLifecycle(event) {
  const base = { status: 'SKIPPED', transactionId: null, hashscanUrl: null };
  if (!config.hedera.configured || !config.hedera.topicId) return base;
  if (config.relayer.mode === 'mock') return { ...base, status: 'MOCKED' };
  try {
    const result = await hedera.submitTopicMessage(config, {
      topicId: config.hedera.topicId,
      message: event,
      memo: `${event.type || 'lifecycle'}:${event.vin || ''}`.slice(0, 100),
    });
    if (result.status !== 'SUCCESS') {
      console.error(`[relayer] HCS lifecycle ${event.type} failed: ${result.transactionId}`);
      return { ...base, status: 'FAILED' };
    }
    return { status: 'CONFIRMED', transactionId: result.transactionId, hashscanUrl: result.hashscanUrl };
  } catch (err) {
    console.error(`[relayer] HCS lifecycle ${event.type}:`, err.message);
    return { ...base, status: 'FAILED' };
  }
}

function getStats() {
  const sales = Object.values(store.data.sales || {});
  const confirmed = sales.filter((s) => s.status === SALE_STATUS.CONFIRMED).length;
  const failed = sales.filter((s) => s.status === SALE_STATUS.FAILED).length;
  const pending = sales.filter((s) => s.status === SALE_STATUS.PENDING).length;
  const processedEvents = Object.keys(store.data.processed || {}).length;

  return {
    eventsProcessed: processedEvents,
    salesDetected: sales.length,
    salesConfirmed: confirmed,
    salesFailed: failed,
    salesPending: pending,
    lastSale: sales.length > 0 ? sales.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))[0] : null,
  };
}

module.exports = {
  store,
  handleCarSold,
  retrySale,
  publishLifecycle,
  getStats,
  SALE_STATUS,
  buildSaleId,
};
