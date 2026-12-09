import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'dart:math';
import 'package:google_fonts/google_fonts.dart';

void main() {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: Colors.grey[50],
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.blue[900],
          elevation: 0,
          centerTitle: true,
          titleTextStyle: GoogleFonts.poppins(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        textTheme: GoogleFonts.poppinsTextTheme(),
        cardTheme: CardTheme(
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          shadowColor: Colors.black.withOpacity(0.08),
        ),
      ),
      home: AnalyticsScreen(),
    ),
  );
}

class CarBrands {
  static const List<String> list = [
    'Toyota', 'Hyundai', 'Kia', 'Mercedes-Benz', 'BMW', 'Audi',
    'Volkswagen', 'Ford', 'Chevrolet', 'Nissan', 'Honda', 'Mazda',
    'Lexus', 'Range Rover', 'Jeep', 'GMC', 'Dodge',
    'Mitsubishi', 'Subaru', 'Suzuki', 'Porsche', 'Ferrari',
    'Lamborghini', 'Volvo', 'Land Rover', 'Peugeot', 'Renault',
    'Tesla', 'Genesis', 'MG', 'Changan', 'Geely'
  ];
}

class MonthlyStats {
  final int index;
  final String label;
  final double newCarSales;
  final double usedCarSales;

  MonthlyStats(this.index, this.label, this.newCarSales, this.usedCarSales);
}

class AnalyticsScreen extends StatefulWidget {
  @override
  _AnalyticsScreenState createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  String? _selectedBrand;
  String? _selectedModel;
  int _selectedDurationMonths = 6;

  List<String> _availableModels = [];
  bool _isLoadingModels = false;
  List<MonthlyStats> _currentData = [];

  // Map pour les icônes des marques
  final Map<String, IconData> brandIcons = {
    'Toyota': Icons.directions_car,
    'BMW': Icons.directions_car,
    'Mercedes-Benz': Icons.directions_car,
    'Hyundai': Icons.directions_car,
  };

  // Couleurs pour les graphiques
  final Color _newCarColor = Colors.blue[700]!;
  final Color _usedCarColor = Colors.orange[600]!;

  @override
  void initState() {
    super.initState();
    _selectedBrand = CarBrands.list.first;
    _fetchModelsForBrand(_selectedBrand!);
  }

  Future<void> _fetchModelsForBrand(String brand) async {
    setState(() {
      _isLoadingModels = true;
      _selectedModel = null;
      _availableModels = [];
    });

    await Future.delayed(Duration(milliseconds: 500));

    List<String> mockModels = [];
    if (brand == 'Toyota') mockModels = ['Corolla', 'Camry', 'Yaris', 'Hilux', 'Land Cruiser'];
    else if (brand == 'BMW') mockModels = ['Series 3', 'Series 5', 'Series 7', 'X5', 'X6'];
    else if (brand == 'Mercedes-Benz') mockModels = ['C-Class', 'E-Class', 'S-Class', 'G-Class'];
    else if (brand == 'Hyundai') mockModels = ['Accent', 'Elantra', 'Sonata', 'Tucson'];
    else mockModels = ['Model Standard', 'Model Sport', 'Model Luxury'];

    setState(() {
      _availableModels = mockModels;
      _selectedModel = mockModels.first;
      _isLoadingModels = false;
      _generateChartData();
    });
  }

  void _generateChartData() {
    _currentData = [];
    Random random = Random();
    DateTime now = DateTime.now();

    for (int i = 0; i < _selectedDurationMonths; i++) {
      DateTime pastDate = DateTime(now.year, now.month - (_selectedDurationMonths - i - 1));
      
      String label;
      if (_selectedDurationMonths > 24) {
        label = (pastDate.month == 1) ? "${pastDate.year}" : "";
      } else {
        label = "${pastDate.month}/${pastDate.year.toString().substring(2)}";
      }

      _currentData.add(MonthlyStats(
        i,
        label,
        random.nextDouble() * 50 + 20,
        random.nextDouble() * 40 + 10,
      ));
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.analytics, color: Colors.white, size: 24),
            SizedBox(width: 10),
            Text("Analyse du marché automobile"),
          ],
        ),
        backgroundColor: Colors.blue[900],
        foregroundColor: Colors.white,
      ),
      backgroundColor: Colors.grey[50],
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            _buildFilterCard(),
            
            SizedBox(height: 20),

            // Indicateurs de performance
            if (_currentData.isNotEmpty) ...[
              _buildStatsCards(),
              SizedBox(height: 20),
            ],

            if (_currentData.isNotEmpty) ...[
              _buildChartContainer(
                "Ventes de voitures neuves",
                _newCarColor,
                (s) => s.newCarSales,
                Icons.car_rental,
              ),
              SizedBox(height: 20),
              _buildChartContainer(
                "Ventes de voitures d'occasion",
                _usedCarColor,
                (s) => s.usedCarSales,
                Icons.car_repair,
              ),
            ] else ...[
              Container(
                padding: EdgeInsets.all(40),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Icon(Icons.data_usage, size: 60, color: Colors.grey[300]),
                    SizedBox(height: 16),
                    Text(
                      "Aucune donnée disponible",
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
            ]
          ],
        ),
      ),
    );
  }

  Widget _buildStatsCards() {
    double totalNew = _currentData.fold(0, (sum, item) => sum + item.newCarSales);
    double totalUsed = _currentData.fold(0, (sum, item) => sum + item.usedCarSales);
    double averageNew = totalNew / _currentData.length;
    double averageUsed = totalUsed / _currentData.length;

    return Row(
      children: [
        Expanded(
          child: _statCard(
            "Ventes neuves",
            "${totalNew.toStringAsFixed(0)}",
            "Moy. ${averageNew.toStringAsFixed(0)}/mois",
            _newCarColor,
            Icons.trending_up,
          ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: _statCard(
            "Ventes occasion",
            "${totalUsed.toStringAsFixed(0)}",
            "Moy. ${averageUsed.toStringAsFixed(0)}/mois",
            _usedCarColor,
            Icons.trending_down,
          ),
        ),
      ],
    );
  }

  Widget _statCard(String title, String value, String subtitle, Color color, IconData icon) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              SizedBox(width: 8),
              Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          Text(
            subtitle,
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: Colors.grey[400],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterCard() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.blue[700]!, Colors.blue[900]!],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.filter_list, color: Colors.white),
                ),
                SizedBox(width: 12),
                Text(
                  "Filtres d'analyse",
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
            SizedBox(height: 20),

            // Marque
            Container(
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
              ),
              child: DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: "Marque",
                  labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  prefixIcon: Icon(Icons.car_rental, color: Colors.blue[700]),
                  contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                value: _selectedBrand,
                items: CarBrands.list.map((brand) => DropdownMenuItem(
                  value: brand,
                  child: Row(
                    children: [
                      Icon(
                        brandIcons.containsKey(brand) ? brandIcons[brand] : Icons.directions_car,
                        color: Colors.blue[700],
                        size: 18,
                      ),
                      SizedBox(width: 10),
                      Text(brand),
                    ],
                  ),
                )).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedBrand = val);
                    _fetchModelsForBrand(val);
                  }
                },
              ),
            ),
            SizedBox(height: 16),

            // Modèle
            _isLoadingModels 
              ? Container(
                  padding: EdgeInsets.all(12),
                  child: Row(
                    children: [
                      SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.blue[700],
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        "Chargement des modèles...",
                        style: GoogleFonts.poppins(color: Colors.grey[600]),
                      ),
                    ],
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DropdownButtonFormField<String>(
                    decoration: InputDecoration(
                      labelText: "Modèle",
                      labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(Icons.directions_car, color: Colors.blue[700]),
                      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    value: _selectedModel,
                    items: _availableModels.map((model) => DropdownMenuItem(
                      value: model,
                      child: Text(model),
                    )).toList(),
                    onChanged: (val) {
                      setState(() {
                        _selectedModel = val;
                        _generateChartData();
                      });
                    },
                  ),
                ),
            
            SizedBox(height: 24),
            Divider(thickness: 1, color: Colors.grey[200]),
            SizedBox(height: 16),

            Text(
              "Période",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.grey[800],
                fontSize: 14,
              ),
            ),
            SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _durationChip(1, "1 mois"),
                  _durationChip(6, "6 mois"),
                  _durationChip(12, "1 an"),
                  _durationChip(60, "5 ans"),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _durationChip(int months, String label) {
    bool isSelected = _selectedDurationMonths == months;
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: ChoiceChip(
        label: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        selected: isSelected,
        selectedColor: Colors.blue[700],
        backgroundColor: Colors.grey[100],
        labelStyle: GoogleFonts.poppins(
          color: isSelected ? Colors.white : Colors.grey[700],
        ),
        onSelected: (bool selected) {
          if (selected) {
            setState(() {
              _selectedDurationMonths = months;
              _generateChartData();
            });
          }
        },
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isSelected ? Colors.blue[700]! : Colors.grey[300]!,
          ),
        ),
      ),
    );
  }

  Widget _buildChartContainer(
    String title,
    Color color,
    double Function(MonthlyStats) getValue,
    IconData icon,
  ) {
    double maxY = _currentData.map(getValue).reduce(max) + 10;
    double totalValue = _currentData.fold(0, (sum, item) => sum + getValue(item));
    double averageValue = totalValue / _currentData.length;

    return Container(
      height: 340,
      padding: EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  SizedBox(width: 10),
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  "Total: ${totalValue.toStringAsFixed(0)}",
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Expanded(
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  horizontalInterval: 20,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) {
                    return FlLine(
                      color: Colors.grey[200]!,
                      strokeWidth: 1,
                      dashArray: [5, 5],
                    );
                  },
                ),
                titlesData: FlTitlesData(
                  topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 40,
                      interval: 20,
                      getTitlesWidget: (value, meta) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6.0),
                          child: Text(
                            value.toInt().toString(),
                            style: GoogleFonts.poppins(
                              fontSize: 10,
                              color: Colors.grey[500],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 35,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        int index = value.toInt();
                        if (index >= 0 && index < _currentData.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Text(
                              _currentData[index].label,
                              style: GoogleFonts.poppins(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: Colors.grey[600],
                              ),
                            ),
                          );
                        }
                        return Text("");
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(
                  show: true,
                  border: Border(
                    bottom: BorderSide(color: Colors.grey[300]!, width: 1),
                    left: BorderSide(color: Colors.grey[300]!, width: 1),
                  ),
                ),
                minX: 0,
                maxX: (_currentData.length - 1).toDouble(),
                minY: 0,
                maxY: maxY + (maxY * 0.1),
                lineBarsData: [
                  LineChartBarData(
                    spots: _currentData.map((e) => FlSpot(e.index.toDouble(), getValue(e))).toList(),
                    isCurved: true,
                    color: color,
                    barWidth: _selectedDurationMonths > 24 ? 2 : 3,
                    isStrokeCapRound: true,
                    dotData: FlDotData(
                      show: _selectedDurationMonths < 12,
                      getDotPainter: (spot, percent, barData, index) {
                        return FlDotCirclePainter(
                          radius: 4,
                          color: Colors.white,
                          strokeWidth: 2,
                          strokeColor: color,
                        );
                      },
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      color: color.withOpacity(0.12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                "Moyenne: ${averageValue.toStringAsFixed(0)} unités/mois",
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: Colors.grey[500],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}