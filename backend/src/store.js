'use strict';

/**
 * Persistance simple (JSON) du relayer :
 *  - processed : cles d'evenements deja traites (txHash:logIndex)
 *  - sales     : registre des ventes detectees (id = vin + buyer)
 *  - cursor    : dernier bloc scanne sur la chaine (Hedera HSCS)
 */

const fs = require('fs');
const path = require('path');

const DATA_DIR = path.resolve(__dirname, '..', 'data');
const DEFAULT_FILE = path.join(DATA_DIR, 'relayer-store.json');

function emptyStore() {
  return { processed: {}, sales: {}, cursor: { blockNumber: 0, blockHash: null } };
}

class Store {
  constructor(file = DEFAULT_FILE) {
    this.file = file;
    this.data = emptyStore();
  }

  load() {
    try {
      const raw = fs.readFileSync(this.file, 'utf8');
      const parsed = JSON.parse(raw);
      this.data = { ...emptyStore(), ...parsed };
    } catch {
      this.data = emptyStore();
    }
    if (!this.data.processed) this.data.processed = {};
    if (!this.data.sales) this.data.sales = {};
    if (!this.data.cursor) this.data.cursor = { blockNumber: 0, blockHash: null };
  }

  save() {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmp = `${this.file}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(this.data, null, 2));
    fs.renameSync(tmp, this.file);
  }

  isProcessed(key) {
    return Object.prototype.hasOwnProperty.call(this.data.processed, key);
  }

  markProcessed(key) {
    this.data.processed[key] = { at: Date.now() };
    this.save();
  }

  getCursor() {
    return this.data.cursor || { blockNumber: 0, blockHash: null };
  }

  setCursor(cursor) {
    this.data.cursor = cursor;
    this.save();
  }

  getSale(saleId) {
    const sale = this.data.sales && this.data.sales[saleId];
    return sale ? { ...sale } : null;
  }

  saveSale(record) {
    if (!this.data.sales) this.data.sales = {};
    this.data.sales[record.saleId] = { ...record };
    this.save();
  }

  listSales(limit = 50, offset = 0) {
    const all = Object.values(this.data.sales || {});
    const sorted = all.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    const start = Math.max(0, Number(offset) || 0);
    const take = Math.max(0, Number(limit) || 50);
    return sorted.slice(start, start + take);
  }

  deleteSale(saleId) {
    if (this.data.sales) delete this.data.sales[saleId];
    this.save();
  }
}

module.exports = { Store, DEFAULT_FILE, emptyStore };
