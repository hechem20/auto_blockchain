'use strict';

/**
 * Hedera Token Service (HTS) : un NFT unique par voiture.
 *
 * Lecture  : mirror node REST (aucune cle privee, gratuit).
 * Ecriture : SDK Hedera via buildClient (cle privee UNIQUEMENT ici).
 *
 * Le metadata d'un NFT Hedera est limite a 100 octets : on stocke donc un
 * JSON compact { vin, brand, model } plutot que le dossier complet.
 */

const {
  TokenCreateTransaction,
  TokenMintTransaction,
  TransferTransaction,
  NftId,
  TokenId,
  AccountId,
  TokenType,
  TokenSupplyType,
} = require('@hashgraph/sdk');

const { HederaConfigError, HederaValidationError, buildClient } = require('./hedera');
const { normalizeTokenId, normalizeAccountId } = require('./config');

/** Limite HTS par NFT (octets). */
const MAX_METADATA_BYTES = 100;

function requireConfigured(config) {
  if (!config || !config.hedera || !config.hedera.configured) {
    throw new HederaConfigError(
      'Hedera non configure. Renseignez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY dans backend/.env.',
    );
  }
}

function hashscanTokenUrl(network, tokenId) {
  return `${network.hashscan}/token/${tokenId}`;
}

function hashscanNftUrl(network, tokenId, serial) {
  return `${network.hashscan}/token/${tokenId}/${serial}`;
}

/**
 * Construit le metadata compact d'un NFT vehicule.
 * Retourne un Buffer UTF-8 <= 100 octets, sinon HederaValidationError.
 */
function buildNftMetadata(car = {}) {
  const vin = String(car.vin || '').trim().toUpperCase();
  if (!vin) throw new HederaValidationError('vin requis pour le metadata du NFT.');

  const compact = { vin };
  if (car.brand) compact.b = String(car.brand).trim().slice(0, 20);
  if (car.model) compact.m = String(car.model).trim().slice(0, 20);

  let buf = Buffer.from(JSON.stringify(compact), 'utf8');
  if (buf.length > MAX_METADATA_BYTES) {
    // On retire les champs optionnels, le VIN est non negociable.
    buf = Buffer.from(JSON.stringify({ vin }), 'utf8');
  }
  if (buf.length > MAX_METADATA_BYTES) {
    throw new HederaValidationError(
      `Metadata NFT trop long (${buf.length} octets, max ${MAX_METADATA_BYTES}).`,
    );
  }
  return buf;
}

/** Parse le metadata d'un NFT en objet JS (best effort). */
function parseNftMetadata(raw) {
  if (raw == null) return null;
  let text;
  if (Buffer.isBuffer(raw) || raw instanceof Uint8Array) {
    text = Buffer.from(raw).toString('utf8');
  } else {
    text = String(raw);
    // Le mirror node renvoie du base64.
    try {
      const decoded = Buffer.from(text, 'base64').toString('utf8');
      if (decoded.startsWith('{')) text = decoded;
    } catch {
      /* on garde le texte brut */
    }
  }
  try {
    const parsed = JSON.parse(text);
    return {
      vin: parsed.vin || null,
      brand: parsed.b || null,
      model: parsed.m || null,
      raw: parsed,
    };
  } catch {
    return { vin: null, brand: null, model: null, raw: { text } };
  }
}

/** GET mirror node, timeout 8s. */
async function mirrorGet(config, path) {
  const base = String(config.network.mirrorNode).replace(/\/$/, '');
  const res = await fetch(`${base}${path}`, { signal: AbortSignal.timeout(8000) });
  if (res.status === 404) {
    throw new HederaValidationError(
      'Ressource introuvable sur le mirror node (404). '
        + 'Apres une ecriture, comptez 2-5 s d\'indexation avant la lecture.',
    );
  }
  if (!res.ok) {
    throw new HederaValidationError(`Mirror node indisponible (HTTP ${res.status}).`);
  }
  return res.json();
}

/**
 * Cree la collection NFT des vehicules (une seule fois).
 * Admin/supply key = cle operateur : le backend peut mint/transferer.
 */
async function createNftCollection(
  config,
  { name = 'AutoLedger Vehicles', symbol = 'ALCAR', memo = 'AutoLedger vehicle NFTs', maxSupply = 100000 } = {},
) {
  requireConfigured(config);
  const { client, key } = buildClient(config);

  const tx = new TokenCreateTransaction()
    .setTokenName(String(name).slice(0, 100))
    .setTokenSymbol(String(symbol).slice(0, 10))
    .setTokenType(TokenType.NonFungibleUnique)
    .setSupplyType(TokenSupplyType.Finite)
    .setMaxSupply(Number(maxSupply))
    .setTreasuryAccountId(AccountId.fromString(config.hedera.operatorId))
    .setAdminKey(key)
    .setSupplyKey(key)
    .setTokenMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const tokenId = receipt.tokenId.toString();

  return {
    tokenId,
    transactionId: response.transactionId.toString(),
    hashscanUrl: hashscanTokenUrl(config.network, tokenId),
  };
}

/** Frappe le NFT d'une voiture. Retourne le numero de serie. */
async function mintVehicleNft(config, { tokenId, car, memo = '' } = {}) {
  requireConfigured(config);
  const tid = normalizeTokenId(tokenId);
  if (!tid) {
    throw new HederaValidationError('HTS_TOKEN_ID invalide. Format attendu: 0.0.1234567.');
  }

  const metadata = buildNftMetadata(car || {});
  const { client } = buildClient(config);

  const tx = new TokenMintTransaction().setTokenId(TokenId.fromString(tid)).addMetadata(metadata);
  if (memo) tx.setTransactionMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const serials = (receipt.serials || []).map((s) => Number(s));
  const serial = serials[0] ?? null;

  return {
    tokenId: tid,
    serial,
    transactionId: response.transactionId.toString(),
    status: receipt.status.toString(),
    metadata: metadata.toString('utf8'),
    hashscanUrl: serial != null ? hashscanNftUrl(config.network, tid, serial) : hashscanTokenUrl(config.network, tid),
  };
}

/** Transfere le NFT d'une voiture (changement de proprietaire). */
async function transferVehicleNft(config, { tokenId, serial, sender, receiver, memo = '' } = {}) {
  requireConfigured(config);
  const tid = normalizeTokenId(tokenId);
  if (!tid) throw new HederaValidationError('HTS_TOKEN_ID invalide. Format attendu: 0.0.1234567.');

  const from = normalizeAccountId(sender);
  const to = normalizeAccountId(receiver);
  if (!from) throw new HederaValidationError('sender invalide. Format attendu: 0.0.1234567.');
  if (!to) throw new HederaValidationError('receiver invalide. Format attendu: 0.0.1234567.');

  const n = Number(serial);
  if (!Number.isInteger(n) || n <= 0) {
    throw new HederaValidationError('serial invalide (entier > 0 attendu).');
  }

  const { client } = buildClient(config);
  const tx = new TransferTransaction().addNftTransfer(
    NftId.fromString(`${tid}/${n}`),
    from,
    to,
  );
  if (memo) tx.setTransactionMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);

  return {
    tokenId: tid,
    serial: n,
    sender: from,
    receiver: to,
    transactionId: response.transactionId.toString(),
    status: receipt.status.toString(),
    hashscanUrl: hashscanNftUrl(config.network, tid, n),
  };
}

/** Informations d'un NFT (lecture mirror node, sans cle). */
async function getNftInfo(config, { tokenId, serial } = {}) {
  const tid = normalizeTokenId(tokenId);
  if (!tid) throw new HederaValidationError('HTS_TOKEN_ID invalide. Format attendu: 0.0.1234567.');
  const n = Number(serial);
  if (!Number.isInteger(n) || n <= 0) {
    throw new HederaValidationError('serial invalide (entier > 0 attendu).');
  }

  const body = await mirrorGet(config, `/api/v1/tokens/${tid}/nfts/${n}`);
  return {
    tokenId: tid,
    serial: Number(body.serial_number),
    accountId: body.account_id || null,
    metadata: parseNftMetadata(body.metadata),
    mintTimestamp: body.mint_timestamp || null,
    hashscanUrl: hashscanNftUrl(config.network, tid, n),
  };
}

/** NFTs d'un compte pour une collection (lecture mirror node). */
async function getAccountNfts(config, { accountId, tokenId, limit = 50 } = {}) {
  const aid = normalizeAccountId(accountId);
  if (!aid) throw new HederaValidationError('accountId invalide. Format attendu: 0.0.1234567.');
  const tid = normalizeTokenId(tokenId);
  if (!tid) throw new HederaValidationError('HTS_TOKEN_ID invalide. Format attendu: 0.0.1234567.');

  const take = Math.min(100, Math.max(1, Number(limit) || 50));
  const body = await mirrorGet(
    config,
    `/api/v1/tokens/${tid}/nfts?account.id=${encodeURIComponent(aid)}&limit=${take}&order=desc`,
  );

  return (body.nfts || []).map((nft) => ({
    tokenId: tid,
    serial: Number(nft.serial_number),
    accountId: nft.account_id || null,
    metadata: parseNftMetadata(nft.metadata),
    mintTimestamp: nft.mint_timestamp || null,
    hashscanUrl: hashscanNftUrl(config.network, tid, nft.serial_number),
  }));
}

/** Informations de la collection (lecture mirror node). */
async function getCollectionInfo(config, tokenId) {
  const tid = normalizeTokenId(tokenId || config.hts?.tokenId);
  if (!tid) return null;
  const body = await mirrorGet(config, `/api/v1/tokens/${tid}`);
  return {
    tokenId: tid,
    name: body.name || null,
    symbol: body.symbol || null,
    decimals: body.decimals ?? null,
    totalSupply: body.total_supply ?? null,
    type: body.type || null,
    treasury: body.treasury_account_id || null,
    hashscanUrl: hashscanTokenUrl(config.network, tid),
  };
}

module.exports = {
  MAX_METADATA_BYTES,
  requireConfigured,
  hashscanTokenUrl,
  hashscanNftUrl,
  buildNftMetadata,
  parseNftMetadata,
  createNftCollection,
  mintVehicleNft,
  transferVehicleNft,
  getNftInfo,
  getAccountNfts,
  getCollectionInfo,
};
