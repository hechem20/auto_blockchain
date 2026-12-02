'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const hedera = require('../src/hedera');

test('parsePrivateKey : detecte automatiquement une cle ECDSA DER', () => {
  const s = require('@hashgraph/sdk');
  const key = s.PrivateKey.generateECDSA();
  const parsed = hedera.parsePrivateKey(key.toStringDer(), 'auto');
  assert.ok(parsed.publicKey);
  assert.ok(
    parsed.publicKey.toStringDer() === key.publicKey.toStringDer(),
  );
});

test('parsePrivateKey : detecte automatiquement une cle ED25519 DER', () => {
  const s = require('@hashgraph/sdk');
  const key = s.PrivateKey.generateED25519();
  const parsed = hedera.parsePrivateKey(key.toStringDer(), 'auto');
  assert.ok(parsed.publicKey);
  assert.ok(
    parsed.publicKey.toStringDer() === key.publicKey.toStringDer(),
  );
});

test('parsePrivateKey : mode ecdsa refuse une cle ED25519', () => {
  const s = require('@hashgraph/sdk');
  const key = s.PrivateKey.generateED25519();
  assert.throws(
    () => hedera.parsePrivateKey(key.toStringDer(), 'ecdsa'),
    /Cle privee Hedera illisible/,
  );
});

test('parsePrivateKey : mode ed25519 refuse une cle ECDSA', () => {
  const s = require('@hashgraph/sdk');
  const key = s.PrivateKey.generateECDSA();
  assert.throws(
    () => hedera.parsePrivateKey(key.toStringDer(), 'ed25519'),
    /Cle privee Hedera illisible/,
  );
});

test('looksLikeDer', () => {
  assert.equal(hedera.looksLikeDer('302e020100300506032b657004220420ab'.padEnd(64, '0')), true);
  assert.equal(hedera.looksLikeDer('ab'.repeat(32)), false);
});
