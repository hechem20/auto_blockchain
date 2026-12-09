"""Genere le dataset d'entrainement du score de condition d'un vehicule.

Chaque ligne represente un vehicule :
  age_years, mileage_km, repairs, owners, accidents, score

Le score cible suit une logique metier (penalites age / km / reparations /
proprietaires / accidents) avec un bruit gaussien pour rendre l'apprentissage
non trivial. Le generateur est deterministe (seed fixe) : le dataset peut etre
regenere a l'identique.
"""

from __future__ import annotations

import csv
import random
from pathlib import Path

SEED = 42
ROWS = 500
OUT_PATH = Path(__file__).resolve().parent / "vehicle_score_dataset.csv"


def clamp(value: float, low: float, high: float) -> float:
    return max(low, min(high, value))


def generate_rows(rows: int = ROWS, seed: int = SEED) -> list[dict]:
    rng = random.Random(seed)
    data: list[dict] = []

    for _ in range(rows):
        age = rng.randint(0, 20)
        # Le kilometrage depend de l'age, avec une forte variabilite.
        mileage = int(clamp(age * rng.uniform(8000, 18000) + rng.uniform(0, 40000), 0, 320000))

        repairs = min(10, int(rng.expovariate(1 / 2.6)))
        owners = 1 + min(4, int(rng.expovariate(1 / 1.4)))
        accidents = min(3, int(rng.expovariate(1 / 0.45)))

        score = (
            100.0
            - 2.6 * age
            - 0.00006 * mileage
            - 3.0 * repairs
            - 2.0 * (owners - 1)
            - 6.0 * accidents
            + rng.gauss(0.0, 2.5)
        )
        score = round(clamp(score, 3.0, 100.0), 2)

        year = 2026 - age
        data.append(
            {
                "year": year,
                "age_years": age,
                "mileage_km": mileage,
                "repairs": repairs,
                "owners": owners,
                "accidents": accidents,
                "score": score,
            }
        )

    return data


def main() -> None:
    rows = generate_rows()
    with OUT_PATH.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)

    print(f"Dataset ecrit : {OUT_PATH}")
    print(f"Lignes        : {len(rows)}")
    scores = [r["score"] for r in rows]
    print(f"Score min/moy/max : {min(scores):.2f} / {sum(scores) / len(scores):.2f} / {max(scores):.2f}")


if __name__ == "__main__":
    main()
