'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const os = require('node:os');
const path = require('node:path');

const { PaymentStore, buildPaymentId, PAYMENT_STATUS } = require('../src/paymentStore');

function tempPath() {
  return path.join(os.tmpdir(), `autoledger-pay-${Date.now()}-${Math.random().toString(36).slice(2)}.json`);
}

test('paymentStore initialise vide', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  assert.deepEqual(s.data.payments, {});
  assert.deepEqual(s.countByStatus(), { PENDING: 0, CONFIRMED: 0, FAILED: 0 });
});

test('buildPaymentId est deterministe', () => {
  const a = buildPaymentId('VIN1', '0.0.42', 12);
  const b = buildPaymentId('vin1', '0.0.42', 12);
  assert.equal(a, b);
  assert.equal(PAYMENT_STATUS.CONFIRMED, 'CONFIRMED');
});

test('savePayment / getPayment / update', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  s.savePayment({ paymentId: 'p1', vin: 'vin1', amountHbar: 5, status: 'PENDING' });
  assert.equal(s.getPayment('p1').status, 'PENDING');

  s.savePayment({ paymentId: 'p1', status: 'CONFIRMED', transactionId: '0.0.1@1.2' });
  const updated = s.getPayment('p1');
  assert.equal(updated.status, 'CONFIRMED');
  assert.equal(updated.transactionId, '0.0.1@1.2');
  assert.equal(updated.vin, 'vin1');
  assert.equal(updated.amountHbar, 5);

  assert.equal(s.getPayment('missing'), null);
});

test('savePayment exige un paymentId', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  assert.throws(() => s.savePayment({ vin: 'vin1' }), /paymentId requis/);
});

test('listPayments filtre par statut et VIN, tri decroissant', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  for (let i = 0; i < 5; i += 1) {
    s.savePayment({ paymentId: `p${i}`, vin: i % 2 ? 'vina' : 'vinb', status: i === 0 ? 'FAILED' : 'CONFIRMED', updatedAt: i });
  }
  assert.equal(s.listPayments({}).length, 5);
  assert.equal(s.listPayments({ status: 'FAILED' }).length, 1);
  assert.equal(s.listPayments({ vin: 'VINA' }).length, 2);
  assert.equal(s.listPayments({ limit: 2 })[0].paymentId, 'p4');
  assert.equal(s.listPayments({ limit: 2, offset: 2 })[0].paymentId, 'p2');
});

test('countByStatus', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  s.savePayment({ paymentId: 'a', status: 'CONFIRMED' });
  s.savePayment({ paymentId: 'b', status: 'FAILED' });
  s.savePayment({ paymentId: 'c', status: 'PENDING' });
  s.savePayment({ paymentId: 'd', status: 'INCONNU' });
  assert.deepEqual(s.countByStatus(), { PENDING: 2, CONFIRMED: 1, FAILED: 1 });
});

test('deletePayment', () => {
  const s = new PaymentStore(tempPath());
  s.load();
  s.savePayment({ paymentId: 'x', status: 'CONFIRMED' });
  assert.ok(s.getPayment('x'));
  s.deletePayment('x');
  assert.equal(s.getPayment('x'), null);
});

test('persistance entre deux instances', () => {
  const file = tempPath();
  const a = new PaymentStore(file);
  a.load();
  a.savePayment({ paymentId: 'persist', status: 'CONFIRMED', vin: 'vinz' });

  const b = new PaymentStore(file);
  b.load();
  assert.equal(b.getPayment('persist').vin, 'vinz');
});
