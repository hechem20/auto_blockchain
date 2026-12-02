'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { loadConfig, normalizeTokenId } = require('../src/config');
const hts = require('../src/hts');

test('normalizeTokenId accepte 0.0.x et rejette le reste', () => {
  assert.equal(normalizeTokenId('0.0.1234567'), '0.0.1234567');
  assert.equal(normalizeTokenId(' 0.0.42 '), '0.0.42');
  assert.equal(normalizeTokenId('0.0.xxxxx'), null);
  assert.equal(normalizeTokenId('abc'), null);
  assert.equal(normalizeTokenId(''), null);
  assert.equal(normalizeTokenId(null), null);
});

test('config HTS : defauts sans .env', () => {
  const cfg = loadConfig({});
  assert.equal(cfg.hts.tokenId, null);
  assert.equal(cfg.hts.autoMint, false);
  assert.equal(cfg.server.enableHtsApi, false);
});

test('config HTS : valeurs lues et validation', () => {
  const cfg = loadConfig({
    HTS_TOKEN_ID: '0.0.3001',
    HTS_AUTO_MINT: 'true',
    ENABLE_HTS_API: '1',
  });
  assert.equal(cfg.hts.tokenId, '0.0.3001');
  assert.equal(cfg.hts.autoMint, true);
  assert.equal(cfg.server.enableHtsApi, true);
  assert.equal(cfg.validation.ok, true);

  const bad = loadConfig({ HTS_TOKEN_ID: 'not-an-id' });
  assert.equal(bad.hts.tokenId, null);
  assert.equal(bad.validation.ok, false);
  assert.ok(bad.validation.errors.some((e) => e.includes('HTS_TOKEN_ID')));
});

test('config HTS : placeholder ignore', () => {
  const cfg = loadConfig({ HTS_TOKEN_ID: '0.0.xxxxx' });
  assert.equal(cfg.hts.tokenId, null);
  assert.equal(cfg.validation.ok, true);
});

test('buildNftMetadata produit un JSON compact <= 100 octets', () => {
  const buf = hts.buildNftMetadata({ vin: 'VIN123', brand: 'Renault', model: 'Clio' });
  assert.ok(buf.length <= hts.MAX_METADATA_BYTES);
  const parsed = JSON.parse(buf.toString('utf8'));
  assert.equal(parsed.vin, 'VIN123');
  assert.equal(parsed.b, 'Renault');
  assert.equal(parsed.m, 'Clio');
});

test('buildNftMetadata : vin requis', () => {
  assert.throws(() => hts.buildNftMetadata({}), /vin requis/);
  assert.throws(() => hts.buildNftMetadata({ brand: 'Renault' }), /vin requis/);
});

test('buildNftMetadata : champs optionnels tronques si besoin', () => {
  const buf = hts.buildNftMetadata({
    vin: 'VIN123',
    brand: 'B'.repeat(200),
    model: 'M'.repeat(200),
  });
  assert.ok(buf.length <= hts.MAX_METADATA_BYTES);
  assert.equal(JSON.parse(buf.toString('utf8')).vin, 'VIN123');
});

test('parseNftMetadata : JSON brut', () => {
  const parsed = hts.parseNftMetadata(Buffer.from('{"vin":"VIN9","b":"Peugeot"}'));
  assert.equal(parsed.vin, 'VIN9');
  assert.equal(parsed.brand, 'Peugeot');
});

test('parseNftMetadata : base64 (mirror node)', () => {
  const b64 = Buffer.from('{"vin":"VIN7","m":"208"}').toString('base64');
  const parsed = hts.parseNftMetadata(b64);
  assert.equal(parsed.vin, 'VIN7');
  assert.equal(parsed.model, '208');
});

test('parseNftMetadata : texte illisible -> null sans crash', () => {
  const parsed = hts.parseNftMetadata('pas-du-json');
  assert.equal(parsed.vin, null);
  assert.ok(parsed.raw);
});

test('hashscanTokenUrl / hashscanNftUrl', () => {
  const net = { hashscan: 'https://hashscan.io/testnet' };
  assert.equal(hts.hashscanTokenUrl(net, '0.0.3001'), 'https://hashscan.io/testnet/token/0.0.3001');
  assert.equal(hts.hashscanNftUrl(net, '0.0.3001', 12), 'https://hashscan.io/testnet/token/0.0.3001/12');
});

test('ecritures HTS : refus si Hedera non configure', async () => {
  const cfg = loadConfig({});
  await assert.rejects(() => hts.createNftCollection(cfg, {}), /Hedera non configure/);
  await assert.rejects(
    () => hts.mintVehicleNft(cfg, { tokenId: '0.0.3001', car: { vin: 'VIN1' } }),
    /Hedera non configure/,
  );
  await assert.rejects(
    () => hts.transferVehicleNft(cfg, { tokenId: '0.0.3001', serial: 1, sender: '0.0.2', receiver: '0.0.3' }),
    /Hedera non configure/,
  );
});

test('mintVehicleNft : HTS_TOKEN_ID invalide rejete avant tout reseau', async () => {
  const cfg = loadConfig({ HEDERA_OPERATOR_ID: '0.0.1001', HEDERA_OPERATOR_KEY: 'ab'.repeat(32) });
  await assert.rejects(
    () => hts.mintVehicleNft(cfg, { tokenId: 'mauvais', car: { vin: 'VIN1' } }),
    /HTS_TOKEN_ID invalide/,
  );
});

test('transferVehicleNft : validations locales', async () => {
  const cfg = loadConfig({ HEDERA_OPERATOR_ID: '0.0.1001', HEDERA_OPERATOR_KEY: 'ab'.repeat(32) });
  await assert.rejects(
    () => hts.transferVehicleNft(cfg, { tokenId: '0.0.3001', serial: 0, sender: '0.0.2', receiver: '0.0.3' }),
    /serial invalide/,
  );
  await assert.rejects(
    () => hts.transferVehicleNft(cfg, { tokenId: '0.0.3001', serial: 1, sender: 'bad', receiver: '0.0.3' }),
    /sender invalide/,
  );
  await assert.rejects(
    () => hts.transferVehicleNft(cfg, { tokenId: '0.0.3001', serial: 1, sender: '0.0.2', receiver: 'bad' }),
    /receiver invalide/,
  );
});

test('getNftInfo : serial invalide rejete avant reseau', async () => {
  const cfg = loadConfig({});
  await assert.rejects(() => hts.getNftInfo(cfg, { tokenId: '0.0.3001', serial: 'x' }), /serial invalide/);
  await assert.rejects(() => hts.getNftInfo(cfg, { tokenId: 'bad', serial: 1 }), /HTS_TOKEN_ID invalide/);
});

test('getAccountNftIds : accountId invalide rejete avant reseau', async () => {
  const cfg = loadConfig({});
  await assert.rejects(
    () => hts.getAccountNfts(cfg, { accountId: 'nope', tokenId: '0.0.3001' }),
    /accountId invalide/,
  );
});
