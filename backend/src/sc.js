'use strict';

/**
 * Module HSCS (Hedera Smart Contract Service) : contrat CarChain (auto.sol).
 *
 * Toutes les ecritures sont "best-effort" : un echec est retourne au caller
 * qui le LOGGE sans jamais rejeter la requete API (meme philosophie que
 * HTS_AUTO_MINT). Rien n'est soumis si :
 *   - CARCHAIN_CONTRACT_ADDRESS est absent, ou
 *   - RELAYER_MODE != live (mode mock = aucune transaction reelle).
 *
 * Roles on-chain :
 *   - operateur : registerCar / postAd / removeAd (le vendeur)
 *   - acheteur  : buyCar — le contrat exige buyer != seller, donc un second
 *                 compte (HEDERA_BUYER_ID / HEDERA_BUYER_KEY) est necessaire.
 *
 * Les cles restent exclusivement dans backend/.env (jamais dans Flutter).
 */

const { ethers } = require('ethers');
const { parsePrivateKey } = require('./hedera');

/** ABI minimal de CarChain — seules les entrees utilisees par le backend. */
const ABI = [
  'function registerCar(string vin, string brand, string model, string color, string fuelType, string transmission, string bodyType, uint16 horsePower, uint16 year)',
  'function postAd(string vin, uint256 price, uint256 mileage, string phone, string description, string image, string email)',
  'function removeAd(string vin)',
  'function buyCar(string vin, uint256 price)',
  'function getCurrentOwner(string vin) view returns (address)',
  'function carAds(string vin) view returns (uint256 price, string phone, uint256 mileage, string description, string image, bool isActive, address seller, string email)',
  'event CarSold(string vin, address seller, address buyer, uint256 price, uint256 timestamp)',
];

let provider = null;
const wallets = new Map();

function getProvider(config) {
  if (!provider) {
    // batchMaxCount:1 — Hashio rejette eth_getLogs "as part of batch requests"
    // (cf. chainListener.js). On applique la meme regle ici par coherence.
    provider = new ethers.JsonRpcProvider(config.chain.rpcUrl, config.chain.chainId, {
      batchMaxCount: 1,
      batchStallTime: 0,
    });
  }
  return provider;
}

function scError(code, message) {
  const err = new Error(message);
  err.code = code;
  return err;
}

function getWallet(config, role = 'operator') {
  const key = role === 'buyer' ? config.hedera.buyerKey : config.hedera.operatorKey;
  const id = role === 'buyer' ? config.hedera.buyerId : config.hedera.operatorId;
  if (!key) {
    throw scError(
      'SC_NO_KEY',
      role === 'buyer'
        ? 'Compte acheteur non configure (HEDERA_BUYER_ID / HEDERA_BUYER_KEY dans .env).'
        : 'Operateur Hedera non configure.',
    );
  }
  const cacheKey = `${role}:${id}`;
  if (!wallets.has(cacheKey)) {
    // Cle ECDSA/secp256k1 exigee par l'EVM (HSCS).
    const priv = parsePrivateKey(key, 'ecdsa');
    const raw = Buffer.from(priv.toBytesRaw()).toString('hex');
    wallets.set(cacheKey, new ethers.Wallet(`0x${raw}`, getProvider(config)));
  }
  return wallets.get(cacheKey);
}

function getContract(config, role = 'operator') {
  if (!config.hedera.contractAddress) {
    throw scError('SC_NOT_CONFIGURED', 'CARCHAIN_CONTRACT_ADDRESS absent : ecriture CarChain desactivee.');
  }
  if (config.relayer.mode !== 'live') {
    throw scError('SC_MOCK', 'RELAYER_MODE != live : ecriture CarChain desactivee (mode mock).');
  }
  return new ethers.Contract(config.hedera.contractAddress, ABI, getWallet(config, role));
}

/** Resultat neutre quand le module est inactif (pas une erreur). */
function skipped(reason) {
  return { status: 'SKIPPED', txHash: null, blockNumber: null, reason };
}

/**
 * Soumet une transaction et attend la confirmation.
 * Au-delà de waitMs : retourne SUBMITTED (la tx part quand meme, non perdue).
 */
async function send(fn, waitMs = 30000) {
  const tx = await fn();
  let receipt;
  try {
    receipt = await Promise.race([
      tx.wait(1),
      new Promise((_, reject) =>
        setTimeout(() => reject(scError('SC_TIMEOUT', 'timeout confirmation tx')), waitMs),
      ),
    ]);
  } catch (err) {
    if (err.code === 'SC_TIMEOUT') {
      return { status: 'SUBMITTED', txHash: tx.hash, blockNumber: null };
    }
    throw err;
  }
  if (receipt.status !== 1) throw scError('SC_REVERTED', `transaction reversee: ${tx.hash}`);
  return { status: 'CONFIRMED', txHash: tx.hash, blockNumber: receipt.blockNumber };
}

/** Le module peut-il soumettre des tx ? (pour les logs au demarrage) */
function isConfigured(config) {
  return Boolean(config.hedera.contractAddress && config.relayer.mode === 'live');
}

/** registerCar — enregistre la voiture sur le contrat (operateur = fabricant/proprietaire initial). */
async function registerCar(config, car) {
  if (!config.hedera.contractAddress) return skipped('contract_absent');
  if (config.relayer.mode !== 'live') return skipped('mode_mock');
  if (!car || !car.vin) return skipped('vin_absent');
  const contract = getContract(config, 'operator');
  return send(() =>
    contract.registerCar(
      String(car.vin),
      String(car.brand || ''),
      String(car.model || ''),
      String(car.color || ''),
      String(car.fuel || car.fuelType || ''),
      String(car.transmission || ''),
      String(car.bodyType || ''),
      Number(car.hp || car.horsePower || 0),
      Number(car.year || 0),
    ),
  );
}

/** postAd — publie l'annonce sur le contrat (exige phone non vide, cf. auto.sol). */
async function postAd(config, ad) {
  if (!config.hedera.contractAddress) return skipped('contract_absent');
  if (config.relayer.mode !== 'live') return skipped('mode_mock');
  if (!ad || !ad.vin) return skipped('vin_absent');
  if (!ad.phone) throw scError('SC_INVALID', 'postAd: phone requis par le contrat ("No phone").');
  const contract = getContract(config, 'operator');
  return send(() =>
    contract.postAd(
      String(ad.vin),
      BigInt(Math.round(Number(ad.price || 0))),
      BigInt(Math.round(Number(ad.mileage || 0))),
      String(ad.phone),
      String(ad.description || ad.desc || ''),
      String(ad.image || ''),
      String(ad.sellerEmail || ad.email || ''),
    ),
  );
}

/** removeAd — retire l'annonce sur le contrat. */
async function removeAd(config, vin) {
  if (!config.hedera.contractAddress) return skipped('contract_absent');
  if (config.relayer.mode !== 'live') return skipped('mode_mock');
  if (!vin) return skipped('vin_absent');
  const contract = getContract(config, 'operator');
  return send(() => contract.removeAd(String(vin)));
}

/**
 * buyCar — achat on-chain (compte acheteur).
 * Declenche l'evenement CarSold que le chainListener detecte ensuite
 * (HCS + payout via relayer.handleCarSold). Jamais appele par la route
 * en direct : c'est le listener qui traite, pour rester idempotent.
 */
async function buyCar(config, { vin, price }) {
  if (!config.hedera.contractAddress) return skipped('contract_absent');
  if (config.relayer.mode !== 'live') return skipped('mode_mock');
  if (!vin) return skipped('vin_absent');
  const contract = getContract(config, 'buyer');
  return send(() => contract.buyCar(String(vin), BigInt(Math.round(Number(price || 0)))));
}

/** Lecture (mirror-free, via RPC) : proprietaire actuel d'un VIN. */
async function readOwner(config, vin) {
  if (!config.hedera.contractAddress) return null;
  const contract = new ethers.Contract(config.hedera.contractAddress, ABI, getProvider(config));
  const owner = await contract.getCurrentOwner(String(vin));
  return owner === ethers.ZeroAddress ? null : owner;
}

/** Ferme le provider (scripts) pour que le process sorte proprement. */
function destroy() {
  try {
    if (provider && typeof provider.destroy === 'function') provider.destroy();
  } catch {
    /* ignore */
  }
  provider = null;
  wallets.clear();
}

module.exports = {
  ABI,
  isConfigured,
  registerCar,
  postAd,
  removeAd,
  buyCar,
  readOwner,
  destroy,
};
