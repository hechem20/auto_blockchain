"""Entraine un modele de score a partir du dataset CSV, sans dependance externe.

Modele : regression lineaire multi-variable sur variables standardisees.
Resolution des moindres carres via les equations normales (elimination de Gauss).

Sorties :
  - ai/vehicle_score_model.json   : metriques + coefficients (traçabilite)
  - lib/ai/vehicle_score_model.dart : modele Dart embarque dans l'application

Usage :
  python ai/generate_dataset.py
  python ai/train_vehicle_score.py
"""

from __future__ import annotations

import csv
import json
import math
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
DATASET_PATH = BASE_DIR / "vehicle_score_dataset.csv"
JSON_PATH = BASE_DIR / "vehicle_score_model.json"
DART_PATH = BASE_DIR.parent / "lib" / "ai" / "vehicle_score_model.dart"

FEATURES = ["age_years", "mileage_km", "repairs", "owners_minus_1", "accidents"]


def load_dataset() -> tuple[list[list[float]], list[float]]:
    xs: list[list[float]] = []
    ys: list[float] = []

    with DATASET_PATH.open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            xs.append(
                [
                    float(row["age_years"]),
                    float(row["mileage_km"]),
                    float(row["repairs"]),
                    float(row["owners"]) - 1.0,
                    float(row["accidents"]),
                ]
            )
            ys.append(float(row["score"]))

    if not xs:
        raise SystemExit("Dataset vide.")
    return xs, ys


def mean(values: list[float]) -> float:
    return sum(values) / len(values)


def std(values: list[float], avg: float) -> float:
    variance = sum((v - avg) ** 2 for v in values) / len(values)
    # Garde-fou : une colonne constante ne doit pas diviser par zero.
    return math.sqrt(variance) or 1.0


def solve_linear_system(matrix: list[list[float]], vector: list[float]) -> list[float]:
    """Resout A.x = b par elimination de Gauss avec pivot partiel."""
    size = len(vector)
    a = [row[:] + [vector[i]] for i, row in enumerate(matrix)]

    for col in range(size):
        pivot = max(range(col, size), key=lambda r: abs(a[r][col]))
        if abs(a[pivot][col]) < 1e-12:
            raise SystemExit("Matrice singuliere : verifiez le dataset.")
        a[col], a[pivot] = a[pivot], a[col]

        pivot_value = a[col][col]
        for j in range(col, size + 1):
            a[col][j] /= pivot_value

        for row in range(size):
            if row == col:
                continue
            factor = a[row][col]
            if factor == 0:
                continue
            for j in range(col, size + 1):
                a[row][j] -= factor * a[col][j]

    return [a[i][size] for i in range(size)]


def train() -> dict:
    xs, ys = load_dataset()
    count = len(xs)
    target_mean = mean(ys)

    means = [mean([row[i] for row in xs]) for i in range(len(FEATURES))]
    stds = [std([row[i] for row in xs], means[i]) for i in range(len(FEATURES))]

    # Standardisation puis centrage de la cible : l'intercept devient mean(y).
    zs = [[(row[i] - means[i]) / stds[i] for i in range(len(FEATURES))] for row in xs]
    centered = [y - target_mean for y in ys]

    gram = [[sum(z[i] * z[j] for z in zs) for j in range(len(FEATURES))] for i in range(len(FEATURES))]
    rhs = [sum(z[i] * c for z, c in zip(zs, centered)) for i in range(len(FEATURES))]
    coefficients = solve_linear_system(gram, rhs)

    predictions = [
        target_mean + sum(c * z for c, z in zip(coefficients, row)) for row in zs
    ]

    residuals = [pred - actual for pred, actual in zip(predictions, ys)]
    mae = sum(abs(r) for r in residuals) / count
    rmse = math.sqrt(sum(r * r for r in residuals) / count)
    ss_res = sum(r * r for r in residuals)
    ss_tot = sum((y - target_mean) ** 2 for y in ys)
    r2 = 1.0 - ss_res / ss_tot if ss_tot else 1.0

    return {
        "model": "linear_regression_standardized",
        "version": "1.0.0",
        "trainedAt": "2026-12-02",
        "dataset": {
            "file": "vehicle_score_dataset.csv",
            "rows": count,
        },
        "features": FEATURES,
        "metrics": {
            "r2": round(r2, 6),
            "mae": round(mae, 6),
            "rmse": round(rmse, 6),
        },
        "intercept": round(target_mean, 10),
        "means": [round(v, 10) for v in means],
        "stds": [round(v, 10) for v in stds],
        "coefficients": [round(v, 10) for v in coefficients],
        "scoreRange": {
            "min": min(ys),
            "max": max(ys),
            "mean": round(target_mean, 4),
        },
    }


def dart_double(value: float) -> str:
    return f"{value:.10f}"


def write_dart(model: dict) -> None:
    coefficients = ", ".join(dart_double(v) for v in model["coefficients"])
    means = ", ".join(dart_double(v) for v in model["means"])
    stds = ", ".join(dart_double(v) for v in model["stds"])
    metrics = model["metrics"]

    content = f"""// GENERATED FILE - do not edit manually.
// Source : ai/train_vehicle_score.py
// Dataset : ai/vehicle_score_dataset.csv ({model['dataset']['rows']} lignes)
//
// Modele : regression lineaire standardisee.
// Metriques : R2 = {metrics['r2']}, MAE = {metrics['mae']}, RMSE = {metrics['rmse']}

/// Modele IA qui estime la condition d'un vehicule sur 100.
class VehicleScoreModel {{
  VehicleScoreModel._();

  static const String name = '{model['model']}';
  static const String version = '{model['version']}';
  static const int datasetSize = {model['dataset']['rows']};

  static const double r2 = {dart_double(metrics['r2'])};
  static const double mae = {dart_double(metrics['mae'])};
  static const double rmse = {dart_double(metrics['rmse'])};

  static const List<String> featureNames = <String>[
    'age_years',
    'mileage_km',
    'repairs',
    'owners_minus_1',
    'accidents',
  ];

  // Ordre : age, kilometrage, reparations, (proprietaires - 1), accidents.
  static const List<double> _means = <double>[{means}];
  static const List<double> _stds = <double>[{stds}];
  static const List<double> _coefficients = <double>[{coefficients}];
  static const double _intercept = {dart_double(model['intercept'])};

  /// Score estime (0-100) a partir de l'annee et de l'historique du vehicule.
  static double predict({{
    required int year,
    required int mileage,
    required int repairs,
    required int owners,
    int accidents = 0,
    int? currentYear,
  }}) {{
    final int referenceYear = currentYear ?? DateTime.now().year;
    final double age = (referenceYear - year).clamp(0, 60).toDouble();

    final List<double> raw = <double>[
      age,
      mileage.toDouble(),
      repairs.toDouble(),
      (owners - 1).clamp(0, 20).toDouble(),
      accidents.toDouble(),
    ];

    double score = _intercept;
    for (var i = 0; i < raw.length; i++) {{
      final double standardized = (raw[i] - _means[i]) / _stds[i];
      score += _coefficients[i] * standardized;
    }}

    return score.clamp(0.0, 100.0);
  }}
}}
"""
    DART_PATH.parent.mkdir(parents=True, exist_ok=True)
    DART_PATH.write_text(content, encoding="utf-8")


def main() -> None:
    model = train()
    JSON_PATH.write_text(json.dumps(model, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    write_dart(model)

    print(f"Modele entraine sur {model['dataset']['rows']} lignes")
    print(f"R2   = {model['metrics']['r2']}")
    print(f"MAE  = {model['metrics']['mae']} points")
    print(f"RMSE = {model['metrics']['rmse']} points")
    print(f"Coefficients (standardises) : {model['coefficients']}")
    print(f"Ecrit : {JSON_PATH}")
    print(f"Ecrit : {DART_PATH}")


if __name__ == "__main__":
    main()
