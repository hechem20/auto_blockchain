import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:http/http.dart' as http;
import 'package:dio/dio.dart';
import 'hedera_service.dart';
import 'package:intl/intl.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:convert';
import 'dart:async';
import 'package:acceuille/conn.dart';
import 'package:acceuille/hedera_transactions_screen.dart';
import 'package:acceuille/wallet_screen.dart';
import 'package:acceuille/ai/vehicle_score_model.dart';
import 'dart:math' as math;

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: Colors.grey[50],
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
        textTheme: GoogleFonts.poppinsTextTheme(),
        cardTheme: CardThemeData(
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          shadowColor: Colors.black.withOpacity(0.08),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey[200]!),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.blue[700]!, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          labelStyle: TextStyle(color: Colors.grey[600]),
        ),
      ),
      home: HomeScreen(),
    ),
  );
}

class CarAd {
  final String id;
  final String make;
  final String model;
  final int year;
  final double price;
  final int horsePower;
  final String fuelType;
  final String transmission;
  final String bodyType;
  final int mileage;
  final String imageUrl;
  final String sellerAddress;
  final String sellerPhone;
  final String description;
  final String sellerName;

  CarAd({
    required this.id,
    required this.make,
    required this.model,
    required this.year,
    required this.price,
    required this.horsePower,
    required this.fuelType,
    required this.transmission,
    required this.bodyType,
    required this.mileage,
    required this.imageUrl,
    required this.sellerAddress,
    required this.sellerPhone,
    required this.description,
    this.sellerName = 'Certified Seller',
  });
}

class BlockchainService {
  final HederaService _api = HederaService();

  Future<List<CarAd>> getAllCarsForSale() async {
    List<CarAd> cars = [];
    try {
      final ads = await _api.fetchAds(activeOnly: true);
      for (final ad in ads) {
        final vin = (ad['vin'] ?? '').toString();
        final car = await _api.fetchCar(vin) ?? <String, dynamic>{};
        cars.add(CarAd(
          id: vin,
          make: (car['brand'] ?? '').toString(),
          model: (car['model'] ?? '').toString(),
          year: int.tryParse((car['year'] ?? '0').toString()) ?? 0,
          price: double.tryParse((ad['price'] ?? '0').toString()) ?? 0,
          horsePower: int.tryParse((car['hp'] ?? car['horsePower'] ?? '0').toString()) ?? 0,
          fuelType: (car['fuel'] ?? car['fuelType'] ?? '').toString(),
          transmission: (car['transmission'] ?? '').toString(),
          bodyType: (car['bodyType'] ?? '').toString(),
          mileage: int.tryParse((ad['mileage'] ?? '0').toString()) ?? 0,
          imageUrl: (ad['image'] ?? '').toString(),
          sellerAddress: (ad['sellerEmail'] ?? ad['seller'] ?? '').toString(),
          sellerPhone: (ad['phone'] ?? '').toString(),
          description: (ad['description'] ?? ad['desc'] ?? '').toString(),
          sellerName: (ad['sellerEmail'] ?? 'Seller').toString(),
        ));
      }
    } catch (e) {
      print("Market Error: $e");
    }
    return cars;
  }

  Future<String> buyCar(String vin, int price) async {
    final data = await _api.buyAd(vin, price: price);

    // Paiement HBAR best-effort : sans effet si ENABLE_TRANSFER_API=false
    // ou si aucun compte vendeur n'est configure (HEDERA_PAYOUT_ACCOUNTS).
    try {
      final payment = await _api.payCar(
        vin: vin,
        amountHbar: price * 0.0001,
        seller: (data['ad']?['sellerEmail'] ?? '').toString(),
        memo: 'purchase:$vin',
      );
      final paymentInfo = payment['payment'];
      if (paymentInfo is Map && paymentInfo['transactionId'] != null) {
        return paymentInfo['transactionId'].toString();
      }
    } catch (e) {
      // Paiement indisponible : l'achat reste enregistre cote backend.
      print('Paiement HBAR ignore: $e');
    }

    return (data['txHash'] ?? data['ad']?['txHash'] ?? 'ok').toString();
  }

  Future<List<dynamic>> getCarDetails(String vin) async {
    final car = await _api.fetchCar(vin);
    if (car == null) return [];

    // Le backend ne stocke pas toujours le kilométrage sur la fiche voiture :
    // on retombe alors sur le dernier kilométrage enregistré en entretien.
    dynamic mileage = car['mileage'] ?? car['km'] ?? 0;
    if ((int.tryParse(mileage.toString()) ?? 0) == 0) {
      try {
        final services = await _api.fetchServices(vin);
        if (services.isNotEmpty) {
          mileage = services.last['mileage'] ?? services.last['km'] ?? 0;
        }
      } catch (_) {}
    }

    return [
      car['brand'] ?? '', car['model'] ?? '', car['color'] ?? '', car['fuelType'] ?? car['fuel'] ?? '', car['transmission'] ?? '', car['owner'] ?? '', car['horsePower'] ?? car['hp'] ?? 0, car['year'] ?? 0,
      car['manufDate'] ?? car['manufactureDate'] ?? 0,
      mileage,
      mileage,
    ];
  }

  Future<List<dynamic>> getHistory(String vin) async {
    try {
      final services = await _api.fetchServices(vin);
      return services
          .map((s) => <dynamic>[
                s['timestamp'] ?? s['date'] ?? s['createdAt'] ?? 0,
                s['mileage'] ?? s['km'] ?? 0,
                (s['serviceType'] ?? s['type'] ?? 'Service').toString(),
                (s['notes'] ?? s['description'] ?? '').toString(),
                (s['mechanic'] ?? s['mechanicEmail'] ?? '').toString(),
              ])
          .toList();
    } catch (e) {
      print('Error getHistory: $e');
      return [];
    }
  }
  Future<List<Map<String, dynamic>>> getOwnershipHistory(String vin) async => [];
  Future<bool> isCarSold(String vin) async {
    final ad = await _api.fetchAd(vin);
    return ad != null && ad['active'] == false;
  }
  Future<Map<String, dynamic>?> getSaleInfo(String vin) async {
    final ad = await _api.fetchAd(vin);
    if (ad == null) return null;
    return {'price': ad['soldPrice'] ?? ad['price'], 'buyer': ad['buyerEmail'] ?? '', 'soldAt': ad['soldAt']};
  }
  Future<int> getPurchaseCount(String address) async => 0;
  Future<int> getOwnerCount(String vin) async => 0;
  Future<String?> getCurrentOwner(String vin) async => null;

  void dispose() { _api.dispose(); }
}

class HomeScreen extends StatefulWidget {
  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final BlockchainService _blockchainService = BlockchainService();
  
  List<CarAd> _allCars = [];
  List<CarAd> _displayedCars = [];
  bool _isLoading = true;

  String _searchText = "";
  String? _filterBrand;
  String? _filterModel;
  
  final _minPriceCtrl = TextEditingController();
  final _maxPriceCtrl = TextEditingController();
  final _minYearCtrl = TextEditingController();
  final _maxYearCtrl = TextEditingController();
  final _minKmCtrl = TextEditingController();
  final _maxKmCtrl = TextEditingController();

  final Map<String, List<String>> _brandModels = {
    'Toyota': ['Corolla', 'Camry', 'Hilux', 'Yaris', 'Land Cruiser'],
    'BMW': ['X5', 'X3', 'Series 3', 'Series 5'],
    'Hyundai': ['Accent', 'Elantra', 'Tucson', 'Santa Fe', 'i10'],
    'Kia': ['sportage', 'Rio', 'Sorento', 'Picanto', 'Cerato'],
    'Mercedes-Benz': ['C-Class', 'E-Class', 'S-Class', 'G-Class'],
    'Peugeot': ['208', '308', '3008', 'Partner'],
    'Renault': ['Clio', 'Megane', 'Symbol'],
    'Volkswagen': ['Golf', 'Polo', 'Passat', 'Tiguan'],
  };

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  void _loadData() async {
    setState(() => _isLoading = true);
    List<CarAd> cars = await _blockchainService.getAllCarsForSale();
    setState(() {
      _allCars = cars;
      _displayedCars = cars;
      _isLoading = false;
    });
  }

  void _runFilter() {
    setState(() {
      double minPrice = double.tryParse(_minPriceCtrl.text) ?? 0;
      double maxPrice = double.tryParse(_maxPriceCtrl.text) ?? 999999999;
      int minYear = int.tryParse(_minYearCtrl.text) ?? 1900;
      int maxYear = int.tryParse(_maxYearCtrl.text) ?? 2100;
      int minKm = int.tryParse(_minKmCtrl.text) ?? 0;
      int maxKm = int.tryParse(_maxKmCtrl.text) ?? 999999999;

      _displayedCars = _allCars.where((car) {
        bool matchText = car.make.toLowerCase().contains(_searchText.toLowerCase()) || 
                          car.model.toLowerCase().contains(_searchText.toLowerCase());
        
        bool matchBrand = _filterBrand == null || car.make == _filterBrand;
        bool matchModel = _filterModel == null || car.model == _filterModel;
        
        bool matchPrice = car.price >= minPrice && car.price <= maxPrice;
        bool matchYear = car.year >= minYear && car.year <= maxYear;
        bool matchKm = car.mileage >= minKm && car.mileage <= maxKm;

        return matchText && matchBrand && matchModel && matchPrice && matchYear && matchKm;
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      drawer: _buildDrawer(),
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            icon: Icon(Icons.menu, color: Colors.black87),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue[700]!, Colors.blue[900]!],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.directions_car, color: Colors.white, size: 20),
            ),
            SizedBox(width: 10),
            Text(
              "AutoMarket",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
                fontSize: 20,
                color: Colors.black87,
              ),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: Colors.blue[700]),
            onPressed: _loadData,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          Expanded(
            child: _isLoading 
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: Colors.blue[700]),
                      SizedBox(height: 16),
                      Text(
                        "Loading vehicles...",
                        style: GoogleFonts.poppins(color: Colors.grey[600]),
                      ),
                    ],
                  ),
                )
              : _displayedCars.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.search_off, size: 80, color: Colors.grey[400]),
                        SizedBox(height: 16),
                        Text(
                          "No results found",
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey[600],
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          "Try adjusting your filters",
                          style: GoogleFonts.poppins(
                            color: Colors.grey[400],
                          ),
                        ),
                      ],
                    ),
                  )
                : GridView.builder(
                    padding: EdgeInsets.all(16),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 0.72,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemCount: _displayedCars.length,
                    itemBuilder: (context, index) => _buildCarCard(_displayedCars[index]),
                  ),
          ),
        ],
      ),
      floatingActionButton: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.blue[600]!, Colors.blue[800]!],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.blue.withOpacity(0.3),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          onPressed: _openScanner,
          label: Text(
            "Scan VIN",
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          icon: Icon(Icons.qr_code_scanner),
          backgroundColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
      color: Colors.white,
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                onChanged: (val) { _searchText = val; _runFilter(); },
                decoration: InputDecoration(
                  hintText: "Search cars...",
                  hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                  prefixIcon: Icon(Icons.search, color: Colors.grey[500]),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          SizedBox(width: 10),
          InkWell(
            onTap: () => _showDetailedFilterSheet(),
            child: Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue[600]!, Colors.blue[800]!],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.tune, color: Colors.white, size: 24),
            ),
          )
        ],
      ),
    );
  }

  Widget _buildCarCard(CarAd car) {
    String imgUrl = car.imageUrl.trim();
    bool hasUrl = imgUrl.isNotEmpty && (imgUrl.startsWith('http') || imgUrl.startsWith('https'));

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => AdDetailsScreen(car: car))
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  child: hasUrl
                      ? Image.network(
                          imgUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return Center(
                              child: Icon(Icons.broken_image, size: 40, color: Colors.grey[400]),
                            );
                          },
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.blue[700],
                              ),
                            );
                          },
                        )
                      : Center(
                          child: Icon(Icons.directions_car, size: 50, color: Colors.grey[400]),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          "${car.make} ${car.model}",
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.blue[50],
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          "${car.year}",
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            color: Colors.blue[700],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  Text(
                    "${NumberFormat('#,##0', 'fr_FR').format(car.price)} DT",
                    style: GoogleFonts.poppins(
                      color: Colors.blue[700],
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  SizedBox(height: 6),
                  Row(
                    children: [
                      _miniSpec(Icons.speed, "${NumberFormat('#,##0', 'fr_FR').format(car.mileage)} km"),
                      SizedBox(width: 8),
                      _miniSpec(Icons.local_gas_station, car.fuelType),
                    ],
                  ),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
  
  Widget _miniSpec(IconData icon, String txt) {
    return Row(
      children: [
        Icon(icon, size: 12, color: Colors.grey[500]),
        SizedBox(width: 3),
        Text(
          txt,
          style: GoogleFonts.poppins(
            fontSize: 10,
            color: Colors.grey[500],
          ),
        ),
      ],
    );
  }

  void _showDetailedFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) {
        return StatefulBuilder(builder: (context, setModalState) {
          return Container(
            height: MediaQuery.of(context).size.height * 0.85,
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "Advanced Filters",
                      style: GoogleFonts.poppins(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Colors.black87,
                      ),
                    ),
                    CircleAvatar(
                      backgroundColor: Colors.grey[100],
                      child: IconButton(
                        icon: Icon(Icons.close, color: Colors.grey[600]),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                  ],
                ),
                Divider(height: 24),
                Expanded(
                  child: ListView(
                    children: [
                      _sectionTitle("Make"),
                      DropdownButtonFormField<String>(
                        value: _filterBrand,
                        decoration: _inputDecoration("Select Make"),
                        items: _brandModels.keys.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                        onChanged: (v) => setModalState(() { _filterBrand = v; _filterModel = null; }),
                      ),
                      SizedBox(height: 16),
                      _sectionTitle("Model"),
                      DropdownButtonFormField<String>(
                        value: _filterModel,
                        decoration: _inputDecoration("Select Model"),
                        items: (_filterBrand != null && _brandModels.containsKey(_filterBrand))
                            ? _brandModels[_filterBrand]!.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList()
                            : [],
                        onChanged: (v) => setModalState(() => _filterModel = v),
                        hint: Text(
                          "Select make first",
                          style: GoogleFonts.poppins(color: Colors.grey[400]),
                        ),
                      ),
                      SizedBox(height: 20),
                      _sectionTitle("Price (TND)"),
                      Row(
                        children: [
                          Expanded(child: _numberField(_minPriceCtrl, "Min")),
                          SizedBox(width: 12),
                          Expanded(child: _numberField(_maxPriceCtrl, "Max")),
                        ],
                      ),
                      SizedBox(height: 20),
                      _sectionTitle("Year"),
                      Row(
                        children: [
                          Expanded(child: _numberField(_minYearCtrl, "Min", isYear: true)),
                          SizedBox(width: 12),
                          Expanded(child: _numberField(_maxYearCtrl, "Max", isYear: true)),
                        ],
                      ),
                      SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                _minPriceCtrl.clear();
                                _maxPriceCtrl.clear();
                                _minYearCtrl.clear();
                                _maxYearCtrl.clear();
                                _minKmCtrl.clear();
                                _maxKmCtrl.clear();
                                setState(() {
                                  _filterBrand = null;
                                  _filterModel = null;
                                  _runFilter();
                                });
                                Navigator.pop(context);
                              },
                              child: Text(
                                "Reset All",
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                side: BorderSide(color: Colors.grey[300]!),
                              ),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                setState(() => _runFilter());
                                Navigator.pop(context);
                              },
                              child: Text(
                                "Apply",
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blue[700],
                                padding: EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    ],
                  ),
                )
              ],
            ),
          );
        });
      },
    );
  }

  void _openScanner() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(
            title: Text(
              "Scan VIN",
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
            ),
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            elevation: 0,
          ),
          body: MobileScanner(
            onDetect: (capture) {
              final List<Barcode> barcodes = capture.barcodes;
              if (barcodes.isNotEmpty) {
                String rawCode = barcodes.first.rawValue ?? "";
                String vin = "";
                if (rawCode.contains("VIN:")) {
                  vin = rawCode.split("VIN:")[1].split("|")[0];
                } else if (rawCode.contains("/")) {
                  vin = rawCode.split("/").last;
                } else {
                  vin = rawCode;
                }
                vin = vin.trim();
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (ctx) => CarFullReportScreen(vin: vin)
                  )
                );
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: GoogleFonts.poppins(
          fontWeight: FontWeight.w600,
          color: Colors.grey[800],
          fontSize: 14,
        ),
      ),
    );
  }
  
  Widget _numberField(TextEditingController ctrl, String hint, {bool isYear = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      maxLength: isYear ? 4 : 9,
      decoration: _inputDecoration(hint).copyWith(
        counterText: "",
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      filled: true,
      fillColor: Colors.grey[50],
    );
  }

  Widget _buildDrawer() {
    return Drawer(
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.blue[700]!, Colors.blue[900]!],
              ),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.white.withOpacity(0.2),
                  child: Icon(Icons.person, color: Colors.white, size: 40),
                ),
                SizedBox(height: 12),
                Text(
                  "User",
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  "user@email.com",
                  style: GoogleFonts.poppins(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _drawerItem(Icons.dashboard, "Dashboard", () {
                  Navigator.pop(context);
                }),
                _drawerItem(Icons.account_balance_wallet, "My Wallet", () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const WalletScreen()),
                  );
                }),
               
                _drawerItem(Icons.receipt_long, "Transactions Hedera", () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => HederaTransactionsScreen()),
                  );
                }),
                Divider(),
                _drawerItem(Icons.settings, "Settings", () {
                  Navigator.pop(context);
                }),
                _drawerItem(Icons.help, "Help", () {
                  Navigator.pop(context);
                }),
                _drawerItem(Icons.logout, "Logout", () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => LoginPage()),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _drawerItem(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: Colors.grey[700]),
      title: Text(
        title,
        style: GoogleFonts.poppins(
          color: Colors.grey[800],
          fontSize: 14,
        ),
      ),
      onTap: onTap,
    );
  }
}

class CarFullReportScreen extends StatefulWidget {
  final String vin;
  CarFullReportScreen({required this.vin});

  @override
  _CarFullReportScreenState createState() => _CarFullReportScreenState();
}

class _CarFullReportScreenState extends State<CarFullReportScreen> {
  final BlockchainService _service = BlockchainService();
  Map<String, dynamic>? _carSpecs;
  List<dynamic> _history = [];
  bool _isLoading = true;
  bool _exists = false;
    int _ownerCount = 0;
  List<Map<String, dynamic>> _ownershipHistory = [];
  bool _isCarSold = false;
  Map<String, dynamic>? _saleInfo;
  String? _aiAnalysisResult;
  bool _isAiLoading = false;

  @override
  void initState() {
    super.initState();
    _loadFullReport();
  }

    dynamic _specAt(List<dynamic> specs, int index, [dynamic fallback = '']) {
    if (index < 0 || index >= specs.length) return fallback;
    return specs[index] ?? fallback;
  }

    void _loadFullReport() async {
    try {
      List<dynamic> specsRaw = await _service.getCarDetails(widget.vin);
      List<dynamic> historyRaw = await _service.getHistory(widget.vin);

      if (specsRaw.isNotEmpty) {
        // ✅ NOUVEAU : charger les infos de propriété
        int ownerCount = await _service.getOwnerCount(widget.vin);
        List<Map<String, dynamic>> owners = 
            await _service.getOwnershipHistory(widget.vin);
        bool isSold = await _service.isCarSold(widget.vin);
        Map<String, dynamic>? sale = await _service.getSaleInfo(widget.vin);

        setState(() {
          _exists = true;
          _carSpecs = {
            'brand': _specAt(specsRaw, 0),
            'model': _specAt(specsRaw, 1),
            'color': _specAt(specsRaw, 2),
            'fuel': _specAt(specsRaw, 3),
            'hp': _specAt(specsRaw, 6).toString(),
            'year': _specAt(specsRaw, 7).toString(),
            'manufDate': _formatTimestamp(_specAt(specsRaw, 8, 0)),
            'mileage': _specAt(specsRaw, 10, _specAt(specsRaw, 9, 0)).toString(),
            'transmission': _specAt(specsRaw, 4),
            'seats': _specAt(specsRaw, 5),
          };
          _history = historyRaw.reversed.toList();
          
          // ✅ NOUVEAU
          _ownerCount = ownerCount;
          _ownershipHistory = owners.reversed.toList();
          _isCarSold = isSold;
          _saleInfo = sale;
          
          _isLoading = false;
        });
      } else {
        setState(() {
          _exists = false;
          _isLoading = false;
        });
      }
    } catch (e) {
      print("Error loading report: $e");
      setState(() => _isLoading = false);
    }
  }

  void _analyzeWithAI() async {
  if (_carSpecs == null) return;

  setState(() {
    _isAiLoading = true;
    _aiAnalysisResult = null;
  });

  try {
    // ==========================================
    // 1. EXTRACTION DES DONNÉES DU VÉHICULE
    // ==========================================

    final int year = int.tryParse(_carSpecs!['year']?.toString() ?? '0') ?? 0;
    final int mileage = int.tryParse(_carSpecs!['mileage']?.toString() ?? '0') ?? 0;

    final int currentYear = DateTime.now().year;
    final int carAge = math.max(0, currentYear - year);

    // Nombre de propriétaires
    final int owners = math.max(1, _ownerCount);

    // Nombre d'interventions enregistrées
    final int repairs = _history.where((record) {
      try {
        final String serviceType = record[2].toString().toLowerCase();

        return serviceType.contains('repair') ||
               serviceType.contains('réparation') ||
               serviceType.contains('reparation') ||
               serviceType.contains('panne');
      } catch (e) {
        return false;
      }
    }).length;

    // ==========================================
    // 2. CALCUL DES SOUS-SCORES
    // ==========================================

    // Kilométrage : poids 35%
    final double kmScore =
        100 * math.exp(-mileage / 200000);

    // Âge : poids 25%
    final double ageScore =
        100 * math.exp(-carAge / 15);

    // Réparations : poids 25%
    final double repairScore =
        100 * math.exp(-repairs / 5);

    // Nombre de propriétaires : poids 15%
    final double ownerScore =
        100 * math.exp(-(owners - 1) / 2);

    // ==========================================
    // 3. SCORE GLOBAL (modele IA entraine)
    // ==========================================

    // Le backend n'expose pas encore les accidents : valeur neutre par defaut.
    const int accidents = 0;
    final double score = VehicleScoreModel.predict(
      year: year,
      mileage: mileage,
      repairs: repairs,
      owners: owners,
      accidents: accidents,
    );

    // ==========================================
    // 4. CLASSIFICATION DU VÉHICULE
    // ==========================================

    String status;
    String recommendation;

    if (score >= 90) {
      status = "Excellent 🟢";
      recommendation = "Vehicle in excellent estimated condition.";
    } else if (score >= 75) {
      status = "Very Good 🟢";
      recommendation = "Vehicle in very good estimated condition.";
    } else if (score >= 60) {
      status = "Good 🟡";
      recommendation = "Vehicle in good estimated condition.";
    } else if (score >= 40) {
      status = "Average 🟠";
      recommendation = "Vehicle requires additional inspection.";
    } else {
      status = "Poor 🔴";
      recommendation = "Vehicle requires careful mechanical inspection.";
    }

    // ==========================================
    // 5. RÉSULTAT FINAL
    // ==========================================

    String resultText = '''
 VEHICLE AI ANALYSIS

 AI Model: ${VehicleScoreModel.name} v${VehicleScoreModel.version}

 Overall Condition Score: ${score.toStringAsFixed(2)}/100

 Vehicle Status: $status

--------------------------------

 VEHICLE INFORMATION

 Manufacturing Year: $year
 Vehicle Age: $carAge years
 Mileage: ${NumberFormat('#,##0', 'fr_FR').format(mileage)} km
 Recorded Repairs: $repairs
 Previous Owners: $owners

--------------------------------

 INDICATIVE FACTORS

 Mileage Factor: ${kmScore.toStringAsFixed(2)}/100

 Age Factor: ${ageScore.toStringAsFixed(2)}/100

 Repairs Factor: ${repairScore.toStringAsFixed(2)}/100

 Ownership Factor: ${ownerScore.toStringAsFixed(2)}/100

--------------------------------
''';

    if (mounted) {
      setState(() {
        _aiAnalysisResult = resultText;
        _isAiLoading = false;
      });
    }

  } catch (e) {
    if (mounted) {
      setState(() {
        _aiAnalysisResult = "Error during vehicle analysis: $e";
        _isAiLoading = false;
      });
    }
  }
}

  String _formatTimestamp(dynamic timestamp) {
    if (timestamp == null) return "--/--/----";
    final raw = (timestamp as num?)?.toInt() ?? 0;
    if (raw <= 0) return "--/--/----";
    // Certains enregistrements sont en secondes, d'autres en millisecondes.
    final ms = raw > 100000000000 ? raw : raw * 1000;
    DateTime date = DateTime.fromMillisecondsSinceEpoch(ms);
    return "${date.day}/${date.month}/${date.year}";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Vehicle Report",
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        backgroundColor: Colors.blue[900],
        elevation: 0,
      ),
      body: _isLoading 
        ? Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(color: Colors.blue[700]),
                SizedBox(height: 16),
                Text(
                  "Loading vehicle data...",
                  style: GoogleFonts.poppins(color: Colors.grey[600]),
                ),
              ],
            ),
          )
        : (_carSpecs == null || !_exists)
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.red[50],
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.error_outline, size: 60, color: Colors.red[400]),
                  ),
                  SizedBox(height: 20),
                  Text(
                    "VIN Not Found",
                    style: GoogleFonts.poppins(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[800],
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    "This VIN does not exist on the Blockchain.",
                    style: GoogleFonts.poppins(
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderCard(),
                  SizedBox(height: 20),
                  _buildAISection(),
                  SizedBox(height: 20),
                  SizedBox(height: 20),
    _buildOwnershipSection(),
                  Text(
                    "Technical Specifications",
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.blue[900],
                    ),
                  ),
                  SizedBox(height: 12),
                  _buildSpecsGrid(),
                  SizedBox(height: 24),
                  Divider(thickness: 1, color: Colors.grey[200]),
                  SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(Icons.history, color: Colors.blue[900]),
                      SizedBox(width: 10),
                      Text(
                        "Maintenance History",
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.blue[900],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  _buildHistoryList(),
                ],
              ),
            ),
    );
  }

  Widget _buildAISection() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.indigo[50]!, Colors.indigo[100]!.withOpacity(0.3)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.indigo.withOpacity(0.2)),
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
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.indigo[100],
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.psychology, color: Colors.indigo[700], size: 24),
                  ),
                  SizedBox(width: 10),
                  Text(
                    "AI Expert Analysis",
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.indigo[900],
                    ),
                  ),
                ],
              ),
              if (!_isAiLoading && _aiAnalysisResult == null)
                ElevatedButton(
                  onPressed: _analyzeWithAI,
                  child: Text(
                    "Analyze",
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo[700],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                )
            ],
          ),
          SizedBox(height: 12),
          if (_isAiLoading)
            Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: Colors.indigo[700]),
                    SizedBox(height: 8),
                    Text(
                      "Analyzing vehicle data...",
                      style: GoogleFonts.poppins(color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
            )
          else if (_aiAnalysisResult != null)
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _aiAnalysisResult!,
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
            )
          else
            Text(
              "Click 'Analyze' to get an AI evaluation of the vehicle's condition.",
              style: GoogleFonts.poppins(
                color: Colors.grey[600],
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }
  // ✅ NOUVEAU : Section propriété
  Widget _buildOwnershipSection() {
    // Nombre de mains : 1 = neuf, 2 = 1ère revente, 3 = 2ème revente...
    String handLabel;
    Color handColor;
    if (_ownerCount <= 1) {
      handLabel = "Véhicule neuf (1ère main)";
      handColor = Colors.green[700]!;
    } else if (_ownerCount == 2) {
      handLabel = "2ème main";
      handColor = Colors.blue[700]!;
    } else if (_ownerCount == 3) {
      handLabel = "3ème main";
      handColor = Colors.orange[700]!;
    } else {
      handLabel = "$_ownerCount ème main";
      handColor = Colors.red[700]!;
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête : nombre de mains
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: handColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.people_alt, color: handColor, size: 24),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Nombre de propriétaires",
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.grey[600],
                      ),
                    ),
                    Text(
                      handLabel,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: handColor,
                      ),
                    ),
                  ],
                ),
              ),
              // Badge "Vendu" si déjà vendu
              if (_isCarSold)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.red[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sell, size: 12, color: Colors.red[700]),
                      SizedBox(width: 4),
                      Text(
                        "VENDU",
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.red[700],
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.green[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green[200]!),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, size: 12, color: Colors.green[700]),
                      SizedBox(width: 4),
                      Text(
                        "DISPONIBLE",
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.green[700],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          // Historique des propriétaires
          if (_ownershipHistory.isNotEmpty) ...[
            SizedBox(height: 16),
            Divider(color: Colors.grey[200]),
            SizedBox(height: 8),
            Text(
              "Historique des propriétaires",
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.grey[700],
              ),
            ),
            SizedBox(height: 8),
            ..._ownershipHistory.asMap().entries.map((entry) {
              int idx = entry.key;
              var owner = entry.value;
              String addr = (owner['owner'] ?? '').toString();
              final price =
                  double.tryParse('${owner['purchasePrice'] ?? owner['soldPrice'] ?? owner['price'] ?? 0}') ?? 0;
              DateTime date = DateTime.fromMillisecondsSinceEpoch(
                  (int.tryParse('${owner['purchaseDate'] ?? owner['soldAt'] ?? 0}') ?? 0) * 1000);
              bool isFirst = idx == _ownershipHistory.length - 1;

              return Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: isFirst ? Colors.blue[50] : Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          "${_ownerCount - idx}",
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            color: isFirst ? Colors.blue[700] : Colors.grey[600],
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFirst ? "Propriétaire actuel" : "Ancien propriétaire",
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.grey[500],
                            ),
                          ),
                          Text(
                            addr.length > 12
                                ? "${addr.substring(0, 8)}...${addr.substring(addr.length - 4)}"
                                : addr,
                          style: TextStyle(
    fontSize: 11,
    color: Colors.blueGrey[800],
    fontFamily: 'monospace',
  ),
                          ),
                          Text(
                            "${date.day}/${date.month}/${date.year} • ${price > 0 ? '$price DT' : 'Fabrication'}",
                            style: GoogleFonts.poppins(
                              fontSize: 10,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ],
        ],
      ),
    );
  }
  Widget _buildHeaderCard() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.blue[700]!, Colors.blue[900]!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withOpacity(0.3),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.verified_user, color: Colors.white, size: 40),
          ),
          SizedBox(height: 12),
          Text(
            "${_carSpecs!['brand']} ${_carSpecs!['model']}",
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 4),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
          child: Text(
  "VIN: ${widget.vin}",
 style: TextStyle(
  fontSize: 11,
  color: Colors.blueGrey[800],
  fontFamily: 'monospace',
),
),
          ),
        ],
      ),
    );
  }

  Widget _buildSpecsGrid() {
    return GridView.count(
      shrinkWrap: true,
      physics: NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      childAspectRatio: 2.8,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      children: [
        _specTile(Icons.calendar_today, "Year", "${_carSpecs!['year']}"),
        _specTile(Icons.palette, "Color", "${_carSpecs!['color']}"),
        _specTile(Icons.local_gas_station, "Fuel", "${_carSpecs!['fuel']}"),
        _specTile(Icons.settings, "Transmission", "${_carSpecs!['transmission']}"),
      ],
    );
  }

  Widget _specTile(IconData icon, String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.blue[700], size: 20),
          SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 10,
                  color: Colors.grey[500],
                ),
              ),
              Text(
                value,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
          )
        ],
      ),
    );
  }

  Widget _buildHistoryList() {
    if (_history.isEmpty) {
      return Container(
        padding: EdgeInsets.all(24),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey[200]!),
        ),
        child: Column(
          children: [
            Icon(Icons.build, size: 40, color: Colors.grey[400]),
            SizedBox(height: 8),
            Text(
              "No maintenance history",
              style: GoogleFonts.poppins(
                color: Colors.grey[500],
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: NeverScrollableScrollPhysics(),
      itemCount: _history.length,
      itemBuilder: (ctx, i) {
        var log = _history[i];
        String dateStr = _formatTimestamp(log[0]);
        String km = log[1].toString();
        String type = log[2];
        String notes = log[3];
        String mechanic = log[4].toString();

        return Card(
          margin: EdgeInsets.only(bottom: 10),
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: Colors.blue[50],
                          child: Icon(Icons.build, color: Colors.blue[700], size: 16),
                        ),
                        SizedBox(width: 8),
                        Text(
                          type,
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      dateStr,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey[500],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                Text(
                  notes,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: Colors.grey[700],
                  ),
                ),
                SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.speed, size: 14, color: Colors.orange[600]),
                    SizedBox(width: 4),
                    Text(
                      "$km km",
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                    Spacer(),
                    Icon(Icons.person, size: 14, color: Colors.grey[400]),
                    SizedBox(width: 4),
                    Text(
                      "Mechanic: ${mechanic.trim().isEmpty ? 'Non renseigné' : (mechanic.length > 6 ? '${mechanic.substring(0, 6)}...' : mechanic)}",
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey[500],
                      ),
                    ),
                  ],
                )
              ],
            ),
          ),
        );
      },
    );
  }
}

class AdDetailsScreen extends StatefulWidget {
  final CarAd car;

  const AdDetailsScreen({Key? key, required this.car}) : super(key: key);

  @override
  _AdDetailsScreenState createState() => _AdDetailsScreenState();
}

class _AdDetailsScreenState extends State<AdDetailsScreen> {
  final _sourceController = TextEditingController();
  final _destinationController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _sourceController.text = widget.car.sellerAddress;
  }

  @override
  void dispose() {
    _sourceController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  void _showPurchaseDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Delivery Information",
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.blue[900],
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  "Confirm the delivery route details.",
                  style: GoogleFonts.poppins(
                    color: Colors.grey[600],
                    fontSize: 14,
                  ),
                ),
                SizedBox(height: 20),
                TextFormField(
                  controller: _destinationController,
                  decoration: InputDecoration(
                    labelText: "Your Address",
                    labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                    prefixIcon: Icon(Icons.location_on, color: Colors.red[400]),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  validator: (value) => value!.isEmpty ? "Please enter your address" : null,
                ),
                SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: Icon(Icons.local_shipping),
                    label: Text(
                      "CONFIRM ORDER",
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue[900],
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      if (_formKey.currentState!.validate()) {
                        Navigator.pop(ctx);
                        _processOrder();
                      }
                    },
                  ),
                ),
                SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

    void _processOrder() async {
    // Récupérer le service blockchain
    final blockchainService = BlockchainService();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.blue[700]),
                SizedBox(height: 16),
                Text(
                  "Traitement de l'achat...",
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 8),
                Text(
                  "Transaction en cours sur la blockchain",
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      // ✅ Appel blockchain : buyCar désactive automatiquement l'annonce
      String txHash = await blockchainService.buyCar(
        widget.car.id,
        widget.car.price.toInt(),
      );

      Navigator.pop(context); // Fermer le loader

      // ✅ Afficher le succès
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green[600], size: 28),
              SizedBox(width: 10),
              Text(
                "Achat réussi !",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Félicitations pour votre achat !",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              SizedBox(height: 12),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Véhicule: ${widget.car.make} ${widget.car.model}",
                      style: GoogleFonts.poppins(fontSize: 12),
                    ),
                    SizedBox(height: 4),
                    Text(
                      "Prix: ${NumberFormat('#,##0', 'fr_FR').format(widget.car.price)} DT",
                      style: GoogleFonts.poppins(fontSize: 12),
                    ),
                    SizedBox(height: 4),
                    Text(
                      "Hash: ${txHash.length > 14 ? '${txHash.substring(0, 14)}...' : txHash}",
                      style: TextStyle(
    fontSize: 11,
    color: Colors.blueGrey[800],
    fontFamily: 'monospace',
  ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 12),
              Text(
                "L'annonce a été automatiquement retirée du marché.",
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.green[700],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context); // Retour à la home
              },
              child: Text(
                "OK",
                style: GoogleFonts.poppins(
                  color: Colors.blue[700],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Erreur: $e"),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    String imgUrl = widget.car.imageUrl.trim();
    bool hasUrl = imgUrl.isNotEmpty && (imgUrl.startsWith('http') || imgUrl.startsWith('https'));

    return Scaffold(
      backgroundColor: Colors.white,
      bottomNavigationBar: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 12,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Price",
                  style: GoogleFonts.poppins(
                    color: Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
                Text(
                  "${NumberFormat('#,##0', 'fr_FR').format(widget.car.price)} DT",
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.blue[900],
                  ),
                ),
              ],
            ),
            Spacer(),
            ElevatedButton(
              onPressed: _showPurchaseDialog,
              child: Text(
                "BUY NOW",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          ],
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280.0,
            pinned: true,
            backgroundColor: Colors.white,
            elevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: Colors.black87),
              onPressed: () => Navigator.pop(context),
            ),
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                "${widget.car.make} ${widget.car.model}",
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  shadows: [Shadow(blurRadius: 4, color: Colors.black.withOpacity(0.3))],
                ),
              ),
              background: GestureDetector(
                onTap: () {
                  if (hasUrl) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FullScreenImageViewer(imageUrl: imgUrl)
                      )
                    );
                  }
                },
                child: Container(
                  color: Colors.grey[200],
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      hasUrl
                          ? Image.network(
                              imgUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (c, e, s) => Center(
                                child: Icon(Icons.broken_image, size: 60, color: Colors.grey[400]),
                              ),
                            )
                          : Center(
                              child: Icon(Icons.directions_car, size: 80, color: Colors.grey[400]),
                            ),
                      if (hasUrl)
                        Positioned(
                          bottom: 12,
                          right: 12,
                          child: Container(
                            padding: EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.6),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Icon(Icons.zoom_in, color: Colors.white, size: 24),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.blue[50],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "Model ${widget.car.year}",
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            color: Colors.blue[700],
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.green[50],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "Available",
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600,
                            color: Colors.green[700],
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 20),
                  Text(
                    "Features",
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _detailChip(Icons.speed, "${NumberFormat('#,##0', 'fr_FR').format(widget.car.mileage)} km"),
                      _detailChip(Icons.local_gas_station, widget.car.fuelType),
                      _detailChip(Icons.settings, widget.car.transmission),
                      _detailChip(Icons.flash_on, "${widget.car.horsePower} HP"),
                      _detailChip(Icons.directions_car, widget.car.bodyType),
                    ],
                  ),
                  SizedBox(height: 24),
                  Divider(thickness: 1, color: Colors.grey[200]),
                  SizedBox(height: 16),
                  Text(
                    "Description",
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      widget.car.description.isEmpty ? "No description provided." : widget.car.description,
                      style: GoogleFonts.poppins(
                        color: Colors.grey[700],
                        height: 1.6,
                      ),
                    ),
                  ),
                  SizedBox(height: 24),
                  Text(
                    "Seller Contact",
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                  SizedBox(height: 12),
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: Colors.blue[100],
                                radius: 24,
                                child: Icon(Icons.person, color: Colors.blue[700], size: 28),
                              ),
                              SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.car.sellerName,
                                      style: GoogleFonts.poppins(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      "ID: ${widget.car.sellerAddress.length > 10 ? '${widget.car.sellerAddress.substring(0, 6)}...${widget.car.sellerAddress.substring(widget.car.sellerAddress.length - 4)}' : (widget.car.sellerAddress.isEmpty ? 'N/A' : widget.car.sellerAddress)}",
                                      style: GoogleFonts.poppins(
                                        fontSize: 12,
                                        color: Colors.grey[500],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              icon: Icon(Icons.phone),
                              label: Text(
                                "Call: ${widget.car.sellerPhone}",
                                style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green[600],
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () {
                                // Implement call functionality
                              },
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 30),
                ],
              ),
            ),
          )
        ],
      ),
    );
  }

  Widget _detailChip(IconData icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey[100],
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.blue[700]),
          SizedBox(width: 6),
          Text(
            text,
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w500,
              fontSize: 12,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}

class FullScreenImageViewer extends StatelessWidget {
  final String imageUrl;
  const FullScreenImageViewer({required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: InteractiveViewer(
          panEnabled: true,
          minScale: 0.5,
          maxScale: 4.0,
          child: Image.network(
            imageUrl,
            fit: BoxFit.contain,
            errorBuilder: (c, e, s) => Icon(Icons.broken_image, color: Colors.grey[700], size: 80),
          ),
        ),
      ),
    );
  }
}