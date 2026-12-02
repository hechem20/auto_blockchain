'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

process.env.RELAYER_MODE = 'mock';
process.env.HEDERA_HBAR_PER_PRICE_UNIT = '0.0001';

const { Store, emptyStore } = require('../src/store');
const relayer = require('../src/relayer');

function makeEvent(overrides = {}) {
  return {
    vin: 'TESTVIN001',
    seller: '0x1111111111111111111111111111111111111111',
    buyer: '0x2222222222222222222222222222222222222222',
    price: BigInt(45000),
    timestamp: BigInt(1700000000),
    txHash: '0xabc0000000000000000000000000000000000001',
    blockNumber: 7,
    logIndex: 0,
    ...overrides,
  };
}

test('handleCarSold en mode mock : enregistre et confirme la vente', async () => {
  const store = relayer.store;
  store.data.sales = {};
  const sale = await relayer.handleCarSold(makeEvent());

  assert.equal(sale.saleId, 'testvin001-0x2222222222222222222222222222222222222222');
  assert.equal(sale.status, 'CONFIRMED');
  assert.equal(sale.hedera.hcs.status, 'MOCKED');
  assert.equal(sale.hedera.payout.status, 'MOCKED');
  assert.ok(sale.chain.txHash.startsWith('0xabc'));
});

test('handleCarSold calcule le montant HBAR depuis le prix et le taux', async () => {
  const store = relayer.store;
  store.data.sales = {};
  const sale = await relayer.handleCarSold(makeEvent({ price: BigInt(10000), txHash: '0xdef' }));
  assert.equal(sale.amountHbar, Math.round(10000 * 0.0001));
});

test('retrySale : vente inexistante -> erreur', async () => {
  const store = relayer.store;
  store.data.sales = {};
  await assert.rejects(() => relayer.retrySale('unknown-sale'), /Sale not found/);
});

test('buildSaleId', () => {
  assert.equal(relayer.buildSaleId('VIN123', '0xABC'), 'vin123-0xabc');
});
