'use strict';

/**
 * Registre des paiements HBAR (achats de vehicules).
 *
 * Chaque paiement est trace localement puis corrige a l'etat reseau
 * (CONFIRMED / FAILED) avec l'identifiant de transaction Hedera.
 */

const fs = require('fs');
const path = require('path');

const DATA_DIR = path.resolve(__dirname, '..', 'data');
const DEFAULT_FILE = path.join(DATA_DIR, 'payments-store.json');

const PAYMENT_STATUS = {
  PENDING: 'PENDING',
  CONFIRMED: 'CONFIRMED',
  FAILED: 'FAILED',
};

function empty() {
  return { payments: {} };
}

function buildPaymentId(vin, toAccountId, amountHbar) {
  return `${String(vin || '').toLowerCase()}-${String(toAccountId || '').toLowerCase()}-${Number(amountHbar)}`;
}

class PaymentStore {
  constructor(file = DEFAULT_FILE) {
    this.file = file;
    this.data = empty();
  }

  load() {
    try {
      const raw = fs.readFileSync(this.file, 'utf8');
      const parsed = JSON.parse(raw);
      this.data = { ...empty(), ...parsed };
    } catch {
      this.data = empty();
    }
    if (!this.data.payments) this.data.payments = {};
  }

  save() {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmp = `${this.file}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(this.data, null, 2));
    fs.renameSync(tmp, this.file);
  }

  getPayment(paymentId) {
    const p = this.data.payments[paymentId];
    return p ? { ...p } : null;
  }

  /**
   * Enregistre ou met a jour un paiement.
   * record : { paymentId, vin, buyer, seller, toAccountId, amountHbar, memo,
   *            status, transactionId, hashscanUrl, error }
   */
  savePayment(record) {
    if (!record || !record.paymentId) throw new Error('paymentId requis');
    const now = Date.now();
    const prev = this.data.payments[record.paymentId] || {};
    this.data.payments[record.paymentId] = {
      ...prev,
      ...record,
      createdAt: prev.createdAt || now,
      updatedAt: now,
    };
    this.save();
    return { ...this.data.payments[record.paymentId] };
  }

  listPayments({ limit = 50, offset = 0, status = null, vin = null } = {}) {
    let all = Object.values(this.data.payments || {});
    if (status) all = all.filter((p) => p.status === status);
    if (vin) all = all.filter((p) => String(p.vin).toLowerCase() === String(vin).toLowerCase());
    const sorted = all.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    const start = Math.max(0, Number(offset) || 0);
    const take = Math.max(0, Number(limit) || 50);
    return sorted.slice(start, start + take).map((p) => ({ ...p }));
  }

  countByStatus() {
    const counts = { PENDING: 0, CONFIRMED: 0, FAILED: 0 };
    for (const p of Object.values(this.data.payments || {})) {
      const k = p.status && counts[p.status] !== undefined ? p.status : 'PENDING';
      counts[k] += 1;
    }
    return counts;
  }

  deletePayment(paymentId) {
    if (this.data.payments) delete this.data.payments[paymentId];
    this.save();
  }
}

const paymentStore = new PaymentStore();
paymentStore.load();

module.exports = { PaymentStore, paymentStore, PAYMENT_STATUS, buildPaymentId, DEFAULT_FILE };
