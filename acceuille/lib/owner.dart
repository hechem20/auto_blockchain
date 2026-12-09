import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:intl/intl.dart';
import 'hedera_service.dart';
import 'package:google_fonts/google_fonts.dart';

// ==========================================================
// 1. BLOCKCHAIN SERVICE
// ==========================================================
class BlockchainService {
  final HederaService _api = HederaService();

  Future<String> registerCar(
    String vin, String brand, String model, String color, String fuelType,
    String transmission, String bodyType, int horsePower, int year
  ) async {
    final car = await _api.upsertCar({
      'vin': vin, 'brand': brand, 'model': model, 'color': color,
      'fuelType': fuelType, 'transmission': transmission, 'bodyType': bodyType,
      'horsePower': horsePower, 'year': year, 'status': 'registered',
    });
    return (car['vin'] ?? vin).toString();
  }

  Future<List<Map<String, dynamic>>> getAllCars() async {
    try { return await _api.fetchCars(); } catch (e) { print('Erreur getAllCars: $e'); return []; }
  }

  void dispose() { _api.dispose(); }
}

// ==========================================================
// 2. STATIC DATA
// ==========================================================
class CarBrands {
  static const List<String> list = [
    'Toyota', 'Hyundai', 'Kia', 'Mercedes-Benz', 'BMW', 'Audi', 'Volkswagen',
    'Ford', 'Chevrolet', 'Nissan', 'Honda', 'Peugeot', 'Renault', 'Fiat'
  ];
}

// ==========================================================
// 3. UI DASHBOARD
// ==========================================================
class FactoryDashboard extends StatefulWidget {
  @override
  _FactoryDashboardState createState() => _FactoryDashboardState();
}

class _FactoryDashboardState extends State<FactoryDashboard> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final BlockchainService _blockchainService = BlockchainService();
  
  bool _isLoading = false;
  
  // Controllers
  final _vinController = TextEditingController();
  final _powerController = TextEditingController();
  final _seatsController = TextEditingController();
  final _newModelController = TextEditingController();
  final _searchController = TextEditingController();

  // Dropdown Variables
  String? _selectedBrand;
  String? _selectedModel;
  String? _selectedColor;
  String? _selectedFuel;
  String? _selectedTransmission;
  String? _selectedBodyType;
  String? _selectedBrandForNewModel;

  // État pour la liste des voitures
  List<Map<String, dynamic>> _carsList = [];
  bool _isLoadingCars = false;
  String _searchVin = "";

  // Options Lists
  final List<String> _colors = ['White', 'Black', 'Gray', 'Red', 'Blue', 'Green', 'Yellow'];
  final List<String> _fuelTypes = ['Petrol', 'Diesel', 'Hybrid', 'Electric'];
  final List<String> _transmissions = ['Automatic', 'Manual', 'CVT'];
  final List<String> _bodyTypes = ['Sedan', 'SUV', 'Hatchback', 'Pickup', 'Utility'];

  // Map des icônes pour les types de carburant
  final Map<String, IconData> _fuelIcons = {
    'Petrol': Icons.local_gas_station,
    'Diesel': Icons.local_gas_station,
    'Hybrid': Icons.electric_car,
    'Electric': Icons.bolt,
  };

  // Default Models
  Map<String, List<String>> _factoryModels = {
    'Toyota': ['Corolla', 'Camry', 'Hilux', 'Yaris'],
    'Hyundai': ['Accent', 'Elantra', 'Tucson'],
    'BMW': ['X5', 'Series 3', 'Series 5'],
    'Volkswagen': ['Golf', 'Polo', 'Passat', 'Tiguan'],
  };

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadCars();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _vinController.dispose();
    _powerController.dispose();
    _seatsController.dispose();
    _newModelController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.factory, color: Colors.white, size: 22),
            ),
            SizedBox(width: 10),
            Text(
              "Portail Usine",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
        backgroundColor: Colors.blueGrey[900],
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.amber[700],
          indicatorWeight: 3,
          labelColor: Colors.amber[700],
          unselectedLabelColor: Colors.white54,
          labelStyle: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          unselectedLabelStyle: GoogleFonts.poppins(
            fontSize: 13,
          ),
          tabs: [
            Tab(
              icon: Icon(Icons.app_registration),
              text: "Enregistrement",
            ),
            Tab(
              icon: Icon(Icons.settings_suggest),
              text: "Modèles",
            ),
            Tab(
              icon: Icon(Icons.qr_code_2),
              text: "Véhicules",
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildFullRegistrationForm(),
          _buildManageModelsTab(),
          _buildCarsListTab(),
        ],
      ),
    );
  }

  // --- TAB 1: FORM ---
  Widget _buildFullRegistrationForm() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle("1. Identité du véhicule", Icons.fingerprint),
          
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: TextField(
                      controller: _vinController,
                      style: GoogleFonts.poppins(fontSize: 15),
                      decoration: InputDecoration(
                        labelText: "Numéro de châssis (VIN)",
                        labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                        hintText: "17 caractères alphanumériques",
                        hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                        prefixIcon: Icon(Icons.fingerprint, color: Colors.blueGrey[700]),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDropdown(
                          "Marque",
                          _selectedBrand,
                          CarBrands.list,
                          (val) {
                            setState(() {
                              _selectedBrand = val;
                              _selectedModel = null;
                            });
                          },
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: _buildDropdown(
                          "Modèle",
                          _selectedModel,
                          (_selectedBrand != null && _factoryModels.containsKey(_selectedBrand))
                              ? _factoryModels[_selectedBrand]!
                              : [],
                          (val) => setState(() => _selectedModel = val),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          SizedBox(height: 16),
          _sectionTitle("2. Spécifications", Icons.settings),

          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildDropdown(
                          "Carrosserie",
                          _selectedBodyType,
                          _bodyTypes,
                          (val) => setState(() => _selectedBodyType = val),
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: _buildDropdown(
                          "Couleur",
                          _selectedColor,
                          _colors,
                          (val) => setState(() => _selectedColor = val),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDropdown(
                          "Carburant",
                          _selectedFuel,
                          _fuelTypes,
                          (val) => setState(() => _selectedFuel = val),
                          prefixIcon: _selectedFuel != null
                              ? Icon(_fuelIcons[_selectedFuel] ?? Icons.local_gas_station, color: Colors.blueGrey[700])
                              : null,
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: _buildDropdown(
                          "Transmission",
                          _selectedTransmission,
                          _transmissions,
                          (val) => setState(() => _selectedTransmission = val),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: TextField(
                            controller: _powerController,
                            keyboardType: TextInputType.number,
                            style: GoogleFonts.poppins(fontSize: 15),
                            decoration: InputDecoration(
                              labelText: "Puissance",
                              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                              suffixText: "HP",
                              suffixStyle: GoogleFonts.poppins(
                                color: Colors.grey[500],
                                fontWeight: FontWeight.w600,
                              ),
                              prefixIcon: Icon(Icons.speed, color: Colors.blueGrey[700]),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: TextField(
                            controller: _seatsController,
                            keyboardType: TextInputType.number,
                            style: GoogleFonts.poppins(fontSize: 15),
                            decoration: InputDecoration(
                              labelText: "Places",
                              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                              prefixIcon: Icon(Icons.people, color: Colors.blueGrey[700]),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          SizedBox(height: 24),

          _isLoading
              ? Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: Colors.blueGrey[700]),
                      SizedBox(height: 12),
                      Text(
                        "Communication avec la Blockchain...",
                        style: GoogleFonts.poppins(
                          color: Colors.grey[600],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
              : ElevatedButton.icon(
                  icon: Icon(Icons.qr_code_2, size: 28),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      "VALIDER ET GÉNÉRER LE QR",
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green[700],
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                    minimumSize: Size(double.infinity, 56),
                  ),
                  onPressed: _validateAndSubmit,
                ),
        ],
      ),
    );
  }

  // --- MAIN LOGIC ---
  void _validateAndSubmit() async {
    if (_vinController.text.isEmpty || _selectedBrand == null || _selectedModel == null ||
        _selectedColor == null || _selectedFuel == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.warning, color: Colors.white),
              SizedBox(width: 10),
              Expanded(
                child: Text("Veuillez remplir tous les champs obligatoires"),
              ),
            ],
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    String txHash = "Not registered";
    bool isSuccess = false;

    try {
      int hp = int.tryParse(_powerController.text) ?? 0;
      int year = DateTime.now().year;

      txHash = await _blockchainService.registerCar(
        _vinController.text,
        _selectedBrand!,
        _selectedModel!,
        _selectedColor!,
        _selectedFuel!,
        _selectedTransmission ?? "Manual",
        _selectedBodyType ?? "Sedan",
        hp,
        year,
      );

      isSuccess = true;
      
      // Recharger la liste des voitures après un enregistrement réussi
      _loadCars();

    } catch (e) {
      isSuccess = false;
      txHash = "offline_mode";
      print("UI Error: $e");
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _showSuccessDialog(txHash, isSuccess);
      }
    }
  }

  void _showSuccessDialog(String txHash, bool isSuccess) {
    DateTime now = DateTime.now();
    String formattedDate = DateFormat('yyyy-MM-dd HH:mm').format(now);

    String carSummary = """
VIN: ${_vinController.text}
Véhicule: $_selectedBrand $_selectedModel
Moteur: ${_powerController.text} HP ($_selectedFuel)
Date: $formattedDate
-------------------------
Hash: ${txHash.length > 15 ? txHash.substring(0, 15) + "..." : txHash}
${isSuccess ? "✅ Sécurisé sur Hedera" : "⚠️ Mode hors ligne"}
""";

    String qrData = "https://myapp.com/verify/${_vinController.text}";

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        insetPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSuccess ? Colors.green[50] : Colors.orange[50],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isSuccess ? Icons.check_circle : Icons.warning,
                color: isSuccess ? Colors.green[700] : Colors.orange[700],
              ),
            ),
            SizedBox(width: 10),
            Text(
              isSuccess ? "Succès !" : "Attention",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        "QR Code du véhicule",
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      SizedBox(height: 12),
                      Container(
                        padding: EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: QrImageView(
                          data: qrData,
                          version: QrVersions.auto,
                          size: 180,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey[50],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    carSummary,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.blueGrey[800],
                      fontFamilyFallback: ['monospace'],
                    ),
                  ),
                ),
                if (!isSuccess) ...[
                  SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange[50],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange[200]!),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.orange[700], size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Le QR a été généré mais l'enregistrement sur la blockchain a échoué.",
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: Colors.orange[700],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: Icon(Icons.print),
            label: Text(
              "Imprimer",
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _resetForm();
            },
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _resetForm();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueGrey[700],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              "OK",
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _resetForm() {
    _vinController.clear();
    _powerController.clear();
    _seatsController.clear();
    setState(() {
      _selectedModel = null;
      _selectedColor = null;
      _selectedFuel = null;
      _selectedTransmission = null;
      _selectedBodyType = null;
    });
  }

  // --- TAB 2: MANAGE MODELS ---
  Widget _buildManageModelsTab() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle("Gestion des modèles", Icons.settings_suggest),
          
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  _buildDropdown(
                    "Sélectionner une marque",
                    _selectedBrandForNewModel,
                    CarBrands.list,
                    (val) => setState(() => _selectedBrandForNewModel = val),
                  ),
                  SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[50],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: TextField(
                      controller: _newModelController,
                      style: GoogleFonts.poppins(fontSize: 15),
                      decoration: InputDecoration(
                        labelText: "Nouveau modèle",
                        labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                        hintText: "Ex: Model X",
                        hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                        prefixIcon: Icon(Icons.add, color: Colors.blueGrey[700]),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                  ),
                  SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: Icon(Icons.save),
                      label: Text(
                        "AJOUTER AU CATALOGUE",
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blueGrey[700],
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        if (_selectedBrandForNewModel != null && _newModelController.text.isNotEmpty) {
                          setState(() {
                            if (!_factoryModels.containsKey(_selectedBrandForNewModel)) {
                              _factoryModels[_selectedBrandForNewModel!] = [];
                            }
                            _factoryModels[_selectedBrandForNewModel]!.add(_newModelController.text);
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Row(
                                children: [
                                  Icon(Icons.check_circle, color: Colors.white),
                                  SizedBox(width: 10),
                                  Text("Modèle ajouté avec succès !"),
                                ],
                              ),
                              backgroundColor: Colors.green,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          _newModelController.clear();
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text("Veuillez sélectionner une marque et entrer un nom de modèle"),
                              backgroundColor: Colors.orange,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          
          SizedBox(height: 16),
          Text(
            "Catalogue des modèles",
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 16,
              color: Colors.blueGrey[800],
            ),
          ),
          SizedBox(height: 8),
          Expanded(
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: _factoryModels.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.inbox, size: 60, color: Colors.grey[300]),
                          SizedBox(height: 12),
                          Text(
                            "Aucun modèle",
                            style: GoogleFonts.poppins(
                              color: Colors.grey[500],
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      itemCount: _factoryModels.keys.length,
                      itemBuilder: (ctx, i) {
                        String brand = _factoryModels.keys.elementAt(i);
                        return ExpansionTile(
                          leading: Container(
                            padding: EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.blueGrey[50],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(Icons.directions_car, color: Colors.blueGrey[700], size: 20),
                          ),
                          title: Text(
                            brand,
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              color: Colors.blueGrey[800],
                            ),
                          ),
                          children: _factoryModels[brand]!.map((m) => ListTile(
                            leading: Icon(Icons.circle, size: 8, color: Colors.blueGrey[400]),
                            title: Text(
                              m,
                              style: GoogleFonts.poppins(
                                color: Colors.grey[700],
                                fontSize: 14,
                              ),
                            ),
                            trailing: IconButton(
                              icon: Icon(Icons.delete_outline, size: 18, color: Colors.red[400]),
                              onPressed: () {
                                setState(() {
                                  _factoryModels[brand]!.remove(m);
                                  if (_factoryModels[brand]!.isEmpty) {
                                    _factoryModels.remove(brand);
                                  }
                                });
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text("Modèle supprimé"),
                                    backgroundColor: Colors.red,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                            ),
                          )).toList(),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 3: CARS LIST ---
  Future<void> _loadCars() async {
    if (!mounted) return;
    setState(() => _isLoadingCars = true);
    try {
      final cars = await _blockchainService.getAllCars();
      if (mounted) {
        setState(() {
          _carsList = cars;
          _isLoadingCars = false;
        });
      }
    } catch (e) {
      print("Erreur chargement: $e");
      if (mounted) setState(() => _isLoadingCars = false);
    }
  }

  Widget _buildCarsListTab() {
    // Filtrer par VIN / marque / modèle
    final filtered = _searchVin.isEmpty
        ? _carsList
        : _carsList.where((c) =>
            (c['vin'] as String).toLowerCase().contains(_searchVin.toLowerCase()) ||
            (c['brand'] as String).toLowerCase().contains(_searchVin.toLowerCase()) ||
            (c['model'] as String).toLowerCase().contains(_searchVin.toLowerCase())
          ).toList();

    return Column(
      children: [
        // Barre de recherche + bouton refresh
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey[50],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: TextField(
                    controller: _searchController,
                    style: GoogleFonts.poppins(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: "Rechercher par VIN, marque...",
                      hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                      prefixIcon: Icon(Icons.search, color: Colors.blueGrey[700]),
                      suffixIcon: _searchVin.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchVin = "");
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                    onChanged: (val) => setState(() => _searchVin = val),
                  ),
                ),
              ),
              SizedBox(width: 8),
              Container(
                decoration: BoxDecoration(
                  color: Colors.blueGrey[700],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: IconButton(
                  icon: Icon(Icons.refresh, color: Colors.white),
                  onPressed: _isLoadingCars ? null : _loadCars,
                ),
              ),
            ],
          ),
        ),

        // Compteur
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(Icons.directions_car, size: 16, color: Colors.blueGrey[600]),
              SizedBox(width: 6),
              Text(
                "${filtered.length} véhicule(s) trouvé(s)",
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.blueGrey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),

        SizedBox(height: 8),

        // Liste
        Expanded(
          child: _isLoadingCars
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: Colors.blueGrey[700]),
                      SizedBox(height: 12),
                      Text(
                        "Chargement depuis la Blockchain...",
                        style: GoogleFonts.poppins(color: Colors.grey[600]),
                      ),
                    ],
                  ),
                )
              : filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.inbox, size: 60, color: Colors.grey[300]),
                          SizedBox(height: 12),
                          Text(
                            _carsList.isEmpty
                                ? "Aucun véhicule enregistré"
                                : "Aucun résultat",
                            style: GoogleFonts.poppins(
                              color: Colors.grey[500],
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadCars,
                      child: ListView.builder(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: filtered.length,
                        itemBuilder: (ctx, i) => _buildCarCard(filtered[i]),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildCarCard(Map<String, dynamic> car) {
    final vin = (car['vin'] ?? '').toString();
    final brand = (car['brand'] ?? '').toString();
    final model = (car['model'] ?? '').toString();
    final color = (car['color'] ?? '').toString();
    final fuel = (car['fuelType'] ?? car['fuel'] ?? '').toString();
    final hp = int.tryParse('${car['horsePower'] ?? car['hp'] ?? car['horsepower'] ?? 0}') ?? 0;
    final year = int.tryParse('${car['year'] ?? car['annee'] ?? 0}') ?? 0;
    final bodyType = (car['bodyType'] ?? '').toString();

    return Card(
      elevation: 2,
      margin: EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showCarDetailsDialog(car),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              // QR Code miniature
              Container(
                padding: EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey[200]!),
                ),
                child: QrImageView(
                  data: "https://myapp.com/verify/$vin",
                  version: QrVersions.auto,
                  size: 70,
                ),
              ),
              SizedBox(width: 12),
              // Infos
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "$brand $model",
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: Colors.blueGrey[800],
                      ),
                    ),
                    SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.fingerprint, size: 12, color: Colors.grey[500]),
                        SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            vin,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.grey[600],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildChip(Icons.calendar_today, "$year"),
                        _buildChip(Icons.palette, color),
                        _buildChip(Icons.bolt, "$hp HP"),
                        _buildChip(Icons.category, bodyType),
                        _buildChip(
                          fuel == 'Electric' ? Icons.bolt : Icons.local_gas_station,
                          fuel,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChip(IconData icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.blueGrey[50],
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: Colors.blueGrey[600]),
          SizedBox(width: 3),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 10,
              color: Colors.blueGrey[700],
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  void _showCarDetailsDialog(Map<String, dynamic> car) {
    final vin = (car['vin'] ?? '').toString();
    final manufacturer = (car['manufacturer'] ?? '').toString();
    final qrData = "https://myapp.com/verify/$vin";

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.blueGrey[50],
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.directions_car, color: Colors.blueGrey[700]),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "${car['brand']} ${car['model']}",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // QR Code agrandi
                Container(
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: QrImageView(
                    data: qrData,
                    version: QrVersions.auto,
                    size: 200,
                  ),
                ),
                SizedBox(height: 16),
                // Détails
                _buildDetailRow("VIN", vin),
                _buildDetailRow("Marque", car['brand']),
                _buildDetailRow("Modèle", car['model']),
                _buildDetailRow("Couleur", car['color']),
                _buildDetailRow("Carburant", car['fuelType']),
                _buildDetailRow("Transmission", car['transmission']),
                _buildDetailRow("Carrosserie", car['bodyType']),
                _buildDetailRow("Puissance", "${car['horsePower'] ?? car['hp'] ?? 0} HP"),
                _buildDetailRow("Année", "${car['year'] ?? car['annee'] ?? 0}"),
                _buildDetailRow("Kilométrage", "${car['mileage'] ?? car['km'] ?? 0} km"),
                _buildDetailRow(
                  "Adresse Usine",
                  manufacturer.length > 10 ? "${manufacturer.substring(0, 10)}..." : manufacturer,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: Icon(Icons.close, size: 18),
            label: Text(
              "Fermer",
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
            ),
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: Colors.grey[600],
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.blueGrey[800],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- UTILITY WIDGETS ---
  
  Widget _buildDropdown(
    String label,
    String? value,
    List<String> items,
    Function(String?) onChanged, {
    Widget? prefixIcon,
  }) {
    String? safeValue = items.contains(value) ? value : null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
      ),
      child: DropdownButtonFormField<String>(
        decoration: InputDecoration(
          labelText: label,
          labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
          prefixIcon: prefixIcon ?? Icon(Icons.arrow_drop_down, color: Colors.blueGrey[700]),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        value: safeValue,
        items: items.map((item) => DropdownMenuItem(
          value: item,
          child: Text(
            item,
            style: GoogleFonts.poppins(fontSize: 14),
          ),
        )).toList(),
        onChanged: onChanged,
        dropdownColor: Colors.white,
        style: GoogleFonts.poppins(fontSize: 14),
        icon: Icon(Icons.keyboard_arrow_down, color: Colors.blueGrey[500]),
        isExpanded: true,
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.blueGrey[100],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: Colors.blueGrey[700]),
          ),
          SizedBox(width: 10),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.blueGrey[800],
            ),
          ),
        ],
      ),
    );
  }
}