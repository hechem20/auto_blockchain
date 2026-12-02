# Plan des modifications — Sections 1 & 2

> Ce document présente **ce qui va être ajouté** avant application.
> Principe : **additif uniquement**. Aucun contrat, aucune méthode métier, aucun écran existant n'est supprimé ou réécrit.

---

## 1. Décision d'architecture

```
┌──────────────────────────────┐        HTTP JSON        ┌──────────────────────────────┐
│  Flutter (acceuille)         │  ───────────────────►   │  Backend Node.js (backend/)  │
│  - aucun secret              │  X-API-Key (optionnel)  │  - .env (clés privées)       │
│  - lit un état public        │  ◄───────────────────   │  - @hashgraph/sdk            │
└──────────────────────────────┘                         │  - Client Hedera Testnet     │
                                                          └──────────────┬───────────────┘
                                                                         │ gRPC/TLS
                                                                         ▼
                                                          ┌──────────────────────────────┐
                                                          │ Hedera Testnet               │
                                                          │ (compte opérateur + HBAR)    │
                                                          └──────────────────────────────┘
```

**Pourquoi un backend ?** Une clé privée Hedera dans une app Flutter est extractible (APK/IPA/Web décompilables). Le SDK Hedera officiel est un SDK **Node.js / Java / Go** ; il n'existe pas de SDK Dart officiel maintenu. Le backend est donc à la fois la solution de sécurité et la solution technique.

**Réseau :** Hedera **Testnet** (`Client.forTestnet()`), avec le miroir public `https://testnet.mirrornode.hedera.com` et HashScan `https://hashscan.io/testnet`.

---

## 2. Fichiers créés

### 2.1 Backend (`C:\Users\DELL\Desktop\auto-main\backend`)

| Fichier | Rôle |
|---|---|
| `package.json` | Dépendances : `@hashgraph/sdk`, `express`, `cors`, `dotenv` |
| `.env.example` | Modèle de configuration (aucune vraie clé) |
| `.gitignore` | Ignore `.env`, `node_modules`, logs |
| `src/config.js` | Chargement + validation de la config, réseaux Hedera, masquage des clés |
| `src/hedera.js` | Client Hedera Testnet, statut, solde, info compte, création de compte, transfert HBAR contrôlé |
| `src/server.js` | API HTTP : `/api/health`, `/api/hedera/status`, `/api/hedera/account/:id` |
| `scripts/hederaSetup.js` | Création/configuration du compte Hedera (via compte opérateur existant) |
| `scripts/hederaStatus.js` | Vérification en ligne de commande |
| `test/config.test.js` | Tests unitaires de la configuration et des garde-fous |
| `README.md` | Guide d'exploitation |

### 2.2 Flutter (ajouts seulement)

| Fichier | Rôle |
|---|---|
| `acceuille/lib/hedera_service.dart` | Client HTTP vers le backend. **Aucune clé, aucune signature.** |
| `acceuille/lib/hedera_status_page.dart` | Écran minimal : état de connexion Hedera + solde opérateur |
| `acceuille/lib/main.dart` | **2 modifications** : 1 import + 1 entrée de menu « Hedera Testnet » dans le drawer |

---

## 3. Variables d'environnement

| Variable | Défaut | Description |
|---|---|---|
| `HEDERA_NETWORK` | `testnet` | `testnet`, `previewnet` ou `mainnet` |
| `HEDERA_OPERATOR_ID` | — | Compte opérateur, ex. `0.0.1234567` |
| `HEDERA_OPERATOR_KEY` | — | Clé privée (ECDSA ou ED25519, format DER ou hex) |
| `HEDERA_OPERATOR_KEY_TYPE` | `auto` | `auto`, `ecdsa`, `ed25519` |
| `HEDERA_MAX_TX_HBAR` | `5` | Frais max par transaction |
| `HEDERA_PAYOUT_CAP_HBAR` | `50` | Plafond d'un transfert HBAR (garde-fou) |
| `HEDERA_ALLOWED_RECIPIENTS` | vide | Liste blanche de comptes destinataires (`0.0.1,0.0.2`) |
| `ENABLE_TRANSFER_API` | `false` | Active `POST /api/hedera/transfer` (désactivé par défaut) |
| `API_KEY` | vide | Si défini, obligatoire dans l'en-tête `X-API-Key` |
| `PORT` | `4000` | Port du backend |
| `CORS_ORIGINS` | `*` | Origines autorisées |

Côté Flutter (au build, **jamais de secret**) :

```bash
flutter run --dart-define=HEDERA_API_URL=http://127.0.0.1:4000 --dart-define=HEDERA_API_KEY=...
```

---

## 4. Modèle de sécurité

1. **Aucune clé privée Hedera dans Flutter** — uniquement l'URL et, au besoin, une clé d'API (qui n'est pas un secret de signature).
2. **`.env` ignoré par Git** ; `.env.example` ne contient que des placeholders.
3. **Journalisation masquée** : les clés sont tronquées (`302e02…1a2b`) dans tous les logs.
4. **Garde-fous de transfert** : plafond (`HEDERA_PAYOUT_CAP_HBAR`), liste blanche, frais max, API de transfert désactivée par défaut.
5. **Démarrage dégradé** : si Hedera n'est pas configuré, le backend démarre quand même et renvoie `configured: false` ; Flutter affiche « non configuré » sans planter.
6. **Aucune donnée sensible en réponse HTTP** : jamais de clé, jamais de seed.

---

## 5. Procédure d'activation

1. Créer un compte **Hedera Testnet** sur <https://portal.hedera.com> (gratuit, ~1000 HBAR de test).
2. `cd backend && npm install`
3. `copy .env.example .env` puis renseigner `HEDERA_OPERATOR_ID` / `HEDERA_OPERATOR_KEY`.
4. `npm run setup:hedera` → vérifie le compte, affiche le solde et, si demandé, crée un compte applicatif.
5. `npm start` → API sur `http://127.0.0.1:4000`.
6. `flutter run --dart-define=HEDERA_API_URL=http://127.0.0.1:4000`
7. Ouvrir le menu ☰ → **Hedera Testnet**.

---

## 6. Ce qui n'est **pas** fait dans cette étape

- ❌ Écoute de `CarSold` / relayer (section 3)
- ❌ Bridge escrow / transfert de valeur (section 4)
- ❌ Tableau de bord complet des ventes (section 5)
- ❌ Tests d'intégration bout en bout (section 6)

Ces éléments viendront dans les étapes suivantes, sur ce socle.

---

## 7. Retour arrière

Suppression pure et simple de :

- `backend/`
- `docs/ANALYSE.md`, `docs/PLAN_HEDERA.md`
- `acceuille/lib/hedera_service.dart`, `acceuille/lib/hedera_status_page.dart`
- les 2 lignes ajoutées dans `acceuille/lib/main.dart`

Aucun autre fichier n'est touché, donc aucun risque de régression métier.

---

## 8. ?tat d'avancement ? Phases 2, 3, HSCS/HCS, HTS, HBAR ?

- ? Phase 2 : int?gration Hedera Testnet (backend + frontend), tests backend 77/77.
- ? Phase 3 : relayer (`src/relayer.js`, `src/store.js`) ? source Ganache ?limin?e :
  **Hedera uniquement** (`RELAYER_MODE=mock|live`).
- ? **HSCS** : d?ploiement de `auto.sol` (CarChain) sur Hedera Testnet via
  `npm run deploy:hedera` (RPC Hashio, chainId 296) + listener `src/chainListener.js`
  (polling `CarSold`, curseur persistant, confirmations).
- ? **HCS** : tra?abilit? du cycle de vie via `relayer.publishLifecycle`
  (`CAR_REGISTERED`, `AD_POSTED`, `AD_REMOVED`, `CAR_SOLD`, `SERVICE_LOGGED`,
  `NFT_MINTED`, `NFT_TRANSFERRED`, `PAYMENT_SENT`) sur `HEDERA_TOPIC_ID`.
- ? **HTS** : `src/hts.js` ? collection NFT des v?hicules, mint par VIN,
  transfert de propri?t?, lectures mirror node. Routes `/api/hts/*`,
  script `npm run setup:hts -- --create`, auto-mint optionnel (`HTS_AUTO_MINT`).
  ?critures **d?sactiv?es par d?faut** (`ENABLE_HTS_API=false`).
- ? **HBAR** : `src/paymentStore.js` + routes `/api/payments` ? paiement d'un
  v?hicule avec plafond, liste blanche, tra?abilit? `PENDING?CONFIRMED/FAILED`
  et publication HCS. **D?sactiv? par d?faut** (`ENABLE_TRANSFER_API=false`).

Reste : pont escrow / release, UI compl?te des ventes, confirmations Hedera,
activation sur Hedera Testnet (compte ECDSA + `.env`).
