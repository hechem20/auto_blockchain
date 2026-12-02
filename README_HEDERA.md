# AutoLedger — Intégration Hedera (→ HBAR)

> Phase en cours : **Hedera uniquement** (Ganache éliminé de ce périmètre).

Ce projet combine actuellement :

- **Flutter** : application mobile de vente de voitures (`acceuille/`)
- **Hedera** : chaîne de test publique (Testnet)
- **CarChain** / **Auth** : smart contracts Solidity (`acceuille/lib/blockchain/`)

## Objectif de cette itération (Mission, sections 1 & 2)

Faire dialoguer l'application Flutter avec **Hedera Testnet**, sans jamais placer
une clé privée dans l'application.

```
Flutter ──HTTP──▶ Backend Node (backend/) ──SDK──▶ Hedera Testnet
   aucune clé           .env (serveur)        compte opérateur + HBAR
```

## Démarrage rapide

```bash
# 1. Backend
cd backend
npm install
cp .env.example .env
#    → renseigner HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY
npm run setup:hedera
npm start

# 2. Flutter
cd ..
flutter run \
  --dart-define=HEDERA_API_URL=http://127.0.0.1:4000 \
  --dart-define=HEDERA_API_KEY=<cle_du_backend_si_activee>
```

## Écrans / points d'entrée

- Menu ☰ (Drawer) → **Hedera Testnet** → `HederaStatusPage`
- `acceuille/lib/hedera_service.dart` : client HTTP uniquement (aucune clé, aucune signature)
- `backend/src/hedera.js` : wrapper officiel `@hashgraph/sdk` sur Hedera Testnet

## Sécurité

- `backend/.env` ignoré (`backend/.gitignore`), uniquement `.env.example` versionné.
- Clé opérateur masquée dans les logs.
- Garde-fous : plafond `HEDERA_PAYOUT_CAP_HBAR`, liste blanche `HEDERA_ALLOWED_RECIPIENTS`,
  frais max `HEDERA_MAX_TX_HBAR`, rate limit, transfert API désactivé par défaut.
- Vérification de la clé privée vs compte on-chain (détection d'ambiguïté DER → ECDSA/ED25519).

## Endpoints backend

- `GET /api/health`
- `GET /api/hedera/status` (header `X-API-Key`)
- `GET /api/hedera/account/:id` (header `X-API-Key`)
- `POST /api/hedera/transfer` (**désactivé** par défaut)
- `GET /api/sales` / `GET /api/sales/:saleId` / `POST /api/sales/:saleId/retry` / `GET /api/stats` (relayer)

## État Hedera actuel

```bash
curl -s http://127.0.0.1:4000/api/health
curl -s -H "X-API-Key: <cle>" http://127.0.0.1:4000/api/hedera/status
```

## Ce qui reste à faire (sections 3 à 6 de la mission)

1. Service de relayer → soumission sur Hedera (HCS / transfert HBAR).
2. Architecture de bridge (escrow, vérification, release, anti-double-dépense).
3. UI complète (ventes détectées, transactions Hedera, statut Pending/Confirmed/Failed).
4. Tests end-to-end.
