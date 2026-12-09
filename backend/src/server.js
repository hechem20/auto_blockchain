'use strict';

/**
 * API HTTP du backend AutoLedger <-> Hedera.
 *
 * Securite :
 *  - la cle privee Hedera ne quitte jamais ce processus ;
 *  - aucune reponse ne contient de secret (la cle est masquee) ;
 *  - l'endpoint de transfert est desactive par defaut (ENABLE_TRANSFER_API=false) ;
 *  - si API_KEY est definie, l'en-tete X-API-Key est obligatoire sur /api/*.
 */

const express = require('express');
const cors = require('cors');

const { loadConfig, redactKey, normalizeAccountId } = require('./config');
const hedera = require('./hedera');
const hts = require('./hts');
const scModule = require('./sc');
const relayer = require('./relayer');
const { store } = relayer;
const { carStore } = require('./carStore');
const { userStore } = require('./userStore');
const { paymentStore, buildPaymentId } = require('./paymentStore');
const { createListener } = require('./chainListener');

function requestLogger(req, res, next) {
  const start = Date.now();
  res.on('finish', () => {
    const ms = Date.now() - start;
    // On ne loggue jamais les headers ni le body : ils peuvent contenir des secrets.
    console.log(`[api] ${req.method} ${req.path} -> ${res.statusCode} (${ms}ms)`);
  });
  next();
}

function apiKeyGuard(config) {
  return (req, res, next) => {
    if (!config.server.apiKey) return next();
    const provided = req.get('x-api-key');
    if (provided && provided === config.server.apiKey) return next();
    return res.status(401).json({ ok: false, error: 'unauthorized', message: 'X-API-Key invalide ou absente.' });
  };
}

function createRateLimiter({ windowMs = 60_000, max = 10 } = {}) {
  const hits = new Map();
  return (req, res, next) => {
    const now = Date.now();
    const key = req.ip || 'unknown';
    const entry = hits.get(key) || { count: 0, resetAt: now + windowMs };
    if (now > entry.resetAt) {
      entry.count = 0;
      entry.resetAt = now + windowMs;
    }
    entry.count += 1;
    hits.set(key, entry);
    if (entry.count > max) {
      return res.status(429).json({ ok: false, error: 'rate_limited', message: 'Trop de requetes, reessayez plus tard.' });
    }
    next();
  };
}

function errorHandler(err, req, res, _next) {
  const status =
    err instanceof hedera.HederaValidationError
      ? 400
      : err instanceof hedera.HederaConfigError
        ? 503
        : err.type === 'entity.parse.failed'
          ? 400
          : 500;

  if (status >= 500) console.error('[api] erreur:', err.message);

  res.status(status).json({
    ok: false,
    error: err.code || 'internal_error',
    message: err.message || 'Erreur interne.',
  });
}

function createApp(config = loadConfig()) {
  const app = express();
  app.disable('x-powered-by');

  app.use(
    cors({
      origin: config.server.corsOrigins.includes('*') ? true : config.server.corsOrigins,
    }),
  );
  app.use(express.json({ limit: '32kb' }));
  app.use(requestLogger);

  // Health check volontairement public : ne revele aucun secret.
  app.get('/api/health', (req, res) => {
    res.json({
      ok: true,
      service: 'autoledger-hedera-backend',
      uptimeSeconds: Math.round(process.uptime()),
      hedera: {
        configured: config.hedera.configured,
        network: config.network.key,
      },
    });
  });

  const guarded = apiKeyGuard(config);

  app.get('/api/hedera/status', guarded, async (req, res, next) => {
    try {
      res.json({ ok: true, data: await hedera.getStatus(config) });
    } catch (err) {
      next(err);
    }
  });

  app.get('/api/hedera/account/:accountId', guarded, async (req, res, next) => {
    try {
      const data = await hedera.getAccountInfo(config, req.params.accountId);
      res.json({ ok: true, data });
    } catch (err) {
      next(err);
    }
  });

  // Portefeuille public en lecture seule : solde + transactions recentes.
  // Accepte un compte Hedera (0.0.x) ou une adresse EVM (0x...).
  app.get('/api/hedera/wallet/:address', guarded, async (req, res, next) => {
    try {
      const limit = Math.min(Number(req.query.limit) || 25, 100);
      const data = await hedera.getWalletOverview(config, req.params.address, { limit });
      res.json({ ok: true, data });
    } catch (err) {
      next(err);
    }
  });

  app.get('/api/sales', guarded, (req, res) => {
    const limit = Math.min(Number(req.query.limit) || 50, 200);
    const offset = Math.max(0, Number(req.query.offset) || 0);
    res.json({ ok: true, data: { sales: store.listSales(limit, offset), stats: relayer.getStats() } });
  });

  app.get('/api/stats', guarded, (req, res) => {
    res.json({ ok: true, data: relayer.getStats() });
  });

  app.get('/api/sales/:saleId', guarded, (req, res, next) => {
    try {
      const sale = store.getSale(req.params.saleId);
      if (!sale) {
        return res.status(404).json({ ok: false, error: 'not_found', message: 'Vente introuvable.' });
      }
      res.json({ ok: true, data: { sale } });
    } catch (err) {
      next(err);
    }
  });

  app.post('/api/sales/:saleId/retry', guarded, async (req, res, next) => {
    try {
      const sale = await relayer.retrySale(req.params.saleId);
      res.json({ ok: true, data: { sale } });
    } catch (err) {
      next(err);
    }
  });

  const transferLimiter = createRateLimiter({ windowMs: 60_000, max: 10 });
  const htsLimiter = createRateLimiter({ windowMs: 60_000, max: 20 });

  /** Guard explicite : operations HTS ecrites, desactivees par defaut. */
  function requireHtsApi(req, res, next) {
    if (!config.server.enableHtsApi) {
      return res.status(403).json({
        ok: false,
        error: 'hts_api_disabled',
        message: 'ENABLE_HTS_API=false. Activez-le explicitement pour autoriser les ecritures HTS.',
      });
    }
    next();
  }

  app.post('/api/hedera/transfer', guarded, transferLimiter, async (req, res, next) => {
    try {
      if (!config.server.enableTransferApi) {
        return res.status(403).json({
          ok: false,
          error: 'transfer_api_disabled',
          message: 'ENABLE_TRANSFER_API=false. Activez-le explicitement pour autoriser les transferts.',
        });
      }
      const { toAccountId, amountHbar, memo } = req.body || {};
      const data = await hedera.transferHbar(config, { toAccountId, amountHbar, memo });
      res.json({ ok: true, data });
    } catch (err) {
      next(err);
    }
  });

  // --- HTS : NFT unique par voiture ---
  app.get('/api/hts/status', guarded, async (req, res, next) => {
    try {
      let collection = null;
      if (config.hts.tokenId) {
        try {
          collection = await hts.getCollectionInfo(config, config.hts.tokenId);
        } catch (err) {
          collection = { tokenId: config.hts.tokenId, error: err.message };
        }
      }
      res.json({
        ok: true,
        data: {
          configured: Boolean(config.hts.tokenId),
          tokenId: config.hts.tokenId,
          autoMint: config.hts.autoMint,
          writeApiEnabled: config.server.enableHtsApi,
          hashscanUrl: config.hts.tokenId ? hts.hashscanTokenUrl(config.network, config.hts.tokenId) : null,
          collection,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  app.post('/api/hts/collection', guarded, htsLimiter, requireHtsApi, async (req, res, next) => {
    try {
      const { name, symbol, memo, maxSupply } = req.body || {};
      const data = await hts.createNftCollection(config, { name, symbol, memo, maxSupply });
      res.json({
        ok: true,
        data,
        hint: `Ajoutez HTS_TOKEN_ID=${data.tokenId} dans backend/.env puis redemarrez le backend.`,
      });
    } catch (err) {
      next(err);
    }
  });

  app.post('/api/hts/mint', guarded, htsLimiter, requireHtsApi, async (req, res, next) => {
    try {
      const { vin, brand, model, tokenId, memo } = req.body || {};
      if (!vin) {
        return res.status(400).json({ ok: false, error: 'validation_error', message: 'vin requis.' });
      }
      const target = tokenId || config.hts.tokenId;
      if (!target) {
        return res.status(400).json({
          ok: false,
          error: 'hts_not_configured',
          message: 'HTS_TOKEN_ID absent. Creez la collection via POST /api/hts/collection.',
        });
      }
      const data = await hts.mintVehicleNft(config, {
        tokenId: target,
        car: { vin, brand, model },
        memo: memo || `mint:${vin}`,
      });

      // Trace locale : VIN -> (tokenId, serial)
      const car = carStore.getCar(String(vin).toUpperCase()) || carStore.getCar(vin) || {};
      carStore.upsertCar({
        ...car,
        vin: car.vin || vin,
        nft: { tokenId: data.tokenId, serial: data.serial, transactionId: data.transactionId, mintedAt: Date.now() },
      });

      relayer.publishLifecycle({
        type: 'NFT_MINTED',
        vin,
        tokenId: data.tokenId,
        serial: data.serial,
        transactionId: data.transactionId,
        at: Date.now(),
      });

      res.json({ ok: true, data });
    } catch (err) {
      next(err);
    }
  });

  app.get('/api/hts/nft/:vin', guarded, async (req, res, next) => {
    try {
      const car = carStore.getCar(req.params.vin);
      if (!car || !car.nft || !car.nft.serial) {
        return res.status(404).json({ ok: false, error: 'not_found', message: 'Aucun NFT pour ce VIN.' });
      }
      let onChain = null;
      try {
        onChain = await hts.getNftInfo(config, { tokenId: car.nft.tokenId, serial: car.nft.serial });
      } catch (err) {
        onChain = { error: err.message };
      }
      res.json({ ok: true, data: { vin: car.vin, nft: car.nft, onChain } });
    } catch (err) {
      next(err);
    }
  });

  app.get('/api/hts/account/:accountId/nfts', guarded, async (req, res, next) => {
    try {
      const nfts = await hts.getAccountNfts(config, {
        accountId: req.params.accountId,
        tokenId: req.query.tokenId || config.hts.tokenId,
        limit: req.query.limit,
      });
      res.json({ ok: true, data: { nfts } });
    } catch (err) {
      next(err);
    }
  });

  app.post('/api/hts/transfer', guarded, htsLimiter, requireHtsApi, async (req, res, next) => {
    try {
      const { vin, tokenId, serial, sender, receiver, memo } = req.body || {};
      let target = tokenId;
      let n = serial;
      if (vin && (!target || !n)) {
        const car = carStore.getCar(vin);
        if (car && car.nft) {
          target = target || car.nft.tokenId;
          n = n || car.nft.serial;
        }
      }
      const data = await hts.transferVehicleNft(config, {
        tokenId: target,
        serial: n,
        sender,
        receiver,
        memo: memo || (vin ? `transfer:${vin}` : ''),
      });

      if (vin) {
        const car = carStore.getCar(vin) || { vin };
        carStore.upsertCar({
          ...car,
          vin: car.vin || vin,
          nft: { ...(car.nft || {}), tokenId: data.tokenId, serial: data.serial, owner: data.receiver, transferredAt: Date.now() },
        });
        relayer.publishLifecycle({
          type: 'NFT_TRANSFERRED',
          vin,
          tokenId: data.tokenId,
          serial: data.serial,
          sender: data.sender,
          receiver: data.receiver,
          transactionId: data.transactionId,
          at: Date.now(),
        });
      }

      res.json({ ok: true, data });
    } catch (err) {
      next(err);
    }
  });

  // --- Paiements HBAR (achat d'un vehicule) ---
  app.get('/api/payments', guarded, (req, res) => {
    const limit = Math.min(Number(req.query.limit) || 50, 200);
    const offset = Math.max(0, Number(req.query.offset) || 0);
    res.json({
      ok: true,
      data: {
        payments: paymentStore.listPayments({
          limit,
          offset,
          status: req.query.status || null,
          vin: req.query.vin || null,
        }),
        counts: paymentStore.countByStatus(),
        transferApiEnabled: config.server.enableTransferApi,
      },
    });
  });

  app.get('/api/payments/:paymentId', guarded, (req, res) => {
    const payment = paymentStore.getPayment(req.params.paymentId);
    if (!payment) {
      return res.status(404).json({ ok: false, error: 'not_found', message: 'Paiement introuvable.' });
    }
    res.json({ ok: true, data: { payment } });
  });

  /**
   * Paye un vehicule en HBAR : le vendeur est credite depuis le compte
   * operateur. Desactive par defaut (ENABLE_TRANSFER_API=false).
   */
  app.post('/api/payments', guarded, transferLimiter, async (req, res) => {
    if (!config.server.enableTransferApi) {
      return res.status(403).json({
        ok: false,
        error: 'transfer_api_disabled',
        message: 'ENABLE_TRANSFER_API=false. Activez-le explicitement pour autoriser les paiements.',
      });
    }

    const { vin, seller, buyer, toAccountId, amountHbar, memo } = req.body || {};
    if (!vin) {
      return res.status(400).json({ ok: false, error: 'validation_error', message: 'vin requis.' });
    }
    const amount = Number(amountHbar);
    if (!Number.isFinite(amount) || amount <= 0) {
      return res.status(400).json({ ok: false, error: 'validation_error', message: 'amountHbar doit etre > 0.' });
    }

    // Destinataire : explicite, mapping vendeur, wallet enregistre, puis
    // compte operateur (comportement identique au relayer).
    let recipient = toAccountId ? normalizeAccountId(toAccountId) : null;
    if (!recipient && seller) {
      const mapped = (config.hedera.payoutAccounts || []).find(
        (a) => String(a.ethereumAddress).toLowerCase() === String(seller).toLowerCase(),
      );
      recipient = mapped ? mapped.accountId : null;

      if (!recipient) {
        const user = userStore.getUser(seller);
        recipient = user?.wallet ? normalizeAccountId(user.wallet) : null;
      }
    }
    if (!recipient && config.hedera.operatorId) {
      recipient = normalizeAccountId(config.hedera.operatorId);
    }
    if (!recipient) {
      return res.status(400).json({
        ok: false,
        error: 'validation_error',
        message: 'Aucun compte Hedera destinataire disponible (operateur non configure).',
      });
    }

    const paymentId = buildPaymentId(vin, recipient, amount);
    const record = paymentStore.savePayment({
      paymentId,
      vin: String(vin).toLowerCase(),
      buyer: buyer || '',
      seller: seller || '',
      toAccountId: recipient,
      amountHbar: amount,
      memo: memo || `purchase:${vin}`,
      status: 'PENDING',
      transactionId: null,
      hashscanUrl: null,
      error: null,
    });

    try {
      const result = await hedera.transferHbar(config, {
        toAccountId: recipient,
        amountHbar: amount,
        memo: record.memo,
      });
      const confirmed = paymentStore.savePayment({
        ...record,
        status: result.status === 'SUCCESS' ? 'CONFIRMED' : 'FAILED',
        transactionId: result.transactionId,
        hashscanUrl: result.hashscanUrl,
        error: result.status === 'SUCCESS' ? null : `status=${result.status}`,
      });
      relayer.publishLifecycle({
        type: 'PAYMENT_SENT',
        vin: record.vin,
        buyer: record.buyer,
        seller: record.seller,
        amountHbar: amount,
        transactionId: result.transactionId,
        at: Date.now(),
      });
      res.json({ ok: true, data: { payment: confirmed } });
    } catch (err) {
      const failed = paymentStore.savePayment({ ...record, status: 'FAILED', error: err.message });
      const status =
        err instanceof hedera.HederaValidationError
          ? 400
          : err instanceof hedera.HederaConfigError
            ? 503
            : 502;
      res.status(status).json({
        ok: false,
        error: err.code || 'payment_failed',
        message: err.message,
        data: { payment: failed },
      });
    }
  });

  // --- Cars / Ads (store-backed, remplace Ganache CarChain côté front) ---
  app.get('/api/cars', guarded, (req, res) => {
    res.json({ ok: true, data: { cars: carStore.listCars() } });
  });

  app.get('/api/cars/:vin', guarded, (req, res) => {
    const car = carStore.getCar(req.params.vin);
    if (!car) return res.status(404).json({ ok: false, error: 'not_found', message: 'Voiture introuvable.' });
    res.json({ ok: true, data: { car } });
  });

  app.post('/api/cars', guarded, async (req, res, next) => {
    try {
      const car = carStore.upsertCar(req.body || {});
      relayer.publishLifecycle({ type: 'CAR_REGISTERED', vin: car.vin, brand: car.brand, model: car.model, at: Date.now() });

      // HSCS : registerCar on-chain, lance EN PARALLELE du mint HTS pour
      // ne pas additionner les latences (best-effort, jamais rejetant).
      const scPromise = scModule.isConfigured(config)
        ? scModule
            .registerCar(config, car)
            .then((r) => {
              if (r.status === 'CONFIRMED' || r.status === 'SUBMITTED') {
                console.log(`[sc] registerCar ${car.vin} ${r.status} (${r.txHash})`);
              } else if (r.status === 'SKIPPED') {
                console.log(`[sc] registerCar ${car.vin} ignore: ${r.reason}`);
              }
              return r;
            })
            .catch((err) => {
              console.error(`[sc] registerCar ${car.vin} echoue:`, err.message);
              return { status: 'FAILED', txHash: null, error: err.message };
            })
        : Promise.resolve({ status: 'SKIPPED', txHash: null, reason: 'contract_absent' });

      // HTS auto-mint : NFT unique par voiture, jamais rejetant.
      let nft = car.nft || null;
      if (config.hts.autoMint && config.hts.tokenId && !nft) {
        try {
          const minted = await hts.mintVehicleNft(config, {
            tokenId: config.hts.tokenId,
            car,
            memo: `mint:${car.vin}`,
          });
          nft = {
            tokenId: minted.tokenId,
            serial: minted.serial,
            transactionId: minted.transactionId,
            mintedAt: Date.now(),
          };
          carStore.upsertCar({ ...car, nft });
          relayer.publishLifecycle({
            type: 'NFT_MINTED',
            vin: car.vin,
            tokenId: nft.tokenId,
            serial: nft.serial,
            transactionId: nft.transactionId,
            at: Date.now(),
          });
        } catch (err) {
          console.error(`[hts] auto-mint ${car.vin} echoue:`, err.message);
        }
      }

      const scResult = await scPromise;
      res.json({ ok: true, data: { car: carStore.getCar(car.vin) || car, nft, sc: scResult } });
    } catch (err) {
      next(err);
    }
  });

  app.get('/api/ads', guarded, (req, res) => {
    const activeOnly = req.query.active !== 'false';
    const ads = carStore.listAds({ activeOnly });
    res.json({ ok: true, data: { ads } });
  });

  app.get('/api/ads/:vin', guarded, (req, res) => {
    const ad = carStore.getAd(req.params.vin);
    if (!ad) return res.status(404).json({ ok: false, error: 'not_found', message: 'Annonce introuvable.' });
    res.json({ ok: true, data: { ad } });
  });

  app.post('/api/ads', guarded, async (req, res, next) => {
    try {
      const ad = carStore.upsertAd(req.body || {});
      relayer.publishLifecycle({ type: 'AD_POSTED', vin: ad.vin, price: ad.price, seller: ad.sellerEmail, at: Date.now() });

      // HSCS : postAd on-chain (best-effort, jamais rejetant).
      let sc = null;
      try {
        sc = await scModule.postAd(config, ad);
        if (sc.status === 'CONFIRMED' || sc.status === 'SUBMITTED') {
          console.log(`[sc] postAd ${ad.vin} ${sc.status} (${sc.txHash})`);
        } else if (sc.status === 'SKIPPED') {
          console.log(`[sc] postAd ${ad.vin} ignore: ${sc.reason}`);
        }
      } catch (err) {
        console.error(`[sc] postAd ${ad.vin} echoue:`, err.message);
        sc = { status: 'FAILED', txHash: null, error: err.message };
      }

      res.json({ ok: true, data: { ad, sc } });
    } catch (err) {
      next(err);
    }
  });

  app.delete('/api/ads/:vin', guarded, async (req, res) => {
    const ad = carStore.removeAd(req.params.vin);
    relayer.publishLifecycle({ type: 'AD_REMOVED', vin: req.params.vin, at: Date.now() });

    // HSCS : removeAd on-chain (best-effort).
    let sc = null;
    try {
      sc = await scModule.removeAd(config, req.params.vin);
    } catch (err) {
      console.error(`[sc] removeAd ${req.params.vin} echoue:`, err.message);
      sc = { status: 'FAILED', txHash: null, error: err.message };
    }

    res.json({ ok: true, data: { ad, sc } });
  });

  app.post('/api/ads/:vin/buy', guarded, async (req, res, next) => {
    try {
      const vin = req.params.vin;
      const ad = carStore.getAd(vin);
      if (!ad || !ad.active) return res.status(404).json({ ok: false, error: 'not_found', message: 'Annonce introuvable.' });
      const { buyerEmail, price } = req.body || {};
      const soldAd = { ...ad, active: false, buyerEmail: buyerEmail || '', soldPrice: price || ad.price, soldAt: Date.now() };
      carStore.upsertAd(soldAd);
      relayer.publishLifecycle({ type: 'CAR_SOLD', vin, buyer: buyerEmail || '', price: soldAd.soldPrice, seller: ad.sellerEmail, at: Date.now() });

      // HSCS : buyCar on-chain avec le compte acheteur (best-effort).
      // L'evenement CarSold emis par le contrat est ensuite detecte par le
      // chainListener -> relayer.handleCarSold (HCS + payout), idempotent.
      let sc = null;
      let txHash = 'hedera-pending';
      try {
        sc = await scModule.buyCar(config, { vin, price: soldAd.soldPrice });
        if (sc.txHash) txHash = sc.txHash;
        if (sc.status === 'SKIPPED') console.log(`[sc] buyCar ${vin} ignore: ${sc.reason}`);
      } catch (err) {
        console.error(`[sc] buyCar ${vin} echoue:`, err.message);
        sc = { status: 'FAILED', txHash: null, error: err.message };
      }

      res.json({ ok: true, data: { ad: soldAd, txHash, sc } });
    } catch (err) { next(err); }
  });

  app.get('/api/cars/:vin/services', guarded, (req, res) => {
    try { res.json({ ok: true, data: { services: carStore.getServices(req.params.vin) } }); }
    catch (err) { res.status(404).json({ ok: false, error: 'not_found', message: err.message }); }
  });

  app.post('/api/cars/:vin/services', guarded, (req, res, next) => {
    try {
      const entry = carStore.addService(req.params.vin, req.body || {});
      relayer.publishLifecycle({ type: 'SERVICE_LOGGED', vin: req.params.vin, serviceType: entry.serviceType, mileage: entry.mileage, mechanic: entry.mechanic || '', at: entry.timestamp || Date.now() });
      res.json({ ok: true, data: { service: entry } });
    } catch (err) { next(err); }
  });

  // --- Auth (remplace l'ancien Auth contract) ---
  app.post('/api/auth/register', guarded, (req, res, next) => {
    try {
      const { email, password, role, wallet, name } = req.body || {};
      if (!email || !password) {
        return res.status(400).json({ ok: false, error: 'validation_error', message: 'email et password requis.' });
      }
      const user = userStore.upsertUser({ email, password, role, wallet, name });
      res.json({ ok: true, data: { user: { email: user.email, role: user.role, wallet: user.wallet, name: user.name } } });
    } catch (err) { next(err); }
  });

  app.post('/api/auth/login', guarded, (req, res, next) => {
    try {
      const { email, password, role } = req.body || {};
      const user = userStore.getUser(email);
      if (!user || user.password !== String(password || '')) {
        return res.status(401).json({ ok: false, error: 'invalid_credentials', message: 'Email ou mot de passe incorrect.' });
      }
      if (role && user.role && user.role !== role) {
        return res.status(401).json({ ok: false, error: 'invalid_role', message: 'Rôle incorrect.' });
      }
      res.json({ ok: true, data: { user: { email: user.email, role: user.role, wallet: user.wallet, name: user.name } } });
    } catch (err) { next(err); }
  });

  app.get('/api/auth/user/:email', guarded, (req, res) => {
    const user = userStore.getUser(req.params.email);
    if (!user) return res.status(404).json({ ok: false, error: 'not_found', message: 'Utilisateur introuvable.' });
    res.json({ ok: true, data: { user: { email: user.email, role: user.role, wallet: user.wallet, name: user.name } } });
  });

  app.use((req, res) => {
    res.status(404).json({ ok: false, error: 'not_found', message: 'Route inconnue.' });
  });

  app.use(errorHandler);
  return app;
}

function start() {
  const config = loadConfig();
  const app = createApp(config);

  const { errors, warnings } = config.validation;
  console.log('──────────────────────────────────────────────');
  console.log(' AutoLedger — backend Hedera');
  console.log(` Reseau        : ${config.network.label}`);
  console.log(` Operateur     : ${config.hedera.operatorId || '(non configure)'}`);
  console.log(` Cle           : ${redactKey(config.hedera.operatorKey)}`);
  console.log(` Plafond HBAR  : ${config.hedera.payoutCapHbar}`);
  console.log(` API key       : ${config.server.apiKey ? 'activee' : 'desactivee'}`);
  console.log(` Transfert API : ${config.server.enableTransferApi ? 'activee' : 'desactivee'}`);
  console.log(` .env          : ${config.envExists ? config.envPath : 'ABSENT (copiez .env.example)'}`);
  warnings.forEach((w) => console.warn(` ⚠ ${w}`));
  errors.forEach((e) => console.error(` ✖ ${e}`));
  console.log('──────────────────────────────────────────────');

  if (!config.validation.ok) {
    console.error('Configuration invalide : le serveur demarre en mode degrade.');
  }

  const server = app.listen(config.server.port, config.server.host, () => {
    console.log(`[api] ecoute sur http://${config.server.host}:${config.server.port}`);

    // Demarrage du listener CarSold (Hedera HSCS via JSON-RPC)
    try {
      const stopListener = createListener({
        config,
        store: relayer.store,
        onCarSold: (ev) => relayer.handleCarSold(ev),
      }).start();
      server.stopListener = stopListener;
    } catch (err) {
      console.error('[relayer] echec demarrage listener:', err.message);
    }
  });

  const shutdown = (signal) => {
    console.log(`[api] ${signal} recu, arret...`);
    if (typeof server.stopListener === 'function') server.stopListener();
    hedera.resetClient();
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 5000).unref();
  };
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));

  return { app, server, config };
}

if (require.main === module) {
  start();
}

module.exports = { createApp, start };
