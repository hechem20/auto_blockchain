# backend — AutoLedger ↔ Hedera

Passerelle backend **sans clé privée côté client**.

> Phase en cours : **Hedera uniquement** (Ganache éliminé de ce périmètre).

## Prérequis

- Node.js ≥ 20
- Compte **Hedera Testnet** : <https://portal.hedera.com>

## Installation

```bash
cd backend
npm install
cp .env.example .env
#    → renseigner HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY (cle ECDSA)
npm run setup:hedera
npm run deploy:hedera   # deploie CarChain (auto.sol) sur Hedera Testnet + ecrit CARCHAIN_CONTRACT_ADDRESS
npm start
```

### Smart Contract Service (HSCS)

- `npm run deploy:hedera` compile `acceuille/lib/blockchain/auto.sol` (CarChain) et le
  dépose sur Hedera Testnet via le JSON-RPC relay (Hashio, chainId 296).
- L'adresse déployée est écrite dans `.env` (`CARCHAIN_CONTRACT_ADDRESS`).
- Au démarrage, le backend écoute les événements `CarSold` du contrat
  (`src/chainListener.js`, polling + curseur persistant) et les traite via le relayer.
- Sans `CARCHAIN_CONTRACT_ADDRESS`, l'écoute est désactivée (mode dégradé).

### Consensus Service (HCS)

- `HEDERA_TOPIC_ID` : topic pour la traçabilité du cycle de vie.
- Le relayer publie `CAR_REGISTERED`, `AD_POSTED`, `AD_REMOVED`, `CAR_SOLD`,
  `SERVICE_LOGGED`, `NFT_MINTED`, `NFT_TRANSFERRED`, `PAYMENT_SENT`
  (`relayer.publishLifecycle`) et les ventes (`RELAYER_MODE=live`).

### Token Service (HTS) — NFT unique par voiture

```bash
npm run setup:hts -- --create   # cree la collection NFT -> ecrit HTS_TOKEN_ID dans .env
```

- Collection NFT (`NON_FUNGIBLE_UNIQUE`, supply FINITE, admin/supply key = opérateur).
- Metadata compact `{"vin":"...","b":"...","m":"..."}` (limite HTS : 100 octets).
- Routes (lectures libres, **écritures désactivées par défaut** via `ENABLE_HTS_API=false`) :

| Méthode | Route | Droit |
|---|---|---|
| GET | `/api/hts/status` | `X-API-Key` |
| POST | `/api/hts/collection` | `ENABLE_HTS_API=true` |
| POST | `/api/hts/mint` | `ENABLE_HTS_API=true` |
| GET | `/api/hts/nft/:vin` | `X-API-Key` |
| GET | `/api/hts/account/:accountId/nfts` | `X-API-Key` |
| POST | `/api/hts/transfer` | `ENABLE_HTS_API=true` |

- `HTS_AUTO_MINT=true` : frappe automatique du NFT à chaque `POST /api/cars`
  (jamais rejetant — un échec est loggé, la voiture est enregistrée quand même).
- Lecture via mirror node REST (aucune clé privée) ; écriture via le SDK.

### Paiements HBAR

| Méthode | Route | Droit |
|---|---|---|
| GET | `/api/payments`, `/api/payments/:id` | `X-API-Key` |
| POST | `/api/payments` | `ENABLE_TRANSFER_API=true` |

- Destinataire : `toAccountId` (0.0.x) ou mapping `HEDERA_PAYOUT_ACCOUNTS`
  (`adresseEVM=compteHedera`). Sans destinaire → 400 explicite.
- Plafond `HEDERA_PAYOUT_CAP_HBAR` + liste blanche `HEDERA_ALLOWED_RECIPIENTS`.
- Chaque paiement est tracé (`paymentStore`) : `PENDING` → `CONFIRMED`/`FAILED`
  avec `transactionId` + lien HashScan, puis publié sur le topic HCS.

## Endpoints

| Méthode | Route | Auth | Description |
|---|---|---|---|
| GET | `/api/health` | — | Santé globale + état Hedera |
| GET | `/api/hedera/status` | `X-API-Key` | État du compte opérateur (solde, nœud, réseau) |
| GET | `/api/hedera/account/:id` | `X-API-Key` | Infos publiques d'un compte (`0.0.x`) |
| POST | `/api/hedera/transfer` | `X-API-Key` | **Désactivé par défaut** (`ENABLE_TRANSFER_API`) |
| GET | `/api/cars` | `X-API-Key` | Voitures enregistrées (store) |
| GET/POST | `/api/cars`, `/api/cars/:vin` | `X-API-Key` | Lecture / enregistrement d'une voiture |
| GET/POST/DELETE | `/api/ads`… | `X-API-Key` | Annonces (post, remove, buy) |
| GET/POST | `/api/cars/:vin/services` | `X-API-Key` | Historique / ajout de services |
| POST | `/api/auth/register`, `/api/auth/login` | `X-API-Key` | Auth (remplace Auth contract) |
| GET | `/api/sales` | `X-API-Key` | Ventes détectées (relayer) |
| GET | `/api/hts/status`, `/api/hts/nft/:vin`, `/api/hts/account/:id/nfts` | `X-API-Key` | État NFT (lecture mirror node) |
| POST | `/api/hts/collection`, `/api/hts/mint`, `/api/hts/transfer` | `ENABLE_HTS_API=true` | Écritures HTS |
| GET | `/api/payments` | `X-API-Key` | Registre des paiements HBAR |
| POST | `/api/payments` | `ENABLE_TRANSFER_API=true` | Paiement d'un véhicule en HBAR |
| GET | `/api/sales/:saleId` | `X-API-Key` | Détail d'une vente |
| POST | `/api/sales/:saleId/retry` | `X-API-Key` | Retenter le traitement Hedera d'une vente |
| GET | `/api/stats` | `X-API-Key` | Statistiques du relayer |

Exemple :

```bash
curl -s http://127.0.0.1:4000/api/health
curl -s -H "X-API-Key: $API_KEY" http://127.0.0.1:4000/api/hedera/status
curl -s -H "X-API-Key: $API_KEY" http://127.0.0.1:4000/api/sales
```

## Sécurité

- La clé opérateur vit **exclusivement** dans `backend/.env` (ignoré par Git).
- Aucun endpoint ne renvoie la clé ni la seed.
- Clé masquée dans les logs (`302e02...1a2b`).
- Transferts contrôlés : `HEDERA_PAYOUT_CAP_HBAR`, `HEDERA_ALLOWED_RECIPIENTS`,
  `HEDERA_MAX_TX_HBAR`, rate limit, désactivation par défaut.
- La clé privée est **vérifiée** contre le compte on-chain à chaque appel statut
  (détecte les clés DER ambiguës comme l'écrasement silencieux `ECDSA`/`ED25519`).
- L'API peut démarrer en mode dégradé si Hedera n'est pas configuré.

## Tests

```bash
npm test
```

Couverture : configuration & validation, garde-fous (plafond, liste blanche,
montant), parsing de clés, API (auth, 404, validation, mode dégradé), store,
relayer (mode mock).

## Étape suivante de la mission

Pont escrow / release HBAR, UI complète des ventes, confirmations Hedera — voir `docs/`.
