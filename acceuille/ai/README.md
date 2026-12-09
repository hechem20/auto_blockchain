# IA — Score de condition véhicule

Pipeline minimale et **reproductible** (aucune dépendance Python externe) qui
entraîne le modèle utilisé par l’écran *Vehicle Report* (`_analyzeWithAI` dans
`lib/main.dart`).

## Fichiers

| Fichier | Rôle |
|---|---|
| `vehicle_score_dataset.csv` | Dataset d’entraînement : 500 véhicules |
| `generate_dataset.py` | Régénère le dataset (seed fixe `42`) |
| `train_vehicle_score.py` | Entraîne le modèle, calcule R²/MAE/RMSE |
| `vehicle_score_model.json` | Coefficients + métriques (traçabilité) |
| `../lib/ai/vehicle_score_model.dart` | Modèle Dart généré et embarqué dans l’app |

## Dataset

Colonnes :

| Colonne | Description |
|---|---|
| `year` | Année du véhicule |
| `age_years` | Âge (années) |
| `mileage_km` | Kilométrage |
| `repairs` | Nombre de réparations enregistrées |
| `owners` | Nombre de propriétaires |
| `accidents` | Nombre d’accidents déclarés |
| `score` | Score cible 0–100 |

Génération déterministe :

```bash
python ai/generate_dataset.py
```

## Modèle

- Type : **régression linéaire multivariable** sur variables standardisées
- Variables : `age_years`, `mileage_km`, `repairs`, `owners - 1`, `accidents`
- Résolution : équations normales + élimination de Gauss (Python pur)

Métriques obtenues sur les 500 lignes :

- **R² = 0,9868**
- **MAE ≈ 1,96 point**
- **RMSE ≈ 2,47 points**

Réentraînement :

```bash
python ai/train_vehicle_score.py
```

La commande réécrit `vehicle_score_model.json` **et** `lib/ai/vehicle_score_model.dart`.

## Intégration Flutter

```dart
final score = VehicleScoreModel.predict(
  year: year,
  mileage: mileage,
  repairs: repairs,
  owners: owners,
  accidents: 0, // non exposé par le backend pour l’instant
);
```

Le rapport affiche le score du modèle, son nom, la taille du dataset et ses
métriques. Les anciens sous-scores (km, âge, réparations, propriétaires) sont
conservés à titre **indicatif**, mais ne composent plus le score final.
