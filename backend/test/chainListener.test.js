'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { normalizeLog, eventKey, CARCHAIN_ABI } = require('../src/chainListener');
const { ethers } = require('ethers');

const iface = new ethers.Interface(CARCHAIN_ABI);

function makeLog(overrides = {}) {
  const encoded = iface.encodeEventLog('CarSold', [
    'VIN123',
    '0x1111111111111111111111111111111111111111',
    '0x2222222222222222222222222222222222222222',
    1500n,
    1700000000n,
  ]);
  return {
    topics: encoded.topics,
    data: encoded.data,
    transactionHash: overrides.txHash || '0xabc123',
    blockNumber: overrides.blockNumber ?? 42,
    index: overrides.logIndex ?? 7,
  };
}

test('normalizeLog decode correctement un CarSold', () => {
  const ev = normalizeLog(makeLog());
  assert.equal(ev.vin, 'VIN123');
  assert.equal(ev.seller, '0x1111111111111111111111111111111111111111');
  assert.equal(ev.buyer, '0x2222222222222222222222222222222222222222');
  assert.equal(ev.price, 1500n);
  assert.equal(ev.timestamp, 1700000000n);
  assert.equal(ev.txHash, '0xabc123');
  assert.equal(ev.blockNumber, 42);
  assert.equal(ev.logIndex, 7);
});

test('eventKey est stable et unique par log', () => {
  const a = normalizeLog(makeLog({ logIndex: 1 }));
  const b = normalizeLog(makeLog({ logIndex: 2 }));
  assert.equal(eventKey(a), '0xabc123:1');
  assert.notEqual(eventKey(a), eventKey(b));
});
