'use strict';

/**
 * Chargement et validation centralises de la configuration.
 *
 * Regles :
 *  - aucun secret n'est jamais journalise en clair (voir redactKey) ;
 *  - le backend demarre meme si Hedera n'est pas configure (mode degrade) ;
 *  - toute valeur "placeholder" du .env.example est traitee comme absente.
 */

const path = require('path');
const fs = require('fs');

const ENV_PATH = path.resolve(__dirname, '..', '.env');
require('dotenv').config({ path: ENV_PATH });

const NETWORKS = {
  testnet: {
    key: 'testnet',
    label: 'Hedera Testnet',
    mirrorNode: 'https://testnet.mirrornode.hedera.com',
    hashscan: 'https://hashscan.io/testnet',
    portal: 'https://portal.hedera.com',
  },
  previewnet: {
    key: 'previewnet',
    label: 'Hedera Previewnet',
    mirrorNode: 'https://previewnet.mirrornode.hedera.com',
    hashscan: 'https://hashscan.io/previewnet',
    portal: 'https://portal.hedera.com',
  },
  mainnet: {
    key: 'mainnet',
    label: 'Hedera Mainnet',
    mirrorNode: 'https://mainnet-public.mirrornode.hedera.com',
    hashscan: 'https://hashscan.io/mainnet',
    portal: 'https://portal.hedera.com',
  },
};

const PLACEHOLDER_MARKERS = ['xxxx', 'changeme', 'your_', 'votre_', '<', '>', 'example'];

function isPlaceholder(value) {
  if (!value) return true;
  const v = String(value).trim().toLowerCase();
  if (v.length === 0) return true;
  return PLACEHOLDER_MARKERS.some((m) => v.includes(m));
}

function asNumber(value, fallback) {
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

function asBool(value, fallback = false) {
  if (value === undefined || value === null || value === '') return fallback;
  return ['1', 'true', 'yes', 'on', 'oui'].includes(String(value).trim().toLowerCase());
}

function asList(value) {
  if (!value) return [];
  return String(value)
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
}

function normalizeAccountId(value) {
  if (!value) return null;
  const id = String(value).trim();
  return /^\d+\.\d+\.\d+$/.test(id) ? id : null;
}

function normalizePrivateKey(value) {
  if (!value) return null;
  return String(value).trim().replace(/^["']|["']$/g, '');
}

function normalizeContractAddress(value) {
  if (!value) return null;
  const v = String(value).trim();
  return /^0x[0-9a-fA-F]{40}$/.test(v) ? v : null;
}

/** Identifiant Hedera (compte, token, topic) : 0.0.1234567 */
function normalizeTokenId(value) {
  if (!value) return null;
  const v = String(value).trim();
  return /^\d+\.\d+\.\d+$/.test(v) ? v : null;
}

/** Masque une cle pour les logs : 302e02...1a2b */
function redactKey(key) {
  if (!key) return '(non definie)';
  const k = String(key);
  if (k.length <= 12) return '***';
  return `${k.slice(0, 6)}...${k.slice(-4)}`;
}

function loadConfig(env = process.env) {
  const errors = [];
  const warnings = [];

  const networkKey = String(env.HEDERA_NETWORK || 'testnet').trim().toLowerCase();
  const network = NETWORKS[networkKey];
  if (!network) {
    errors.push(
      `HEDERA_NETWORK invalide: "${env.HEDERA_NETWORK}". Valeurs acceptees: ${Object.keys(NETWORKS).join(', ')}.`,
    );
  }

  const rawOperatorId = env.HEDERA_OPERATOR_ID;
  const rawOperatorKey = env.HEDERA_OPERATOR_KEY;

  const operatorId = normalizeAccountId(rawOperatorId);
  const operatorKey = isPlaceholder(rawOperatorKey) ? null : normalizePrivateKey(rawOperatorKey);

  if (rawOperatorId && !isPlaceholder(rawOperatorId) && !operatorId) {
    errors.push(
      'HEDERA_OPERATOR_ID invalide. Format attendu: 0.0.1234567 (chiffres et points uniquement).',
    );
  }
  if (operatorId && !operatorKey) {
    errors.push('HEDERA_OPERATOR_ID est defini mais HEDERA_OPERATOR_KEY est absente ou placeholders.');
  }
  if (!operatorId && operatorKey) {
    errors.push('HEDERA_OPERATOR_KEY est definie mais HEDERA_OPERATOR_ID est absent.');
  }
  if (!operatorId && !operatorKey) {
    warnings.push(
      'Hedera non configure: definissez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY dans backend/.env.',
    );
  }

  const keyType = String(env.HEDERA_OPERATOR_KEY_TYPE || 'auto').trim().toLowerCase();
  if (!['auto', 'ecdsa', 'ed25519'].includes(keyType)) {
    errors.push('HEDERA_OPERATOR_KEY_TYPE doit valoir auto, ecdsa ou ed25519.');
  }

  const rawContractAddress = env.CARCHAIN_CONTRACT_ADDRESS;
  const contractAddress = normalizeContractAddress(rawContractAddress);
  if (rawContractAddress && !isPlaceholder(rawContractAddress) && !contractAddress) {
    errors.push('CARCHAIN_CONTRACT_ADDRESS invalide. Format attendu: 0x + 40 caracteres hexadecimaux.');
  }

  const rawTokenId = env.HTS_TOKEN_ID;
  const htsTokenId = normalizeTokenId(rawTokenId);
  if (rawTokenId && !isPlaceholder(rawTokenId) && !htsTokenId) {
    errors.push('HTS_TOKEN_ID invalide. Format attendu: 0.0.1234567.');
  }

  const payoutCapHbar = asNumber(env.HEDERA_PAYOUT_CAP_HBAR, 50);
  const maxTxHbar = asNumber(env.HEDERA_MAX_TX_HBAR, 5);
  if (payoutCapHbar > 10000 && networkKey === 'mainnet') {
    warnings.push(
      `HEDERA_PAYOUT_CAP_HBAR = ${payoutCapHbar} sur mainnet: verifiez ce plafond avant toute mise en production.`,
    );
  }

  // Chaîne cible pour les smart contracts (Hedera JSON-RPC relay, HSCS).
  const CHAIN_DEFAULTS = {
    testnet: { rpcUrl: 'https://testnet.hashio.io/api', chainId: 296 },
    previewnet: { rpcUrl: 'https://previewnet.hashio.io/api', chainId: 296 },
    mainnet: { rpcUrl: 'https://mainnet.hashio.io/api', chainId: 295 },
  };
  const chainDefaults = CHAIN_DEFAULTS[networkKey] || CHAIN_DEFAULTS.testnet;
  const chain = {
    rpcUrl: String(env.HEDERA_RPC_URL || chainDefaults.rpcUrl),
    chainId: Number(env.HEDERA_CHAIN_ID || chainDefaults.chainId),
    confirmations: Number(env.CHAIN_CONFIRMATIONS || 1),
  };

  const relayerMode = String(env.RELAYER_MODE || 'live').trim().toLowerCase();
  if (!['mock', 'live'].includes(relayerMode)) {
    warnings.push(`RELAYER_MODE invalide ("${relayerMode}"): utilisation de "live".`);
  }

  const apiKey = isPlaceholder(env.API_KEY) ? null : String(env.API_KEY).trim();
  if (!apiKey) {
    warnings.push(
      'API_KEY non definie: le backend est accessible sans authentification. A definir hors developpement local.',
    );
  }

  const corsOrigins = asList(env.CORS_ORIGINS);
  if (corsOrigins.length === 0) corsOrigins.push('*');

  return {
    envPath: ENV_PATH,
    envExists: fs.existsSync(ENV_PATH),
    network,
    hedera: {
      networkKey,
      operatorId,
      operatorKey,
      operatorKeyType: keyType,
      maxTxHbar,
      payoutCapHbar,
      allowedRecipients: asList(env.HEDERA_ALLOWED_RECIPIENTS)
        .map(normalizeAccountId)
        .filter(Boolean),
      configured: Boolean(operatorId && operatorKey && network),
      hbarPerPriceUnit: asNumber(env.HEDERA_HBAR_PER_PRICE_UNIT, 0.0001),
      contractAddress,
      topicId: env.HEDERA_TOPIC_ID || null,
      // Compte acheteur optionnel (HSCS) : buyCar exige buyer != seller, donc
      // le backend ne peut pas acheter avec la meme cle que le vendeur.
      buyerId: normalizeAccountId(env.HEDERA_BUYER_ID),
      buyerKey: isPlaceholder(env.HEDERA_BUYER_KEY) ? null : normalizePrivateKey(env.HEDERA_BUYER_KEY),
      payoutAccounts: String(env.HEDERA_PAYOUT_ACCOUNTS || '')
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean)
        .map((s) => {
          const [ethereumAddress, accountId] = s.split('=');
          return { ethereumAddress, accountId };
        })
        .filter((a) => a.ethereumAddress && a.accountId),
    },
    chain,
    hts: {
      tokenId: htsTokenId,
      autoMint: asBool(env.HTS_AUTO_MINT, false),
    },
    relayer: {
      mode: relayerMode,
      pollIntervalMs: Number(env.RELAYER_POLL_INTERVAL_MS || 2000),
    },
    server: {
      port: asNumber(env.PORT, 4000),
      host: env.HOST || '127.0.0.1',
      apiKey,
      corsOrigins,
      enableTransferApi: asBool(env.ENABLE_TRANSFER_API, false),
      enableHtsApi: asBool(env.ENABLE_HTS_API, false),
    },
    validation: {
      ok: errors.length === 0,
      errors,
      warnings,
    },
  };
}

module.exports = {
  NETWORKS,
  loadConfig,
  redactKey,
  normalizeAccountId,
  normalizePrivateKey,
  normalizeContractAddress,
  normalizeTokenId,
  isPlaceholder,
};
