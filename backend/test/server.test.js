'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { loadConfig } = require('../src/config');
const { createApp } = require('../src/server');

function listen(app) {
  return new Promise((resolve) => {
    const server = app.listen(0, '127.0.0.1', () => {
      const { port } = server.address();
      resolve({ server, baseUrl: `http://127.0.0.1:${port}` });
    });
  });
}

async function withServer(app, fn) {
  const { server, baseUrl } = await listen(app);
  try {
    await fn(baseUrl);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('GET /api/health est public et ne revele aucun secret', async () => {
  const config = loadConfig({ API_KEY: 'secret-test' });
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/health`);
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.ok, true);
    assert.equal(body.hedera.configured, false);
    assert.ok(!JSON.stringify(body).toLowerCase().includes('secret-test'));
  });
});

test('GET /api/hedera/status exige la cle API quand elle est definie', async () => {
  const config = loadConfig({ API_KEY: 'secret-test' });
  await withServer(createApp(config), async (baseUrl) => {
    const unauthorized = await fetch(`${baseUrl}/api/hedera/status`);
    assert.equal(unauthorized.status, 401);

    const res = await fetch(`${baseUrl}/api/hedera/status`, {
      headers: { 'x-api-key': 'secret-test' },
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.data.configured, false);
    assert.equal(body.data.reason, 'not_configured');
  });
});

test('GET /api/hedera/status sans API_KEY est accessible', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hedera/status`);
    assert.equal(res.status, 200);
  });
});

test('POST /api/hedera/transfer est desactive par defaut', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hedera/transfer`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ toAccountId: '0.0.2', amountHbar: 1 }),
    });
    const body = await res.json();
    assert.equal(res.status, 403);
    assert.equal(body.error, 'transfer_api_disabled');
  });
});

test('GET /api/hedera/account/:id valide le format', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hedera/account/invalide`);
    const body = await res.json();
    assert.equal(res.status, 400);
    assert.equal(body.error, 'HEDERA_VALIDATION');
  });
});

test('route inconnue : 404 JSON', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/nope`);
    const body = await res.json();
    assert.equal(res.status, 404);
    assert.equal(body.error, 'not_found');
  });
});

// --- HTS ---

test('GET /api/hts/status reflete la configuration sans secret', async () => {
  const config = loadConfig({ API_KEY: 'secret-test' });
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hts/status`, { headers: { 'x-api-key': 'secret-test' } });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.data.configured, false);
    assert.equal(body.data.tokenId, null);
    assert.equal(body.data.autoMint, false);
    assert.equal(body.data.writeApiEnabled, false);
    assert.ok(!JSON.stringify(body).includes('secret-test'));
  });
});

test('GET /api/hts/status honore X-API-Key', async () => {
  const config = loadConfig({ API_KEY: 'secret-test' });
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hts/status`);
    assert.equal(res.status, 401);
  });
});

test('ecritures HTS desactivees par defaut (ENABLE_HTS_API=false)', async () => {
  const config = loadConfig({ HTS_TOKEN_ID: '0.0.3001' });
  await withServer(createApp(config), async (baseUrl) => {
    const mint = await fetch(`${baseUrl}/api/hts/mint`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ vin: 'VIN1' }),
    });
    const mintBody = await mint.json();
    assert.equal(mint.status, 403);
    assert.equal(mintBody.error, 'hts_api_disabled');

    const collection = await fetch(`${baseUrl}/api/hts/collection`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({}),
    });
    const collectionBody = await collection.json();
    assert.equal(collection.status, 403);
    assert.equal(collectionBody.error, 'hts_api_disabled');

    const transfer = await fetch(`${baseUrl}/api/hts/transfer`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ tokenId: '0.0.3001', serial: 1, sender: '0.0.2', receiver: '0.0.3' }),
    });
    const transferBody = await transfer.json();
    assert.equal(transfer.status, 403);
    assert.equal(transferBody.error, 'hts_api_disabled');
  });
});

test('POST /api/hts/mint exige un vin (api activee)', async () => {
  const config = loadConfig({ ENABLE_HTS_API: 'true', HTS_TOKEN_ID: '0.0.3001' });
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hts/mint`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({}),
    });
    const body = await res.json();
    assert.equal(res.status, 400);
    assert.equal(body.error, 'validation_error');
  });
});

test('POST /api/hts/mint sans collection : 400 clair', async () => {
  const config = loadConfig({ ENABLE_HTS_API: 'true' });
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hts/mint`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ vin: 'VIN1' }),
    });
    const body = await res.json();
    assert.equal(res.status, 400);
    assert.equal(body.error, 'hts_not_configured');
  });
});

test('GET /api/hts/nft/:vin renvoie 404 sans NFT', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/hts/nft/0.0.0.0.0.0`);
    const body = await res.json();
    assert.equal(res.status, 404);
    assert.equal(body.error, 'not_found');
  });
});

// --- Paiements HBAR ---

test('POST /api/payments est desactive par defaut', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/payments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ vin: 'VIN1', toAccountId: '0.0.42', amountHbar: 1 }),
    });
    const body = await res.json();
    assert.equal(res.status, 403);
    assert.equal(body.error, 'transfer_api_disabled');
  });
});

test('POST /api/payments valide vin et montant avant tout appel reseau', async () => {
  const config = loadConfig({ ENABLE_TRANSFER_API: 'true' });
  await withServer(createApp(config), async (baseUrl) => {
    const noVin = await fetch(`${baseUrl}/api/payments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ toAccountId: '0.0.42', amountHbar: 1 }),
    });
    assert.equal(noVin.status, 400);
    assert.equal((await noVin.json()).error, 'validation_error');

    const badAmount = await fetch(`${baseUrl}/api/payments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ vin: 'VIN1', toAccountId: '0.0.42', amountHbar: -5 }),
    });
    assert.equal(badAmount.status, 400);

    const badRecipient = await fetch(`${baseUrl}/api/payments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ vin: 'VIN1', amountHbar: 1 }),
    });
    assert.equal(badRecipient.status, 400);
    assert.match((await badRecipient.json()).message, /Destinataire/);
  });
});

test('GET /api/payments liste le registre (statuts vides)', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/payments`);
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.ok(Array.isArray(body.data.payments));
    assert.equal(body.data.transferApiEnabled, false);
    const counts = body.data.counts;
    for (const key of ['PENDING', 'CONFIRMED', 'FAILED']) {
      assert.equal(typeof counts[key], 'number');
      assert.ok(counts[key] >= 0);
    }
    const total = Object.values(counts).reduce((a, b) => a + b, 0);
    assert.ok(total >= body.data.payments.length);
  });
});

test('GET /api/payments/:id inconnu -> 404', async () => {
  const config = loadConfig({});
  await withServer(createApp(config), async (baseUrl) => {
    const res = await fetch(`${baseUrl}/api/payments/does-not-exist`);
    const body = await res.json();
    assert.equal(res.status, 404);
    assert.equal(body.error, 'not_found');
  });
});
