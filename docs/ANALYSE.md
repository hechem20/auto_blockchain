# Analyse préalable — projet `acceuille` (AutoLedger / AutoMarket)

> Périmètre de ce document : **section 1 de la mission** (analyse) et préparation de la **section 2** (intégration Hedera Testnet).
> Aucun fichier existant n'a été supprimé ou réécrit pour produire cette analyse.

---

## 1. Vue d'ensemble

| Élément | Valeur constatée |
|---|---|
| Type de projet | Application **Flutter** (Dart 3, Flutter 3.32) |
| Nom du package | `acceuille` |
| Point d'entrée | `acceuille/lib/main.dart` → `void main()` → `HomeScreen()` |
| Chaîne utilisée | **Ganache** local, JSON-RPC `http://127.0.0.1:7545`, `chainId = 1337` |
| Accès chaîne | `web3dart ^2.7.3` + `http` |
| Contrats | `CarChain` (`lib/blockchain/auto.sol`) et `Auth` (`lib/blockchain/auth.sol`) |
| Backend | **Aucun** (tout est exécuté depuis l'application Flutter) |
| Base de données | Aucune |
| Tests | Uniquement le test widget généré par Flutter (`test/widget_test.dart`) |
| Gestion des secrets | **Aucune** : clés privées et mots de passe en dur dans le code |

L'application est un marché de voitures d'occasion avec trois rôles : **Manufacturer** (fabricant), **Seller** (vendeur), **Mechanic** (mécanicien). Chaque rôle a son tableau de bord.

---

## 2. Cartographie des fichiers

### 2.1 Fichiers Dart

| Fichier | Taille | Rôle |
|---|---|---|
| `lib/main.dart` | ~3 660 lignes | Entrée de l'app, `HomeScreen` (catalogue), `BlockchainService` (lecture/achat), `CarFullReportScreen`, `AdDetailsScreen`, `FullScreenImageViewer` |
| `lib/conn.dart` | 745 lignes | `LoginPage` : authentification via le contrat `Auth` |
| `lib/register.dart` | ~1 000 lignes | `RegisterPage` : inscription, création du wallet, appel `Auth.addItem` |
| `lib/vend.dart` | ~2 700 lignes | `SellerDashboard`, `BlockchainService` vendeur (`postAd`, `removeAd`, `getAllCarsForSale`) |
| `lib/owner.dart` | ~2 000 lignes | Tableau de bord propriétaire/fabricant (`FactoryDashboard`) |
| `lib/mecan.dart` | ~1 900 lignes | Tableau de bord mécanicien (`MechanicDashboard`), ajout de logs d'entretien |
| `lib/auto.dart` | 681 lignes | `AnalyticsScreen` avec son **propre `main()`** : écran autonome/legacy, non importé par `main.dart` |

### 2.2 Contrats Solidity

| Fichier | Contrat | Fonctions principales |
|---|---|---|
| `lib/blockchain/auto.sol` | `CarChain` | `registerCar`, `addServiceLog`, `postAd`, `removeAd`, `buyCar`, `updateCarMileage`, getters (`getCar`, `getAd`, `getSaleInfo`, `getOwnershipHistory`, …) |
| `lib/blockchain/auth.sol` | `Auth` | `addItem(email, password, role, wallet)`, `getUser(email)` |

Événements de `CarChain` :

```solidity
event CarRegistered(string indexed vin, string brand, string model, uint256 timestamp);
event ServiceLogged(string indexed vin, uint256 newMileage, string serviceType, string notes, uint256 timestamp);
event AdPosted(string indexed vin, uint256 price, address seller);
event AdRemoved(string indexed vin);
event CarSold(string indexed vin, address indexed seller, address indexed buyer, uint256 price, uint256 timestamp);
event OwnershipTransferred(string indexed vin, address indexed previousOwner, address indexed newOwner, uint256 timestamp);
```

L'événement **`CarSold`** est bien celui qui matérialise une vente :
`vin`, `seller`, `buyer`, `price`, `timestamp`.

---

## 3. Points de connexion à Ganache

| Fichier | Ligne | Constante |
|---|---|---|
| `lib/main.dart` | 110 | `_rpcUrl = "HTTP://127.0.0.1:7545"` |
| `lib/conn.dart` | 30 | `rpcUrl = "HTTP://127.0.0.1:7545"` |
| `lib/vend.dart` | 18 | `_rpcUrl = "HTTP://127.0.0.1:7545"` |
| `lib/owner.dart` | 12 | `_rpcUrl = "HTTP://127.0.0.1:7545"` |
| `lib/mecan.dart` | 13 | `_rpcUrl = "HTTP://127.0.0.1:7545"` |
| `lib/register.dart` | 37 | getter `rpcUrl` (même cible) |

`chainId: 1337` est codé en dur dans chaque `sendTransaction` (`main.dart:1364`, `vend.dart:1214/1235`, `owner.dart`, `mecan.dart`, `register.dart`).

### 3.1 Adresses de contrats — incohérence à corriger plus tard

| Contrat | Adresse utilisée | Fichiers |
|---|---|---|
| `CarChain` | `0x80D60acF5997e6669e77415B4981D5dAccE66712` | `main.dart`, `vend.dart`, `owner.dart`, `mecan.dart` |
| `Auth` | `0x5FEBD22637546755FCD99996815d97C16445d955` | `conn.dart`, `register.dart` |
| `Auth` | `0xF700b7a41f23f8aEd834311B2636ed89a03b7AeB` | `vend.dart` |

⚠️ **Deux adresses différentes pour `Auth`.** Selon le déploiement Ganache réel, l'un des deux écrans (connexion/inscription vs. profil vendeur) peut lire un contrat vide. Ce n'est pas corrigé ici (hors périmètre sections 1–2) mais doit être aligné sur une configuration unique.

---

## 4. Wallets et clés privées (inventaire)

Deux clés privées distinctes sont présentes **en clair** dans le code :

| Clé (tronquée) | Fichiers | Usage |
|---|---|---|
| `0x1352a374…d4380` | `lib/main.dart:111` | Signature de `buyCar` (acheteur) |
| `0x7e76ccae…cda6c` | `lib/register.dart:43`, `lib/vend.dart:19`, `lib/owner.dart:13`, `lib/mecan.dart:14` | Signature des écritures (vendeur, fabricant, mécanicien) |

Ces clés sont des clés **Ganache de test**, sans valeur réelle, mais le modèle est dangereux :

- un binaire Flutter (APK/IPA/Web) est **décompilable** : les clés sont extractibles ;
- la même clé sert pour plusieurs rôles, donc aucune séparation des privilèges ;
- le mot de passe utilisateur est stocké **en clair on-chain** dans `Auth.ItemsInInventory`.

**Décision pour la section 2 :** aucune clé Hedera ne sera ajoutée côté Flutter. La clé opérateur Hedera vit uniquement dans `backend/.env` (ignoré par Git), et Flutter ne parle qu'à une API HTTP backend.

---

## 5. Flux de vente actuel (bout en bout)

```
SellerDashboard (vend.dart)
  └─ _postAd() ──► BlockchainService.postAd()
                     └─ CarChain.postAd(vin, price, mileage, phone, description, image, email)
                          └─ event AdPosted

HomeScreen (main.dart) ──► AdDetailsScreen
  └─ _processOrder()
       └─ BlockchainService.buyCar(vin, price)   [signé avec la clé 0x1352…]
            └─ CarChain.buyCar(vin, price)
                 ├─ require(annonce active)
                 ├─ require(prix >= prix annonce)
                 ├─ require(vendeur != acheteur)
                 ├─ saleInfo[vin] = SaleInfo(price, now, buyer, seller, true)
                 ├─ ownershipHistory[vin].push(...)
                 ├─ purchaseCount[buyer] += 1
                 └─ emit CarSold(vin, seller, buyer, price, timestamp)
                    emit OwnershipTransferred(...)
                    emit AdRemoved(vin)
       └─ Dialog "Achat réussi" avec le hash de transaction Ganache
```

### 5.1 Constat majeur : aucun transfert de valeur sur Ganache

`CarChain.buyCar` est **`nonpayable`** et n'utilise pas `msg.value`. Le « prix » est un `uint256` exprimé en dinars (affiché « DT »), pas en wei. Acheter une voiture ne déplace donc **aucun ETH** : c'est uniquement une mise à jour d'état + des événements.

Conséquence directe pour la suite (section 4 de la mission) : il n'existe aujourd'hui **aucun actif verrouillé** à pontifier. Un bridge réel devra d'abord introduire un mécanisme d'escrow (`msg.value` ou token ERC-20). C'est précisément ce que documentera l'architecture distincte.

### 5.2 Aucun écouteur d'événements

Aucun code (Dart ou autre) n'écoute `CarSold`. La vente est uniquement constatée par l'UI au retour de `sendTransaction`. Il n'y a ni indexation, ni reprise sur panne, ni idempotence.

---

## 6. Dépendances (`pubspec.yaml`)

```yaml
web3dart: ^2.7.3
http: ^1.6.0
dio: ^5.9.0
google_generative_ai: ^0.4.6
mobile_scanner: ^7.1.4
image_picker: ^1.0.7
qr_flutter: ^4.1.0
google_mlkit_text_recognition: ^0.13.0
crypto: ^3.0.7
google_fonts: ^6.1.0
intl: ^0.20.2
```

Aucune dépendance Hedera n'existe (ni côté Flutter, ni côté serveur). Aucun fichier `.env`, aucun backend.

---

## 7. Risques et dette technique identifiés

| # | Risque | Gravité | Traitement |
|---|---|---|---|
| 1 | Clés privées en dur dans Flutter | Élevée | Section 2 : les clés Hedera restent côté backend. Migration des clés Ganache à planifier. |
| 2 | Mots de passe en clair on-chain | Élevée | Hors périmètre ; à remplacer par un hash + sel. |
| 3 | `CarChain` sans contrôle d'accès (`registerCar`, `addServiceLog`, `buyCar` ouverts) | Moyenne | Hors périmètre ; à traiter avant toute valeur réelle. |
| 4 | Adresse `Auth` incohérente | Moyenne | À unifier via configuration. |
| 5 | Aucune gestion de panne réseau (Ganache offline) | Moyenne | Partiellement géré (`try/catch`), à uniformiser. |
| 6 | Aucun test métier | Moyenne | Section 6 de la mission. |
| 7 | `auto.dart` contient un `main()` concurrent | Faible | Fichier non importé ; à clarifier ou archiver. |
| 8 | Prix `uint256` sans unité ni décimale | Faible | À documenter (DT entiers). |

---

## 8. Ce qui ne doit pas être cassé

- Les 6 dashboards et la navigation existante (`HomeScreen`, `LoginPage`, `RegisterPage`, `SellerDashboard`, `FactoryDashboard`, `MechanicDashboard`).
- Les signatures des méthodes `BlockchainService` utilisées par l'UI.
- Les ABI embarquées dans les fichiers Dart (elles correspondent aux contrats déployés).
- Le mode « hors ligne » : l'app doit continuer à fonctionner si Ganache ou Hedera sont indisponibles.

**Conclusion de l'analyse :** l'ajout de Hedera doit être **purement additif**. On crée un backend séparé qui détient les secrets et parle à Hedera ; Flutter ne reçoit qu'un état et des identifiants publics. Aucune ligne de la logique de vente existante n'est modifiée à l'étape 2.
