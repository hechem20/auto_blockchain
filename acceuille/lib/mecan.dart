import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'hedera_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';
// ==========================================================
// 1. BLOCKCHAIN SERVICE (LOGIC)
// ==========================================================

class BlockchainService {
  final HederaService _api = HederaService();

  Future<List<dynamic>> getCar(String vin) async {
    try {
      final car = await _api.fetchCar(vin);
      if (car == null) return [];
      return [
        car['brand'] ?? '', car['model'] ?? '', car['color'] ?? '',
        car['fuelType'] ?? car['fuel'] ?? '', car['transmission'] ?? '',
        car['owner'] ?? '', car['horsePower'] ?? car['hp'] ?? 0, car['year'] ?? 0,
      ];
    } catch (e) { print("Error getCar: $e"); return []; }
  }

  Future<List<Map<String, dynamic>>> getMyServiceLogs() async {
    try {
      final cars = await _api.fetchCars();
      final List<Map<String, dynamic>> logs = [];
      for (final car in cars) {
        final vin = (car['vin'] ?? '').toString();
        if (vin.isEmpty) continue;
        final services = await _api.fetchServices(vin);
        for (final sv in services) {
          logs.add({...sv, 'vin': vin, 'brand': car['brand'] ?? '?', 'model': car['model'] ?? '?'});
        }
      }
      logs.sort((a, b) => ((b['timestamp'] ?? 0) as num).compareTo((a['timestamp'] ?? 0) as num));
      return logs;
    } catch (e) { print("Error getMyServiceLogs: $e"); return []; }
  }

  Future<String> addServiceLog(String vin, int mileage, String serviceType, String notes) async {
    await _api.addService(vin, {'mileage': mileage, 'serviceType': serviceType, 'notes': notes, 'timestamp': DateTime.now().millisecondsSinceEpoch});
    return 'ok';
  }

  void dispose() { _api.dispose(); }
}

// ==========================================================
// 2. USER INTERFACE (DASHBOARD)
// ==========================================================
class MechanicDashboard extends StatefulWidget {
  @override
  _MechanicDashboardState createState() => _MechanicDashboardState();
}

class _MechanicDashboardState extends State<MechanicDashboard> {
  final BlockchainService _blockchainService = BlockchainService();

  bool _isScanning = false;
  bool _isLoading = false;
  
  String? _scannedVIN;
  String? _carBrand;
  String? _carModel;
  String? _currentMileage;

  // ============ NOUVEAU : Historique des interventions ============
  List<Map<String, dynamic>> _myServiceLogs = [];
  bool _isLoadingLogs = false;
  String _searchFilter = "";
  final _searchController = TextEditingController();

  final MobileScannerController _scannerController = MobileScannerController();
  final _mileageController = TextEditingController();
  final _notesController = TextEditingController();
  
  String _selectedServiceType = 'Regular Maintenance';
  final List<String> _serviceTypes = [
    'Regular Maintenance', 'Mechanical', 'Electrical', 'Bodywork', 'Tires', 'Other'
  ];

  // Map des icônes pour les types de service
  final Map<String, IconData> _serviceIcons = {
    'Regular Maintenance': Icons.build,
    'Mechanical': Icons.settings,
    'Electrical': Icons.bolt,
    'Bodywork': Icons.car_repair,
    'Tires': Icons.circle,
    'Other': Icons.more_horiz,
  };

  @override
  void initState() {
    super.initState();
    // Charger l'historique au démarrage
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMyServiceLogs();
    });
  }

  @override
  void dispose() {
    _scannerController.dispose();
    _mileageController.dispose();
    _notesController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isScanning) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            "Scanner le QR",
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          backgroundColor: Colors.orange[800],
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.close, color: Colors.white),
            onPressed: () => setState(() => _isScanning = false),
          ),
        ),
        body: MobileScanner(
          controller: _scannerController,
          onDetect: (capture) {
            final List<Barcode> barcodes = capture.barcodes;
            if (barcodes.isNotEmpty) {
              _handleScannedCode(barcodes.first.rawValue);
            }
          },
        ),
      );
    }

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
              child: Icon(Icons.build, color: Colors.white, size: 22),
            ),
            SizedBox(width: 10),
            Text(
              "Atelier Mécanique",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
        backgroundColor: Colors.orange[800],
        elevation: 0,
        actions: [
          // Badge compteur d'interventions
          if (_myServiceLogs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.build_circle, color: Colors.white, size: 14),
                      SizedBox(width: 4),
                      Text(
                        "${_myServiceLogs.length}",
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          IconButton(
            icon: Icon(Icons.refresh, color: Colors.white),
            tooltip: "Rafraîchir",
            onPressed: _isLoadingLogs ? null : _loadMyServiceLogs,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadMyServiceLogs,
        color: Colors.orange[700],
        child: SingleChildScrollView(
          physics: AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              _buildScanButton(),
              SizedBox(height: 20),
              
              if (_isLoading) 
                Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: Colors.orange[700]),
                      SizedBox(height: 16),
                      Text(
                        "Recherche du véhicule...",
                        style: GoogleFonts.poppins(
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                )
              else if (_scannedVIN == null) 
                _buildEmptyState()
              else 
                _buildServiceForm(),

              // ============ NOUVEAU : Liste des interventions ============
              SizedBox(height: 24),
              _buildMyServiceLogsSection(),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // CHARGEMENT DES INTERVENTIONS DEPUIS LA BLOCKCHAIN
  // ==========================================================
  Future<void> _loadMyServiceLogs() async {
    if (!mounted) return;
    setState(() => _isLoadingLogs = true);
    try {
      final logs = await _blockchainService.getMyServiceLogs();
      if (mounted) {
        setState(() {
          _myServiceLogs = logs;
          _isLoadingLogs = false;
        });
      }
    } catch (e) {
      print("Erreur chargement logs: $e");
      if (mounted) setState(() => _isLoadingLogs = false);
    }
  }

  // ==========================================================
  // WIDGET : LISTE DES INTERVENTIONS
  // ==========================================================
  Widget _buildMyServiceLogsSection() {
    final filtered = _searchFilter.isEmpty
        ? _myServiceLogs
        : _myServiceLogs.where((log) {
            final vin = (log['vin'] as String).toLowerCase();
            final brand = (log['brand'] as String).toLowerCase();
            final model = (log['model'] as String).toLowerCase();
            final service = (log['serviceType'] as String).toLowerCase();
            final q = _searchFilter.toLowerCase();
            return vin.contains(q) ||
                brand.contains(q) ||
                model.contains(q) ||
                service.contains(q);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // En-tête
        Row(
          children: [
            Container(
              padding: EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.orange[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.history, size: 18, color: Colors.orange[800]),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Mes interventions (${_myServiceLogs.length})",
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.blueGrey[800],
                ),
              ),
            ),
            if (_isLoadingLogs)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.orange[700],
                ),
              )
            else
              IconButton(
                icon: Icon(Icons.refresh, size: 20, color: Colors.orange[800]),
                onPressed: _loadMyServiceLogs,
              ),
          ],
        ),

        // Barre de recherche
        if (_myServiceLogs.isNotEmpty) ...[
          SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey[200]!),
            ),
            child: TextField(
              controller: _searchController,
              style: GoogleFonts.poppins(fontSize: 14),
              decoration: InputDecoration(
                hintText: "Rechercher par VIN, marque, type...",
                hintStyle: GoogleFonts.poppins(
                  color: Colors.grey[400],
                  fontSize: 13,
                ),
                prefixIcon:
                    Icon(Icons.search, color: Colors.orange[800], size: 20),
                suffixIcon: _searchFilter.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchFilter = "");
                        },
                      )
                    : null,
                border: InputBorder.none,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onChanged: (val) => setState(() => _searchFilter = val),
            ),
          ),
        ],

        SizedBox(height: 10),

        // Contenu
        if (_isLoadingLogs && _myServiceLogs.isEmpty)
          Container(
            padding: EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Column(
                children: [
                  CircularProgressIndicator(color: Colors.orange[700]),
                  SizedBox(height: 12),
                  Text(
                    "Chargement depuis la Blockchain...",
                    style: GoogleFonts.poppins(
                      color: Colors.grey[600],
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (filtered.isEmpty)
          Container(
            padding: EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.build_circle_outlined,
                    size: 50,
                    color: Colors.grey[300],
                  ),
                  SizedBox(height: 12),
                  Text(
                    _myServiceLogs.isEmpty
                        ? "Aucune intervention enregistrée"
                        : "Aucun résultat",
                    style: GoogleFonts.poppins(
                      color: Colors.grey[500],
                      fontSize: 14,
                    ),
                  ),
                  if (_myServiceLogs.isEmpty) ...[
                    SizedBox(height: 4),
                    Text(
                      "Scannez un véhicule pour commencer",
                      style: GoogleFonts.poppins(
                        color: Colors.grey[400],
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          ...filtered.map((log) => _buildServiceLogCard(log)).toList(),
      ],
    );
  }

  Widget _buildServiceLogCard(Map<String, dynamic> log) {
    final vin = log['vin'] as String;
    final brand = log['brand'] as String;
    final model = log['model'] as String;
    final serviceType = log['serviceType'] as String;
    final notes = log['notes'] as String;
    final mileage = int.tryParse('${log['mileage'] ?? log['mileageKm'] ?? 0}') ?? 0;
    final dateMs = int.tryParse('${log['date'] ?? 0}') ?? 0;
    final date =
        DateTime.fromMillisecondsSinceEpoch(dateMs * 1000);

    final icon = _serviceIcons[serviceType] ?? Icons.build;

    return Card(
      elevation: 2,
      margin: EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ligne 1 : icône + titre + QR
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.orange[50],
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Colors.orange[800], size: 22),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        serviceType,
                        style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Colors.blueGrey[800],
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        "$brand $model",
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                // Mini QR Code
                Container(
                  padding: EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey[200]!),
                  ),
                  child: QrImageView(
                    data: "https://myapp.com/verify/$vin",
                    version: QrVersions.auto,
                    size: 44,
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            // VIN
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
            SizedBox(height: 8),
            // Chips : date + heure + km
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _buildChip(
                  Icons.calendar_today,
                  "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}",
                ),
                _buildChip(
                  Icons.access_time,
                  "${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}",
                ),
                _buildChip(Icons.speed, "$mileage km"),
              ],
            ),
            // Notes
            if (notes.isNotEmpty) ...[
              SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  notes,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey[700],
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChip(IconData icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.orange[50],
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: Colors.orange[800]),
          SizedBox(width: 3),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 10,
              color: Colors.orange[900],
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // SCAN & FORMULAIRE
  // ==========================================================
  Widget _buildScanButton() {
    return Container(
      width: double.infinity,
      height: 60,
      child: ElevatedButton.icon(
        icon: Icon(Icons.qr_code_scanner, size: 28),
        label: Text(
          "Scanner le véhicule",
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.orange[700],
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
        ),
        onPressed: () => _showScanOptions(context),
      ),
    );
  }

  void _showScanOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Container(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: 16),
            ListTile(
              leading: Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.camera, color: Colors.blue[700]),
              ),
              title: Text(
                "Appareil photo",
                style: GoogleFonts.poppins(fontWeight: FontWeight.w500),
              ),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _isScanning = true);
              },
            ),
            ListTile(
              leading: Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green[50],
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.image, color: Colors.green[700]),
              ),
              title: Text(
                "Galerie",
                style: GoogleFonts.poppins(fontWeight: FontWeight.w500),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage();
              },
            ),
            SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final BarcodeCapture? capture =
          await _scannerController.analyzeImage(image.path);
      if (capture != null && capture.barcodes.isNotEmpty) {
        _handleScannedCode(capture.barcodes.first.rawValue);
      }
    }
  }

  Future<void> _handleScannedCode(String? code) async {
    if (code == null) return;
    
    setState(() {
      _isScanning = false;
      _isLoading = true;
    });

    try {
      String vin = code;

      if (code.contains("verify/")) {
        vin = code.split("verify/").last;
      } else if (code.contains("/")) {
        vin = code.split("/").last;
      } else if (code.contains("VIN:")) {
        vin = code.split("VIN:")[1].split("|")[0];
      }
      
      vin = vin.trim();
      print("🔎 Recherche du VIN: '$vin'");

      List<dynamic> carData = await _blockchainService.getCar(vin);

      if (carData.isNotEmpty) {
        setState(() {
          _scannedVIN = vin;
          _carBrand = carData[0];
          _carModel = carData[1];
          _currentMileage = carData[7].toString();
          _isLoading = false;
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 10),
                Text("Véhicule identifié: $_carBrand $_carModel"),
              ],
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() => _isLoading = false);
        _showError("Véhicule '$vin' introuvable sur la Blockchain !");
      }

    } catch (e) {
      setState(() => _isLoading = false);
      _showError("Erreur de scan: $e");
    }
  }

  void _saveToBlockchain() async {
    if (_mileageController.text.isEmpty || _notesController.text.isEmpty) {
      _showError("Veuillez remplir tous les champs");
      return;
    }

    int newKm = int.tryParse(_mileageController.text) ?? 0;
    int oldKm = int.tryParse(_currentMileage ?? "0") ?? 0;

    if (newKm <= oldKm) {
      _showError(
          "Le nouveau kilométrage ($newKm) doit être supérieur à l'ancien ($oldKm)");
      return;
    }

    setState(() => _isLoading = true);

    try {
      String txHash = await _blockchainService.addServiceLog(
        _scannedVIN!,
        newKm,
        _selectedServiceType,
        _notesController.text,
      );

      print("✅ Succès ! Hash: $txHash");

      // Recharger la liste des interventions depuis la blockchain
      await _loadMyServiceLogs();

      if (!mounted) return;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green[700]),
              SizedBox(width: 10),
              Text(
                "Succès",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Maintenance enregistrée sur la blockchain.",
                style: GoogleFonts.poppins(),
              ),
              SizedBox(height: 12),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blueGrey[800],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Hash:",
                      style: GoogleFonts.poppins(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      txHash.length > 20
                          ? "${txHash.substring(0, 20)}..."
                          : txHash,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontFamilyFallback: ['monospace'],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                setState(() {
                  _scannedVIN = null;
                  _mileageController.clear();
                  _notesController.clear();
                  _isLoading = false;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green[700],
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

    } catch (e) {
      setState(() => _isLoading = false);
      _showError("Erreur Blockchain: $e");
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.error_outline, color: Colors.white),
            SizedBox(width: 10),
            Expanded(child: Text(msg)),
          ],
        ),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.orange[50],
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.build_circle_outlined,
              size: 80,
              color: Colors.orange[300],
            ),
          ),
          SizedBox(height: 20),
          Text(
            "Prêt à intervenir",
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
          ),
          SizedBox(height: 8),
          Text(
            "Scannez un véhicule pour commencer",
            style: GoogleFonts.poppins(
              color: Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceForm() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // En-tête du véhicule
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.orange[50]!,
                    Colors.orange[100]!.withOpacity(0.3)
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange[200]!),
              ),
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange[100],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.directions_car,
                      color: Colors.orange[800],
                      size: 32,
                    ),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "$_carBrand $_carModel",
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                            color: Colors.black87,
                          ),
                        ),
                        SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.qr_code,
                                size: 14, color: Colors.grey[500]),
                            SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                "VIN: $_scannedVIN",
                                style: GoogleFonts.poppins(
                                  color: Colors.grey[600],
                                  fontSize: 12,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 4),
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green[50],
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.speed,
                                  size: 14, color: Colors.green[700]),
                              SizedBox(width: 4),
                              Text(
                                "Km actuel: $_currentMileage km",
                                style: GoogleFonts.poppins(
                                  color: Colors.green[700],
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: Colors.grey[500]),
                    onPressed: () => setState(() => _scannedVIN = null),
                  ),
                ],
              ),
            ),
            
            SizedBox(height: 20),
            
            // Type de service
            Text(
              "Type d'intervention",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.grey[700],
                fontSize: 14,
              ),
            ),
            SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
              ),
              child: DropdownButtonFormField<String>(
                value: _selectedServiceType,
                items: _serviceTypes.map((t) => DropdownMenuItem(
                  value: t,
                  child: Row(
                    children: [
                      Icon(
                        _serviceIcons[t] ?? Icons.build,
                        color: Colors.orange[700],
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Text(t),
                    ],
                  ),
                )).toList(),
                onChanged: (v) => setState(() => _selectedServiceType = v!),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
            
            SizedBox(height: 16),
            
            // Nouveau kilométrage
            Text(
              "Nouveau kilométrage",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.grey[700],
                fontSize: 14,
              ),
            ),
            SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                controller: _mileageController,
                keyboardType: TextInputType.number,
                style: GoogleFonts.poppins(fontSize: 15),
                decoration: InputDecoration(
                  hintText: "Entrez le nouveau kilométrage",
                  hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                  suffixText: "km",
                  suffixStyle: GoogleFonts.poppins(
                    color: Colors.grey[500],
                    fontWeight: FontWeight.w600,
                  ),
                  border: InputBorder.none,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
              ),
            ),
            
            SizedBox(height: 16),
            
            // Notes
            Text(
              "Description des travaux",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.grey[700],
                fontSize: 14,
              ),
            ),
            SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                controller: _notesController,
                maxLines: 3,
                style: GoogleFonts.poppins(fontSize: 15),
                decoration: InputDecoration(
                  hintText: "Décrivez les travaux effectués...",
                  hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                  border: InputBorder.none,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
              ),
            ),
            
            SizedBox(height: 24),
            
            // Bouton de validation
            ElevatedButton.icon(
              icon: Icon(Icons.save_as),
              label: Text(
                "VALIDER ET ENREGISTRER",
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: Size(double.infinity, 54),
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              onPressed: _isLoading ? null : _saveToBlockchain,
            ),
            
            if (_isLoading) ...[
              SizedBox(height: 12),
              Center(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.green[700],
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      "Enregistrement en cours...",
                      style: GoogleFonts.poppins(
                        color: Colors.grey[600],
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}