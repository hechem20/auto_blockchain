'use strict';

const fs = require('fs');
const path = require('path');

const DATA_DIR = path.resolve(__dirname, '..', 'data');
const DEFAULT_FILE = path.join(DATA_DIR, 'users-store.json');

function empty() { return { users: {} }; }

class UserStore {
  constructor(file = DEFAULT_FILE) {
    this.file = file;
    this.data = empty();
  }
  load() {
    try {
      const raw = fs.readFileSync(this.file, 'utf8');
      const parsed = JSON.parse(raw);
      this.data = { ...empty(), ...parsed };
    } catch { this.data = empty(); }
    if (!this.data.users) this.data.users = {};
  }
  save() {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmp = `${this.file}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(this.data, null, 2));
    fs.renameSync(tmp, this.file);
  }
  key(email) { return String(email || '').trim().toLowerCase(); }
  getUser(email) {
    const u = this.data.users[this.key(email)];
    return u ? { ...u } : null;
  }
  upsertUser(user) {
    const email = this.key(user.email);
    if (!email) throw new Error('email requis');
    const prev = this.data.users[email] || {};
    this.data.users[email] = {
      email,
      password: user.password ?? prev.password ?? '',
      role: user.role ?? prev.role ?? '',
      wallet: user.wallet ?? prev.wallet ?? '',
      name: user.name ?? prev.name ?? '',
      updatedAt: Date.now(),
    };
    this.save();
    return { ...this.data.users[email] };
  }
}

const userStore = new UserStore();
userStore.load();
module.exports = { UserStore, userStore };
