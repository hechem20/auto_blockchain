'use strict';

/**
 * Couche d'acces Hedera Testnet.
 *
 * Ce module est le SEUL endroit ou la cle privee de l'operateur est utilisee.
 * Il n'est jamais importe par Flutter : Flutter passe par l'API HTTP (src/server.js).
 */

const {
  Client,
  AccountId,
  PrivateKey,
  Hbar,
  HbarUnit,
  AccountInfoQuery,
  AccountCreateTransaction,
  TransferTransaction,
  TopicCreateTransaction,
  TopicMessageSubmitTransaction,
  TopicId,
} = require('@hashgraph/sdk');

const { redactKey, normalizeAccountId } = require('./config');

class HederaConfigError extends Error {
  constructor(message) {
    super(message);
    this.name = 'HederaConfigError';
    this.code = 'HEDERA_NOT_CONFIGURED';
  }
}

class HederaValidationError extends Error {
  constructor(message) {
    super(message);
    this.name = 'HederaValidationError';
    this.code = 'HEDERA_VALIDATION';
  }
}

let cachedClient = null;
let cachedKeyFingerprint = null;

function looksLikeDer(raw) {
  const v = String(raw).replace(/^0x/i, '').trim();
  return /^30[0-9a-f]{60,}$/i.test(v);
}

function parsePrivateKey(raw, type = 'auto') {
  if (!raw) throw new HederaConfigError('Cle privee Hedera absente.');

  // Attention : PrivateKey.fromStringECDSA() accepte silencieusement une cle
  // ED25519 encodee en DER et derive une AUTRE cle. On ne l'utilise donc
  // jamais en mode "auto" sur une valeur DER : fromStringDer() detecte le type.
  const attempts =
    type === 'ecdsa'
      ? [
          () => {
            const k = looksLikeDer(raw) ? PrivateKey.fromStringDer(raw) : PrivateKey.fromStringECDSA(raw);
            if (k.type !== 'secp256k1') {
              throw new Error('Key type mismatch: expected ECDSA/secp256k1');
            }
            return k;
          },
        ]
      : type === 'ed25519'
        ? [
            () => {
              const k = PrivateKey.fromStringED25519(raw);
              if (k.type !== 'ED25519') {
                throw new Error('Key type mismatch: expected ED25519');
              }
              return k;
            },
          ]
        : looksLikeDer(raw)
          ? [() => PrivateKey.fromStringDer(raw)]
          : [
              // Hex brut : le type n'est pas detectable. On privilegie ECDSA
              // (recommande par Hedera) et on documente HEDERA_OPERATOR_KEY_TYPE.
              () => PrivateKey.fromStringECDSA(raw),
              () => PrivateKey.fromStringED25519(raw),
            ];

  const failures = [];
  for (const attempt of attempts) {
    try {
      return attempt();
    } catch (err) {
      failures.push(err.message);
    }
  }

  throw new HederaConfigError(
    `Cle privee Hedera illisible (type=${type}). Verifiez HEDERA_OPERATOR_KEY.`,
  );
}

function buildClient(config) {
  if (!config.hedera.configured) {
    throw new HederaConfigError(
      'Hedera non configure. Renseignez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY dans backend/.env.',
    );
  }

  const key = parsePrivateKey(config.hedera.operatorKey, config.hedera.operatorKeyType);
  const fingerprint = `${config.hedera.networkKey}:${config.hedera.operatorId}:${key.toStringDer()}`;

  if (cachedClient && cachedKeyFingerprint === fingerprint) {
    return { client: cachedClient, key };
  }

  const client =
    config.hedera.networkKey === 'mainnet'
      ? Client.forMainnet()
      : config.hedera.networkKey === 'previewnet'
        ? Client.forPreviewnet()
        : Client.forTestnet();

  client.setOperator(AccountId.fromString(config.hedera.operatorId), key);
  client.setDefaultMaxTransactionFee(new Hbar(config.hedera.maxTxHbar));

  cachedClient = client;
  cachedKeyFingerprint = fingerprint;
  return { client, key };
}

function resetClient() {
  if (cachedClient) {
    try {
      cachedClient.close();
    } catch {
      /* ignore */
    }
  }
  cachedClient = null;
  cachedKeyFingerprint = null;
}

function hbarToNumber(hbar) {
  if (!hbar) return null;
  try {
    return Number(hbar.toBigNumber().toString());
  } catch {
    return null;
  }
}

async function pingMirrorNode(network, timeoutMs = 4000) {
  const url = `${network.mirrorNode}/api/v1/network/nodes?limit=1`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { signal: controller.signal });
    return { reachable: res.ok, status: res.status, url: network.mirrorNode };
  } catch (err) {
    return { reachable: false, status: null, url: network.mirrorNode, error: err.name };
  } finally {
    clearTimeout(timer);
  }
}

function hashscanTransactionUrl(network, transactionId) {
  const canonical = String(transactionId)
    .replace('@', '-')
    .replace(/\.(\d+)$/, '-$1');
  return `${network.hashscan}/transaction/${canonical}`;
}

function hashscanAccountUrl(network, accountId) {
  return `${network.hashscan}/account/${accountId}`;
}

/**
 * Etat public de la connexion Hedera. Ne leve jamais : renvoie un objet degrade.
 */
async function getStatus(config) {
  const base = {
    configured: config.hedera.configured,
    network: {
      key: config.network.key,
      label: config.network.label,
      mirrorNode: config.network.mirrorNode,
      hashscan: config.network.hashscan,
      portal: config.network.portal,
    },
    operatorId: config.hedera.operatorId || null,
    operatorKeyMasked: redactKey(config.hedera.operatorKey),
    payoutCapHbar: config.hedera.payoutCapHbar,
    allowedRecipients: config.hedera.allowedRecipients,
    checkedAt: new Date().toISOString(),
  };

  if (!config.hedera.configured) {
    return {
      ...base,
      ok: false,
      reason: 'not_configured',
      message:
        'Hedera non configure. Renseignez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY dans backend/.env.',
    };
  }

  try {
    const { client, key } = buildClient(config);
    const accountId = AccountId.fromString(config.hedera.operatorId);

    const [info, mirror] = await Promise.all([
      new AccountInfoQuery().setAccountId(accountId).execute(client),
      pingMirrorNode(config.network),
    ]);

    // Garde-fou : une cle DER ambigue peut deriver une cle differente sans
    // lever d'erreur. On compare la cle locale a la cle publique on-chain.
    const onChainKey = (info.key && info.key.toString ? info.key.toString() : '').toLowerCase();
    const localKey = key.publicKey.toStringDer().toLowerCase();
    const keyMatches = !onChainKey.startsWith('30') || onChainKey === localKey;

    if (!keyMatches) {
      return {
        ...base,
        ok: false,
        reason: 'key_mismatch',
        message:
          'La cle privee fournie ne correspond pas au compte operateur. ' +
          'Verifiez HEDERA_OPERATOR_KEY et HEDERA_OPERATOR_KEY_TYPE (ecdsa/ed25519).',
      };
    }

    return {
      ...base,
      ok: true,
      balanceHbar: hbarToNumber(info.balance),
      keyType: key.type,
      keyMatches,
      mirrorNode: mirror,
      hashscanAccountUrl: hashscanAccountUrl(config.network, config.hedera.operatorId),
    };
  } catch (err) {
    return {
      ...base,
      ok: false,
      reason: err.code || 'hedera_error',
      message: err.message,
    };
  }
}

async function getAccountInfo(config, rawAccountId) {
  const accountId = normalizeAccountId(rawAccountId);
  if (!accountId) {
    throw new HederaValidationError('Identifiant de compte invalide. Format attendu: 0.0.1234567.');
  }
  if (!config.hedera.configured) {
    throw new HederaConfigError('Hedera non configure.');
  }

  const { client } = buildClient(config);
  const info = await new AccountInfoQuery()
    .setAccountId(AccountId.fromString(accountId))
    .execute(client);

  return {
    accountId: info.accountId.toString(),
    balanceHbar: hbarToNumber(info.balance),
    evmAddress: info.contractAccountId ? `0x${info.contractAccountId}` : null,
    isDeleted: info.isDeleted,
    memo: info.accountMemo || '',
    hashscanUrl: hashscanAccountUrl(config.network, accountId),
  };
}

/** Normalise une recherche portefeuille : 0.0.x, adresse EVM 0x..., ou hex 40. */
function normalizeWalletLookup(raw) {
  const value = String(raw || '').trim();
  if (!value) {
    throw new HederaValidationError('Adresse vide. Saisissez un compte 0.0.x ou une adresse EVM 0x...');
  }
  if (/^0\.0\.\d{1,10}$/.test(value)) return value;
  if (/^0x[0-9a-fA-F]{40}$/.test(value)) return value.toLowerCase();
  if (/^[0-9a-fA-F]{40}$/.test(value)) return `0x${value.toLowerCase()}`;
  throw new HederaValidationError(
    'Adresse invalide. Utilisez un compte Hedera (0.0.1234567) ou une adresse EVM (0x...).',
  );
}

/** GET mirror node (lecture seule, sans cle privee). */
async function mirrorGetJson(config, path) {
  const base = String(config.network.mirrorNode).replace(/\/$/, '');
  const res = await fetch(`${base}${path}`, { signal: AbortSignal.timeout(8000) });
  if (res.status === 404) {
    throw new HederaValidationError(
      'Compte introuvable sur le mirror node. Verifiez l\'adresse (l\'indexation peut prendre quelques secondes).',
    );
  }
  if (!res.ok) {
    throw new HederaValidationError(`Mirror node indisponible (HTTP ${res.status}).`);
  }
  return res.json();
}

async function fetchMirrorAccount(config, lookup) {
  const candidates = lookup.startsWith('0x') ? [lookup, lookup.slice(2)] : [lookup];
  let lastError = null;
  for (const candidate of candidates) {
    try {
      return await mirrorGetJson(config, `/api/v1/accounts/${encodeURIComponent(candidate)}`);
    } catch (err) {
      lastError = err;
    }
  }
  throw lastError || new HederaValidationError('Compte introuvable sur le mirror node.');
}

/**
 * Portefeuille public (lecture seule) : solde HBAR + dernieres transactions.
 * Accepte un compte Hedera (0.0.x) ou une adresse EVM (0x...).
 */
async function getWalletOverview(config, rawAddress, { limit = 25 } = {}) {
  const lookup = normalizeWalletLookup(rawAddress);
  const account = await fetchMirrorAccount(config, lookup);
  const accountId = account.account;
  if (!accountId) {
    throw new HederaValidationError('Compte Hedera introuvable pour cette adresse.');
  }

  const balanceTinybars = Number(account.balance?.balance || 0);
  const rawEvm = account.evm_address ? String(account.evm_address) : '';
  const evmAddress = rawEvm
    ? (rawEvm.startsWith('0x') ? rawEvm : `0x${rawEvm}`)
    : null;

  let transactions = [];
  let transactionsError = null;
  try {
    const max = Math.min(Math.max(Number(limit) || 25, 1), 100);
    const body = await mirrorGetJson(
      config,
      `/api/v1/transactions?account.id=${encodeURIComponent(accountId)}&limit=${max}&order=desc`,
    );
    transactions = (Array.isArray(body.transactions) ? body.transactions : []).map((tx) => {
      const transfers = Array.isArray(tx.transfers) ? tx.transfers : [];
      const ownTransfers = transfers.filter((t) => t.account === accountId);
      const deltaTinybars = ownTransfers.reduce((sum, t) => sum + Number(t.amount || 0), 0);
      const seconds = Number(String(tx.consensus_timestamp || '').split('.')[0] || 0);
      return {
        transactionId: tx.transaction_id || null,
        type: tx.name || 'TRANSACTION',
        result: tx.result || '',
        timestamp: seconds > 0 ? seconds * 1000 : null,
        consensusTimestamp: tx.consensus_timestamp || null,
        chargedTxFeeHbar: Number(tx.charged_tx_fee || 0) / 1e8,
        deltaHbar: deltaTinybars / 1e8,
        memo: tx.memo || '',
        hashscanUrl: tx.transaction_id ? hashscanTransactionUrl(config.network, tx.transaction_id) : null,
      };
    });
  } catch (err) {
    // Le solde reste exploitable meme si l'historique est indisponible.
    transactionsError = err.message;
  }

  return {
    query: lookup,
    accountId,
    evmAddress,
    balanceHbar: balanceTinybars / 1e8,
    balanceTinybars,
    keyType: account.key?.type || null,
    memo: account.memo || '',
    createdAt: account.created_timestamp || null,
    hashscanUrl: hashscanAccountUrl(config.network, accountId),
    transactions,
    transactionsError,
    checkedAt: new Date().toISOString(),
  };
}

/**
 * Cree un compte Hedera applicatif, finance par l'operateur.
 * Retourne la cle privee UNE SEULE FOIS : elle doit etre stockee par l'appelant.
 */
async function createAccount(config, { initialBalanceHbar = 20, memo = 'AutoLedger' } = {}) {
  if (!config.hedera.configured) {
    throw new HederaConfigError('Hedera non configure.');
  }
  const balance = Number(initialBalanceHbar);
  if (!Number.isFinite(balance) || balance <= 0) {
    throw new HederaValidationError('initialBalanceHbar doit etre un nombre positif.');
  }
  if (balance > config.hedera.payoutCapHbar) {
    throw new HederaValidationError(
      `Financement initial (${balance} HBAR) superieur au plafond autorise (${config.hedera.payoutCapHbar} HBAR).`,
    );
  }

  const { client } = buildClient(config);
  const newKey = PrivateKey.generateECDSA();

  const tx = new AccountCreateTransaction()
    .setECDSAKeyWithAlias(newKey)
    .setInitialBalance(new Hbar(balance, HbarUnit.Hbar))
    .setAccountMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const accountId = receipt.accountId;

  return {
    accountId: accountId.toString(),
    evmAddress: `0x${newKey.publicKey.toEvmAddress()}`,
    privateKeyDer: newKey.toStringDer(),
    privateKeyRaw: newKey.toStringRaw(),
    publicKey: newKey.publicKey.toStringDer(),
    initialBalanceHbar: balance,
    transactionId: response.transactionId.toString(),
    hashscanUrl: hashscanAccountUrl(config.network, accountId.toString()),
  };
}

/**
 * Transfert HBAR controle (brique reutilisable pour le relayer, section 3).
 * Garde-fous : plafond, liste blanche, memo borne.
 */
async function transferHbar(config, { toAccountId, amountHbar, memo = '' } = {}) {
  if (!config.hedera.configured) {
    throw new HederaConfigError('Hedera non configure.');
  }

  const to = normalizeAccountId(toAccountId);
  if (!to) {
    throw new HederaValidationError('Destinataire invalide. Format attendu: 0.0.1234567.');
  }

  const amount = Number(amountHbar);
  if (!Number.isFinite(amount) || amount <= 0) {
    throw new HederaValidationError('amountHbar doit etre un nombre strictement positif.');
  }
  if (amount > config.hedera.payoutCapHbar) {
    throw new HederaValidationError(
      `Montant ${amount} HBAR superieur au plafond autorise (${config.hedera.payoutCapHbar} HBAR).`,
    );
  }
  if (
    config.hedera.allowedRecipients.length > 0 &&
    !config.hedera.allowedRecipients.includes(to)
  ) {
    throw new HederaValidationError(
      `Destinataire ${to} absent de HEDERA_ALLOWED_RECIPIENTS (liste blanche).`,
    );
  }

  const { client } = buildClient(config);
  const from = config.hedera.operatorId;

  const tx = new TransferTransaction()
    .addHbarTransfer(AccountId.fromString(from), new Hbar(-amount, HbarUnit.Hbar))
    .addHbarTransfer(AccountId.fromString(to), new Hbar(amount, HbarUnit.Hbar));

  if (memo) tx.setTransactionMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const record = await response.getRecord(client);
  const transactionId = response.transactionId.toString();

  return {
    transactionId,
    status: receipt.status.toString(),
    from,
    to,
    amountHbar: amount,
    memo,
    consensusTimestamp: record.consensusTimestamp
      ? record.consensusTimestamp.toString()
      : null,
    hashscanUrl: hashscanTransactionUrl(config.network, transactionId),
  };
}

function hashscanTopicUrl(network, topicId) {
  return `${network.hashscan}/topic/${topicId}`;
}

async function createTopic(config, { memo = 'AutoLedger sale' } = {}) {
  if (!config.hedera.configured) {
    throw new HederaConfigError('Hedera non configure.');
  }
  const { client } = buildClient(config);
  const tx = new TopicCreateTransaction().setTopicMemo(String(memo).slice(0, 100));
  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const topicId = receipt.topicId;
  const transactionId = response.transactionId.toString();
  return {
    topicId: topicId.toString(),
    transactionId,
    hashscanUrl: hashscanTopicUrl(config.network, topicId.toString()),
  };
}

async function submitTopicMessage(
  config,
  { topicId, message, memo = '' } = {},
) {
  if (!config.hedera.configured) {
    throw new HederaConfigError('Hedera non configure.');
  }
  const { client } = buildClient(config);
  const topic = TopicId.fromString(String(topicId));

  const tx = new TopicMessageSubmitTransaction().setTopicId(topic).setMessage(Buffer.from(JSON.stringify(message), 'utf8'));
  if (memo) tx.setTransactionMemo(String(memo).slice(0, 100));

  const response = await tx.execute(client);
  const receipt = await response.getReceipt(client);
  const record = await response.getRecord(client);
  const transactionId = response.transactionId.toString();

  return {
    topicId: topicId.toString(),
    transactionId,
    status: receipt.status.toString(),
    messageId: receipt.messageId ? receipt.messageId.toString() : null,
    consensusTimestamp: record.consensusTimestamp ? record.consensusTimestamp.toString() : null,
    hashscanUrl: hashscanTopicUrl(config.network, transactionId),
  };
}

module.exports = {
  HederaConfigError,
  HederaValidationError,
  parsePrivateKey,
  looksLikeDer,
  buildClient,
  resetClient,
  getStatus,
  getAccountInfo,
  getWalletOverview,
  createAccount,
  createTopic,
  submitTopicMessage,
  transferHbar,
  hashscanTransactionUrl,
  hashscanAccountUrl,
};
