'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const {
  loadConfig,
  redactKey,
  normalizeAccountId,
  isPlaceholder,
} = require('../src/config');
const hedera = require('../src/hedera');

const VALID_KEY = '302e020100300506032b657004220420' + 'ab'.repeat(32);

test('configuration vide : mode degrade, aucune erreur', () => {
  const cfg = loadConfig({});
  assert.equal(cfg.validation.ok, true);
  assert.equal(cfg.hedera.configured, false);
  assert.equal(cfg.network.key, 'testnet');
  assert.ok(cfg.validation.warnings.some((w) => w.includes('Hedera non configure')));
});

test('placeholders du .env.example ignores', () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.xxxxx',
    HEDERA_OPERATOR_KEY: 'CHANGEME',
  });
  assert.equal(cfg.validation.ok, true);
  assert.equal(cfg.hedera.configured, false);
  assert.equal(cfg.hedera.operatorId, null);
  assert.equal(cfg.hedera.operatorKey, null);
});

test('identifiant de compte invalide : erreur', () => {
  const cfg = loadConfig({ HEDERA_OPERATOR_ID: 'abc' });
  assert.equal(cfg.validation.ok, false);
  assert.ok(cfg.validation.errors.some((e) => e.includes('HEDERA_OPERATOR_ID invalide')));
});

test('identifiant sans cle : erreur', () => {
  const cfg = loadConfig({ HEDERA_OPERATOR_ID: '0.0.1234' });
  assert.equal(cfg.validation.ok, false);
  assert.ok(cfg.validation.errors.some((e) => e.includes('HEDERA_OPERATOR_KEY')));
});

test('configuration valide : configuree', () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_NETWORK: 'testnet',
  });
  assert.equal(cfg.validation.ok, true);
  assert.equal(cfg.hedera.configured, true);
  assert.equal(cfg.hedera.operatorId, '0.0.1234');
});

test('reseau inconnu : erreur', () => {
  const cfg = loadConfig({ HEDERA_NETWORK: 'devnet' });
  assert.equal(cfg.validation.ok, false);
  assert.ok(cfg.validation.errors.some((e) => e.includes('HEDERA_NETWORK invalide')));
});

test('type de cle inconnu : erreur', () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_OPERATOR_KEY_TYPE: 'rsa',
  });
  assert.equal(cfg.validation.ok, false);
});

test('plafonds numeriques par defaut et personnalises', () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_PAYOUT_CAP_HBAR: '12.5',
    HEDERA_MAX_TX_HBAR: '2',
  });
  assert.equal(cfg.hedera.payoutCapHbar, 12.5);
  assert.equal(cfg.hedera.maxTxHbar, 2);
});

test('liste blanche : normalisation et rejet des valeurs invalides', () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_ALLOWED_RECIPIENTS: '0.0.10, 0.0.20 ,invalide',
  });
  assert.deepEqual(cfg.hedera.allowedRecipients, ['0.0.10', '0.0.20']);
});

test('redactKey masque la cle', () => {
  const masked = redactKey(VALID_KEY);
  assert.ok(!masked.includes(VALID_KEY));
  assert.ok(masked.startsWith(VALID_KEY.slice(0, 6)));
  assert.ok(masked.endsWith(VALID_KEY.slice(-4)));
});

test('normalizeAccountId', () => {
  assert.equal(normalizeAccountId(' 0.0.42 '), '0.0.42');
  assert.equal(normalizeAccountId('0.0'), null);
  assert.equal(normalizeAccountId(''), null);
});

test('isPlaceholder', () => {
  assert.equal(isPlaceholder('0.0.xxxxx'), true);
  assert.equal(isPlaceholder('CHANGEME'), true);
  assert.equal(isPlaceholder('0.0.1234'), false);
});

test('transfert refuse si Hedera non configure', async () => {
  const cfg = loadConfig({});
  await assert.rejects(
    () => hedera.transferHbar(cfg, { toAccountId: '0.0.2', amountHbar: 1 }),
    (err) => err instanceof hedera.HederaConfigError,
  );
});

test('transfert refuse au-dela du plafond (avant tout appel reseau)', async () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_PAYOUT_CAP_HBAR: '10',
  });
  await assert.rejects(
    () => hedera.transferHbar(cfg, { toAccountId: '0.0.2', amountHbar: 11 }),
    (err) =>
      err instanceof hedera.HederaValidationError && err.message.includes('plafond'),
  );
});

test('transfert refuse hors liste blanche (avant tout appel reseau)', async () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
    HEDERA_ALLOWED_RECIPIENTS: '0.0.10',
  });
  await assert.rejects(
    () => hedera.transferHbar(cfg, { toAccountId: '0.0.20', amountHbar: 1 }),
    (err) =>
      err instanceof hedera.HederaValidationError && err.message.includes('liste blanche'),
  );
});

test('transfert refuse un montant non positif', async () => {
  const cfg = loadConfig({
    HEDERA_OPERATOR_ID: '0.0.1234',
    HEDERA_OPERATOR_KEY: VALID_KEY,
  });
  await assert.rejects(
    () => hedera.transferHbar(cfg, { toAccountId: '0.0.2', amountHbar: 0 }),
    (err) => err instanceof hedera.HederaValidationError,
  );
});

test('getAccountInfo valide le format avant le reseau', async () => {
  const cfg = loadConfig({});
  await assert.rejects(
    () => hedera.getAccountInfo(cfg, 'pas-un-compte'),
    (err) => err instanceof hedera.HederaValidationError,
  );
});

test('URL HashScan canonique', () => {
  const url = hedera.hashscanTransactionUrl(
    { hashscan: 'https://hashscan.io/testnet' },
    '0.0.1234@1700000000.123456789',
  );
  assert.equal(
    url,
    'https://hashscan.io/testnet/transaction/0.0.1234-1700000000-123456789',
  );
});

test('chain Hedera : defauts testnet (Hashio, chainId 296)', () => {
  const cfg = loadConfig({});
  assert.equal(cfg.chain.rpcUrl, 'https://testnet.hashio.io/api');
  assert.equal(cfg.chain.chainId, 296);
  assert.equal(cfg.chain.confirmations, 1);
});

test('chain Hedera : surcharge HEDERA_RPC_URL / HEDERA_CHAIN_ID / CHAIN_CONFIRMATIONS', () => {
  const cfg = loadConfig({
    HEDERA_RPC_URL: 'https://example.test/api',
    HEDERA_CHAIN_ID: '295',
    CHAIN_CONFIRMATIONS: '3',
  });
  assert.equal(cfg.chain.rpcUrl, 'https://example.test/api');
  assert.equal(cfg.chain.chainId, 295);
  assert.equal(cfg.chain.confirmations, 3);
});

test('CARCHAIN_CONTRACT_ADDRESS : valide, invalide et placeholder', () => {
  const valid = loadConfig({ CARCHAIN_CONTRACT_ADDRESS: '0x' + 'ab'.repeat(20) });
  assert.equal(valid.hedera.contractAddress, '0x' + 'ab'.repeat(20));
  assert.equal(valid.validation.ok, true);

  const invalid = loadConfig({ CARCHAIN_CONTRACT_ADDRESS: '0x123' });
  assert.equal(invalid.hedera.contractAddress, null);
  assert.equal(invalid.validation.ok, false);
  assert.ok(invalid.validation.errors.some((e) => e.includes('CARCHAIN_CONTRACT_ADDRESS')));

  const placeholder = loadConfig({ CARCHAIN_CONTRACT_ADDRESS: '0x<address>' });
  assert.equal(placeholder.hedera.contractAddress, null);
  assert.equal(placeholder.validation.ok, true);
});
