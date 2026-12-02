'use strict';

const fs = require('fs');
const path = require('path');

const DATA_DIR = path.resolve(__dirname, '..', 'data');
const DEFAULT_FILE = path.join(DATA_DIR, 'cars-store.json');

function empty() {
  return { cars: {}, ads: {} };
}

class CarStore {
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
    if (!this.data.cars) this.data.cars = {};
    if (!this.data.ads) this.data.ads = {};
  }

  save() {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmp = `${this.file}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(this.data, null, 2));
    fs.renameSync(tmp, this.file);
  }

  getCar(vin) {
    const c = this.data.cars[vin];
    return c ? { ...c } : null;
  }

  upsertCar(car) {
    if (!car || !car.vin) throw new Error('vin requis');
    const prev = this.data.cars[car.vin] || {};
    this.data.cars[car.vin] = { ...prev, ...car, services: car.services ?? prev.services ?? [], updatedAt: Date.now() };
    this.save();
    return { ...this.data.cars[car.vin] };
  }

  addService(vin, service) {
    const car = this.data.cars[vin];
    if (!car) throw new Error('voiture introuvable');
    if (!Array.isArray(car.services)) car.services = [];
    const entry = { ...service, timestamp: service.timestamp || Date.now() };
    car.services.push(entry);
    car.updatedAt = Date.now();
    this.save();
    return entry;
  }

  getServices(vin) {
    const car = this.data.cars[vin];
    return car && Array.isArray(car.services) ? [...car.services] : [];
  }

  listCars() {
    return Object.values(this.data.cars || {}).sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  }

  getAd(vin) {
    const a = this.data.ads[vin];
    return a ? { ...a } : null;
  }

  upsertAd(ad) {
    if (!ad || !ad.vin) throw new Error('vin requis');
    const prev = this.data.ads[ad.vin] || {};
    this.data.ads[ad.vin] = { ...prev, ...ad, active: true, updatedAt: Date.now() };
    this.save();
    return { ...this.data.ads[ad.vin] };
  }

  removeAd(vin) {
    if (this.data.ads[vin]) {
      this.data.ads[vin].active = false;
      this.data.ads[vin].updatedAt = Date.now();
      this.save();
    }
    return this.getAd(vin);
  }

  listAds({ activeOnly = true } = {}) {
    let all = Object.values(this.data.ads || {});
    if (activeOnly) all = all.filter((a) => a && a.active);
    return all.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
  }
}

const carStore = new CarStore();
carStore.load();

module.exports = { CarStore, carStore };
