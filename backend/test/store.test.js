'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const os = require('node:os');
const path = require('node:path');

const { Store } = require('../src/store');

function tempStorePath() {
  return path.join(os.tmpdir(), `autoledger-store-${Date.now()}-${Math.random().toString(36).slice(2)}.json`);
}

test('store initialise un store vide', () => {
  const s = new Store(tempStorePath());
  s.load();
  assert.deepEqual(s.data.processed, {});
  assert.deepEqual(s.data.sales, {});
  assert.deepEqual(s.data.cursor, { blockNumber: 0, blockHash: null });
});

test('store marque et detecte un evenement traite', () => {
  const s = new Store(tempStorePath());
  s.load();
  s.markProcessed('0xtx:0');
  assert.equal(s.isProcessed('0xtx:0'), true);
  assert.equal(s.isProcessed('0xtx:1'), false);
});

test('store sauvegarde et recupere une vente', () => {
  const s = new Store(tempStorePath());
  s.load();
  s.saveSale({ saleId: 's1', status: 'CONFIRMED' });
  assert.equal(s.getSale('s1').status, 'CONFIRMED');
  assert.equal(s.getSale('missing'), null);
});

test('store liste les ventes par ordre decroissant', () => {
  const s = new Store(tempStorePath());
  s.load();
  for (let i = 0; i < 5; i += 1) {
    s.saveSale({ saleId: `s${i}`, updatedAt: i });
  }
  const all = s.listSales(50, 0);
  assert.equal(all.length, 5);
  assert.equal(all[0].saleId, 's4');
  assert.equal(all[4].saleId, 's0');
  assert.equal(s.listSales(2, 2)[0].saleId, 's2');
});

test('store purge', () => {
  const s = new Store(tempStorePath());
  s.load();
  s.saveSale({ saleId: 'to-delete', status: 'CONFIRMED' });
  assert.ok(s.getSale('to-delete'));
  s.deleteSale('to-delete');
  assert.equal(s.getSale('to-delete'), null);
});
