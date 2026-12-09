import 'package:flutter_test/flutter_test.dart';

import 'package:acceuille/ai/vehicle_score_model.dart';

void main() {
  group('VehicleScoreModel', () {
    test('metriques du modele acceptables', () {
      expect(VehicleScoreModel.datasetSize, greaterThanOrEqualTo(100));
      expect(VehicleScoreModel.r2, greaterThan(0.9));
      expect(VehicleScoreModel.mae, lessThan(5));
    });

    test('score toujours borne entre 0 et 100', () {
      final scores = <double>[
        VehicleScoreModel.predict(year: 2026, mileage: 0, repairs: 0, owners: 1),
        VehicleScoreModel.predict(year: 2020, mileage: 120000, repairs: 2, owners: 2),
        VehicleScoreModel.predict(year: 2006, mileage: 320000, repairs: 10, owners: 5, accidents: 3),
      ];
      for (final score in scores) {
        expect(score, inInclusiveRange(0, 100));
      }
    });

    test('vehicule recent et peu kilometre mieux note', () {
      final recent = VehicleScoreModel.predict(
        year: 2024,
        mileage: 30000,
        repairs: 0,
        owners: 1,
      );
      final old = VehicleScoreModel.predict(
        year: 2010,
        mileage: 220000,
        repairs: 4,
        owners: 3,
      );
      expect(recent, greaterThan(old));
    });

    test('plus de reparations et d accidents baisse le score', () {
      final clean = VehicleScoreModel.predict(
        year: 2018,
        mileage: 90000,
        repairs: 0,
        owners: 1,
      );
      final damaged = VehicleScoreModel.predict(
        year: 2018,
        mileage: 90000,
        repairs: 6,
        owners: 1,
        accidents: 2,
      );
      expect(clean, greaterThan(damaged));
    });
  });
}
