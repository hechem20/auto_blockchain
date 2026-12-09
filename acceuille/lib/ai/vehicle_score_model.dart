// GENERATED FILE - do not edit manually.
// Source : ai/train_vehicle_score.py
// Dataset : ai/vehicle_score_dataset.csv (500 lignes)
//
// Modele : regression lineaire standardisee.
// Metriques : R2 = 0.986762, MAE = 1.956305, RMSE = 2.46936

/// Modele IA qui estime la condition d'un vehicule sur 100.
class VehicleScoreModel {
  VehicleScoreModel._();

  static const String name = 'linear_regression_standardized';
  static const String version = '1.0.0';
  static const int datasetSize = 500;

  static const double r2 = 0.9867620000;
  static const double mae = 1.9563050000;
  static const double rmse = 2.4693600000;

  static const List<String> featureNames = <String>[
    'age_years',
    'mileage_km',
    'repairs',
    'owners_minus_1',
    'accidents',
  ];

  // Ordre : age, kilometrage, reparations, (proprietaires - 1), accidents.
  static const List<double> _means = <double>[10.2380000000, 150419.5740000000, 2.1700000000, 0.8920000000, 0.1100000000];
  static const List<double> _stds = <double>[5.9330730655, 80631.4817114539, 2.4341528300, 1.1611787115, 0.3819685851];
  static const List<double> _coefficients = <double>[-14.9956819447, -5.1708770594, -7.0398434119, -2.2363875153, -2.3343044705];
  static const double _intercept = 55.4653200000;

  /// Score estime (0-100) a partir de l'annee et de l'historique du vehicule.
  static double predict({
    required int year,
    required int mileage,
    required int repairs,
    required int owners,
    int accidents = 0,
    int? currentYear,
  }) {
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
    for (var i = 0; i < raw.length; i++) {
      final double standardized = (raw[i] - _means[i]) / _stds[i];
      score += _coefficients[i] * standardized;
    }

    return score.clamp(0.0, 100.0);
  }
}
