import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'package:google_fonts/google_fonts.dart';
import 'hedera_service.dart';



// ==========================================================
// 1. SERVICE BACKEND (Hedera / API)
// ==========================================================
class BlockchainService {
  final String userEmail;
  final HederaService _api = HederaService();

  BlockchainService(this.userEmail);

  Future<Map<String, String>> getUserWalletInfo() async {
    try {
      final status = await _api.fetchStatus();
      final balance = status.balanceHbar?.toStringAsFixed(4) ?? '0.0000';
      final account = status.operatorId?.isNotEmpty == true ? status.operatorId! : 'Non configuré';
      return {"address": account, "balance": balance};
    } catch (e) {
      print("Erreur récupération wallet: $e");
      return {"address": "Backend indisponible", "balance": "0.0000"};
    }
  }

  Future<String> postAd(String vin, String price, String mileage, String phone, String description, String image) async {
    try {
      await _api.postAd({
        'vin': vin,
        'price': price,
        'mileage': mileage,
        'phone': phone,
        'description': description,
        'image': image,
        'sellerEmail': userEmail,
        'active': true,
      });
      // ensure car record exists minimally
      final existing = await _api.fetchCar(vin);
      if (existing == null) {
        await _api.upsertCar({'vin': vin, 'ownerEmail': userEmail});
      }
      return 'ok';
    } catch (e) {
      print("Error postAd: $e");
      rethrow;
    }
  }

  Future<String> removeAd(String vin) async {
    try {
      await _api.removeAd(vin);
      return 'ok';
    } catch (e) {
      print("Error removeAd: $e");
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getAllCarsForSale() async {
    List<Map<String, dynamic>> carsForSale = [];
    try {
      final ads = await _api.fetchAds(activeOnly: true);
      for (final ad in ads) {
        final sellerEmail = (ad['sellerEmail'] ?? '').toString();
        if (sellerEmail.isNotEmpty && sellerEmail != userEmail) continue;
        final vin = (ad['vin'] ?? '').toString();
        final car = await _api.fetchCar(vin) ?? <String, dynamic>{};
        carsForSale.add({
          'vin': vin,
          'brand': (car['brand'] ?? '').toString(),
          'model': (car['model'] ?? '').toString(),
          'color': (car['color'] ?? '').toString(),
          'fuel': (car['fuel'] ?? '').toString(),
          'transmission': (car['transmission'] ?? '').toString(),
          'hp': (car['hp'] ?? '').toString(),
          'year': (car['year'] ?? '').toString(),
          'price': (ad['price'] ?? '').toString(),
          'mileage': (ad['mileage'] ?? '').toString(),
          'phone': (ad['phone'] ?? '').toString(),
          'desc': (ad['description'] ?? ad['desc'] ?? '').toString(),
          'image': (ad['image'] ?? '').toString(),
          'seller': sellerEmail,
        });
      }
    } catch (e) {
      print("Market Error: $e");
    }
    return carsForSale;
  }

  Future<List<dynamic>> getCarDetails(String vin) async {
    try {
      final car = await _api.fetchCar(vin);
      if (car == null) return [];
      return [
        car['brand'] ?? '',
        car['model'] ?? '',
        car['color'] ?? '',
        car['fuel'] ?? '',
        car['transmission'] ?? '',
        car['owner'] ?? '',
        car['hp'] ?? 0,
        car['year'] ?? 0,
      ];
    } catch (e) {
      return [];
    }
  }

  Future<List<dynamic>> getAd(String vin) async {
    try {
      final ad = await _api.fetchAd(vin);
      if (ad == null) return [];
      return [
        ad['price'] ?? '0',
        ad['mileage'] ?? '0',
        ad['phone'] ?? '',
        ad['description'] ?? ad['desc'] ?? '',
        ad['image'] ?? '',
        ad['active'] == true,
        ad['sellerEmail'] ?? '',
        ad['sellerEmail'] ?? '',
      ];
    } catch (e) {
      return [];
    }
  }

  void dispose() {
    _api.dispose();
  }
}

// ==========================================================
// 2. SELLER DASHBOARD
// ==========================================================
class SellerDashboard extends StatefulWidget {
  final String email;

  const SellerDashboard({Key? key, required this.email}) : super(key: key);

  @override
  _SellerDashboardState createState() => _SellerDashboardState();
}

class _SellerDashboardState extends State<SellerDashboard> {
  bool _isScanning = false;
  bool _isLoading = false;
  String? _scannedVIN;
  
  File? _selectedImage;
  Uint8List? _webImage;
  final ImagePicker _picker = ImagePicker();
  
  List<dynamic>? _fullCarData;
  bool _hasActiveAd = false;

  List<Map<String, dynamic>> _marketList = [];
  bool _isMarketLoading = true;

  final _priceController = TextEditingController();
  final _phoneController = TextEditingController();
  final _descController = TextEditingController();
  final imagecontroller = TextEditingController();
  final kilomeragecontroller = TextEditingController();
  final addressecontroller = TextEditingController();
  
  late BlockchainService _blockchainService;
  
  String _walletAddress = "Loading...";
  String _hbarBalance = "0.0000";

  @override
  void initState() {
    super.initState();
    _blockchainService = BlockchainService(widget.email);
    _loadMarketData();
    _loadWalletInfo();
  }

  @override
  void dispose() {
    _priceController.dispose();
    _phoneController.dispose();
    _descController.dispose();
    imagecontroller.dispose();
    kilomeragecontroller.dispose();
    addressecontroller.dispose();
    super.dispose();
  }

  void _loadWalletInfo() async {
    Map<String, String> data = await _blockchainService.getUserWalletInfo();
    String hbarBalance = data['balance']!;
    try {
      final hedera = HederaService();
      final status = await hedera.fetchStatus();
      if (status.balanceHbar != null) {
        hbarBalance = status.balanceHbar!.toStringAsFixed(4);
      }
      hedera.dispose();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _walletAddress = data['address']!;
        _hbarBalance = hbarBalance;
      });
    }
  }

  void _loadMarketData() async {
    List<Map<String, dynamic>> list = await _blockchainService.getAllCarsForSale();
    setState(() {
      _marketList = list;
      _isMarketLoading = false;
    });
  }

  Future<String?> _uploadImageToHosting(Uint8List imageBytes) async {
    try {
      String base64Image = base64Encode(imageBytes);
      String apiKey = "a6773e49533f789fd67dcb6cede17215";
      

      Uri url = Uri.parse("https://api.imgbb.com/1/upload?key=$apiKey");
      final response = await http.post(url, body: {"image": base64Image});

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(response.body);
        return jsonResponse['data']['url'];
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> _pickImage() async {
    try {
      final XFile? pickedFile = await _picker.pickImage(source: ImageSource.gallery);
      if (pickedFile != null) {
        setState(() => _isLoading = true);
        Uint8List? imageBytes;

        if (kIsWeb) {
          imageBytes = await pickedFile.readAsBytes();
          setState(() { _webImage = imageBytes; _selectedImage = null; });
        } else {
          imageBytes = await File(pickedFile.path).readAsBytes();
          setState(() { _selectedImage = File(pickedFile.path); _webImage = null; });
        }

        if (imageBytes != null) {
          String? uploadedUrl = await _uploadImageToHosting(imageBytes);
          if (uploadedUrl != null) {
            imagecontroller.text = uploadedUrl;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    Icon(Icons.check_circle, color: Colors.white),
                    SizedBox(width: 10),
                    Text("Image téléchargée avec succès !"),
                  ],
                ),
                backgroundColor: Colors.green,
                behavior: SnackBarBehavior.floating,
              ),
            );
          } else {
            imagecontroller.text = "https://i.ibb.co/xKxySPgz/bmw-x5-hybride.jpg";
          }
        }
        setState(() => _isLoading = false);
      }
    } catch (e) {
      setState(() => _isLoading = false);
    }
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
          backgroundColor: Colors.teal[800],
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.close, color: Colors.white),
            onPressed: () => setState(() => _isScanning = false),
          ),
        ),
        body: MobileScanner(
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
              child: Icon(Icons.storefront, color: Colors.white, size: 22),
            ),
            SizedBox(width: 10),
            Text(
              "Vendre ma voiture",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
        backgroundColor: Colors.teal[800],
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: Colors.white),
            onPressed: () {
              setState(() => _isMarketLoading = true);
              _loadMarketData();
              _loadWalletInfo();
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            if (_scannedVIN == null)...[
              _buildWalletCard(),
              _buildHomeWithList(),
            ] else
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: _buildSalesForm(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWalletCard() {
    return Container(
      margin: EdgeInsets.fromLTRB(16, 16, 16, 8),
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.teal[800]!, Colors.teal[400]!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.withOpacity(0.3),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Mon portefeuille",
                style: GoogleFonts.poppins(
                  color: Colors.white70,
                  fontSize: 14,
                ),
              ),
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.account_balance_wallet, color: Colors.white70, size: 20),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            "$_hbarBalance HBAR",
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 4),
          Row(
  children: [
    Expanded(
      child: Text(
        _walletAddress.length > 20
            ? "${_walletAddress.substring(0, 10)}...${_walletAddress.substring(_walletAddress.length - 5)}"
            : _walletAddress,
       style: TextStyle(
  color: Colors.white54,
  fontSize: 12,
  fontFamilyFallback: ['monospace'],
),
      ),
    ),
    SizedBox(width: 8),
    Icon(Icons.copy, size: 14, color: Colors.white54),
  ],
),
        ],
      ),
    );
  }

  Widget _buildHomeWithList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildScanCard(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.teal[50],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.car_rental, size: 18, color: Colors.teal[700]),
              ),
              SizedBox(width: 10),
              Text(
                "Mes annonces",
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.teal[900],
                ),
              ),
              Spacer(),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.teal[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  "${_marketList.length}",
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    color: Colors.teal[700],
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_isMarketLoading)
          Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  CircularProgressIndicator(color: Colors.teal[700]),
                  SizedBox(height: 12),
                  Text(
                    "Chargement des annonces...",
                    style: GoogleFonts.poppins(
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (_marketList.isEmpty)
          Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.storefront, size: 60, color: Colors.grey[300]),
                  SizedBox(height: 12),
                  Text(
                    "Aucune annonce",
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      color: Colors.grey[600],
                    ),
                  ),
                  Text(
                    "Scannez un véhicule pour commencer",
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey[400],
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: NeverScrollableScrollPhysics(),
            itemCount: _marketList.length,
            itemBuilder: (ctx, i) {
              final car = _marketList[i];
              return CarListingCard(
                car: car,
                onEdit: () {
                  setState(() {
                    _scannedVIN = car['vin'];
                    _hasActiveAd = true;
                    _priceController.text = car['price'];
                    _phoneController.text = car['phone'];
                    _descController.text = car['desc'];
                    imagecontroller.text = car['image'];
                    kilomeragecontroller.text = car['mileage'];
                    addressecontroller.text = car['seller'];
                    _handleScannedCode(car['vin']);
                  });
                },
                onDelete: () => _confirmDelete(car['vin'], isSold: false),
                onSold: () => _confirmDelete(car['vin'], isSold: true),
              );
            },
          ),
      ],
    );
  }

  Widget _buildScanCard() {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(horizontal: 16),
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.teal[700]!, Colors.teal[400]!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.withOpacity(0.4),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.qr_code_scanner, size: 50, color: Colors.white),
          ),
          SizedBox(height: 12),
          Text(
            "Vendre votre voiture",
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            "Scannez le VIN pour commencer",
            style: GoogleFonts.poppins(
              color: Colors.white70,
              fontSize: 14,
            ),
          ),
          SizedBox(height: 20),
          SizedBox(
            width: 140,
            child: ElevatedButton.icon(
              icon: Icon(Icons.camera_alt, color: Colors.teal[700]),
              label: Text(
                "SCANNER",
                style: GoogleFonts.poppins(
                  color: Colors.teal[700],
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => setState(() => _isScanning = true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalesForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_fullCarData != null)
          CarDetailsCard(carData: _fullCarData!, vin: _scannedVIN!),

        SizedBox(height: 24),

        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey[200]!),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: SwitchListTile(
            title: Text(
              _hasActiveAd ? "Annonce en ligne" : "Annonce hors ligne",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: _hasActiveAd ? Colors.green[700] : Colors.grey[600],
              ),
            ),
            subtitle: Text(
              _hasActiveAd ? "La voiture est visible sur le marché" : "Activez pour vendre",
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: Colors.grey[500],
              ),
            ),
            value: _hasActiveAd,
            activeColor: Colors.green[700],
            activeTrackColor: Colors.green[100],
            inactiveThumbColor: Colors.grey[400],
            onChanged: (bool value) {
              if (_hasActiveAd && !value) {
                _markAsSold();
              } else if (!_hasActiveAd && value) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text("Remplissez les détails et cliquez sur 'PUBLIER'"),
                    backgroundColor: Colors.orange,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
        ),

        SizedBox(height: 20),
        Text(
          "Détails de l'annonce",
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Colors.black87,
          ),
        ),
        SizedBox(height: 10),

        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: _priceController,
            keyboardType: TextInputType.number,
            style: GoogleFonts.poppins(fontSize: 15),
            decoration: InputDecoration(
              labelText: "Prix (TND)",
              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
              prefixIcon: Icon(Icons.monetization_on, color: Colors.teal[700]),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        SizedBox(height: 10),
        
        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: kilomeragecontroller,
            keyboardType: TextInputType.number,
            style: GoogleFonts.poppins(fontSize: 15),
            decoration: InputDecoration(
              labelText: "Kilométrage actuel",
              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
              suffixText: "km",
              suffixStyle: GoogleFonts.poppins(
                color: Colors.grey[500],
                fontWeight: FontWeight.w600,
              ),
              prefixIcon: Icon(Icons.speed, color: Colors.teal[700]),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        SizedBox(height: 10),
        
        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            style: GoogleFonts.poppins(fontSize: 15),
            decoration: InputDecoration(
              labelText: "Téléphone",
              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
              prefixIcon: Icon(Icons.phone, color: Colors.teal[700]),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        SizedBox(height: 10),

        GestureDetector(
          onTap: _pickImage,
          child: Container(
            height: 160,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey[300]!),
              image: _getDisplayImage(),
            ),
            child: (_selectedImage == null && _webImage == null && imagecontroller.text.isEmpty)
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo, size: 40, color: Colors.grey[500]),
                      SizedBox(height: 8),
                      Text(
                        "Tapez pour ajouter une photo",
                        style: GoogleFonts.poppins(
                          color: Colors.grey[500],
                          fontSize: 14,
                        ),
                      ),
                    ],
                  )
                : null,
          ),
        ),
        
        SizedBox(height: 10),
        
        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: addressecontroller,
            maxLines: 2,
            style: GoogleFonts.poppins(fontSize: 15),
            decoration: InputDecoration(
              labelText: "Adresse de livraison",
              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
              prefixIcon: Icon(Icons.location_on, color: Colors.teal[700]),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        SizedBox(height: 10),
        
        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            controller: _descController,
            maxLines: 3,
            style: GoogleFonts.poppins(fontSize: 15),
            decoration: InputDecoration(
              labelText: "Description",
              labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
              prefixIcon: Icon(Icons.note, color: Colors.teal[700]),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),

        SizedBox(height: 24),

        if (_isLoading)
          Center(
            child: Column(
              children: [
                CircularProgressIndicator(color: Colors.teal[700]),
                SizedBox(height: 12),
                Text(
                  "Transaction en cours...",
                  style: GoogleFonts.poppins(
                    color: Colors.grey[600],
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  child: Text(
                    _hasActiveAd ? "METTRE À JOUR" : "PUBLIER L'ANNONCE",
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal[700],
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  onPressed: _postAd,
                ),
              ),

              if (_hasActiveAd)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      child: Text(
                        "Supprimer l'annonce",
                        style: GoogleFonts.poppins(
                          color: Colors.red[700],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: Colors.red[300]!),
                        padding: EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => _deleteAd(isSold: false),
                    ),
                  ),
                ),

              TextButton(
                child: Text(
                  "Annuler",
                  style: GoogleFonts.poppins(
                    color: Colors.grey[600],
                  ),
                ),
                onPressed: () => setState(() {
                  _scannedVIN = null;
                  _fullCarData = null;
                }),
              ),
            ],
          ),
      ],
    );
  }

  DecorationImage? _getDisplayImage() {
    if (_webImage != null) return DecorationImage(image: MemoryImage(_webImage!), fit: BoxFit.cover);
    if (_selectedImage != null) return DecorationImage(image: FileImage(_selectedImage!), fit: BoxFit.cover);
    if (imagecontroller.text.isNotEmpty && imagecontroller.text.startsWith('http')) {
      return DecorationImage(image: NetworkImage(imagecontroller.text), fit: BoxFit.cover);
    }
    return null;
  }

  void _confirmDelete(String vin, {required bool isSold}) async {
    bool? confirm = await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            Icon(
              isSold ? Icons.check_circle : Icons.warning,
              color: isSold ? Colors.green[700] : Colors.red[700],
            ),
            SizedBox(width: 10),
            Text(
              isSold ? "Confirmer la vente" : "Supprimer l'annonce",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        content: Text(
          isSold
              ? "Avez-vous vendu ce véhicule ? Il sera retiré de la liste."
              : "Voulez-vous vraiment supprimer cette annonce ?",
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            child: Text(
              "Annuler",
              style: GoogleFonts.poppins(color: Colors.grey[600]),
            ),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          ElevatedButton(
            child: Text(
              "Confirmer",
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: isSold ? Colors.green[700] : Colors.red[700],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirm == true) _processDirectRemoval(vin, isSold);
  }

  void _processDirectRemoval(String vin, bool isSold) async {
    setState(() => _isLoading = true);
    try {
      await _blockchainService.removeAd(vin);
      _showSuccess(isSold ? "Félicitations ! Véhicule vendu." : "Annonce supprimée.");
      _loadMarketData();
    } catch (e) {
      _showError("Erreur: $e");
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _markAsSold() async {
    bool? confirm = await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            Icon(Icons.sell, color: Colors.green[700]),
            SizedBox(width: 10),
            Text(
              "Marquer comme vendu ?",
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        content: Text(
          "Cela retirera l'annonce de la liste publique.",
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            child: Text(
              "Annuler",
              style: GoogleFonts.poppins(color: Colors.grey[600]),
            ),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          ElevatedButton(
            child: Text(
              "OUI, VENDU",
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green[700],
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirm == true) _deleteAd(isSold: true);
    else setState(() {});
  }

  Future<void> _handleScannedCode(String? code) async {
    if (code == null) return;
    setState(() {
      _isScanning = false;
      _isLoading = true;
    });

    try {
      String vin = code.contains("VIN:") ? code.split("VIN:")[1].split("|")[0] : code;
      if (code.contains("/")) vin = code.split("/").last;
      vin = vin.trim();

      List<dynamic> carData = await _blockchainService.getCarDetails(vin);
      List<dynamic> adData = await _blockchainService.getAd(vin);

      if (carData.isNotEmpty) {
        setState(() {
          _scannedVIN = vin;
          _fullCarData = carData;

          if (adData.isNotEmpty && adData.length >= 6 && adData[5] == true) {
            _hasActiveAd = true;
            _priceController.text = adData[0].toString();
            kilomeragecontroller.text = adData[1].toString();
            _phoneController.text = adData[2];
            imagecontroller.text = adData[4];

            String fullDesc = adData[3];
            if (fullDesc.contains("| Loc:")) {
              var parts = fullDesc.split("| Loc:");
              _descController.text = parts[0].trim();
              addressecontroller.text = parts[1].trim();
            } else {
              _descController.text = fullDesc;
              addressecontroller.text = "";
            }
          } else {
            _hasActiveAd = false;
            _priceController.clear();
            kilomeragecontroller.text = carData.length > 10 ? carData[10].toString() : '0';
            _phoneController.clear();
            _descController.clear();
            addressecontroller.clear();
            imagecontroller.clear();
            _webImage = null;
            _selectedImage = null;
          }
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
        _showError("Véhicule non trouvé.");
      }
    } catch (e) {
      setState(() => _isLoading = false);
      _showError("Erreur: $e");
    }
  }

  void _postAd() async {
    if (_priceController.text.isEmpty) {
      _showError("Veuillez entrer un prix.");
      return;
    }
    setState(() => _isLoading = true);

    String finalDesc = _descController.text;
    if (addressecontroller.text.isNotEmpty) {
      finalDesc += " | Loc: " + addressecontroller.text;
    }

    try {
      await _blockchainService.postAd(
        _scannedVIN!,
        _priceController.text,
        kilomeragecontroller.text,
        _phoneController.text,
        finalDesc,
        imagecontroller.text,
      );
      _showSuccess("Annonce publiée/mise à jour !");
      _loadMarketData();
      setState(() {
        _hasActiveAd = true;
        _isLoading = false;
        _scannedVIN = null;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      _showError("Erreur: $e");
    }
  }

  void _deleteAd({bool isSold = false}) async {
    setState(() => _isLoading = true);
    try {
      await _blockchainService.removeAd(_scannedVIN!);
      _showSuccess(isSold ? "Félicitations pour la vente !" : "Annonce supprimée");
      _loadMarketData();
      setState(() {
        _scannedVIN = null;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      _showError("Erreur: $e");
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

  void _showSuccess(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.white),
            SizedBox(width: 10),
            Expanded(child: Text(msg)),
          ],
        ),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// ==========================================================
// 3. CAR DETAILS CARD
// ==========================================================
class CarDetailsCard extends StatelessWidget {
  final List<dynamic> carData;
  final String vin;
  const CarDetailsCard({Key? key, required this.carData, required this.vin}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (carData.length < 8) return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Text("Données incomplètes"),
      ),
    );

    String brand = carData[0];
    String model = carData[1];
    String color = carData[2];
    String fuel = carData[3];
    String transmission = carData[4];
    String hp = carData[6].toString();
    String year = carData[7].toString();

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(16),
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.teal[800]!, Colors.teal[600]!],
              ),
            ),
            child: Column(
              children: [
                Text(
                  "$brand $model",
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    "VIN: $vin",
                    style: TextStyle(
  color: Colors.white,
  fontSize: 12,
  letterSpacing: 1,
  fontFamilyFallback: ['monospace'],
),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _detailItem(Icons.palette, "Couleur", color),
                    _detailItem(Icons.flash_on, "Puissance", "$hp HP"),
                    _detailItem(Icons.event_seat, "Places", "5"),
                  ],
                ),
                Divider(height: 24, color: Colors.grey[200]),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _detailItem(Icons.local_gas_station, "Carburant", fuel),
                    _detailItem(Icons.calendar_today, "Année", year),
                    _detailItem(Icons.settings, "Transmission", transmission),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailItem(IconData icon, String label, String value) {
    return Column(
      children: [
        Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.teal[50],
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.teal[700], size: 24),
        ),
        SizedBox(height: 4),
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
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: Colors.black87,
          ),
        ),
      ],
    );
  }
}

// ==========================================================
// 4. CAR LISTING CARD
// ==========================================================
class CarListingCard extends StatelessWidget {
  final Map<String, dynamic> car;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onSold;

  const CarListingCard({
    Key? key,
    required this.car,
    required this.onEdit,
    required this.onDelete,
    required this.onSold,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    String? imageUrl = car['image'];
    bool hasValidImage = imageUrl != null && imageUrl.isNotEmpty && imageUrl.startsWith('http');

    return Card(
      elevation: 3,
      margin: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Container(
            height: 150,
            width: double.infinity,
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.teal[700],
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              image: hasValidImage
                  ? DecorationImage(image: NetworkImage(imageUrl), fit: BoxFit.cover)
                  : null,
            ),
            child: hasValidImage
                ? null
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.directions_car, size: 50, color: Colors.white54),
                      Text(
                        "Pas d'image",
                        style: GoogleFonts.poppins(color: Colors.white70),
                      ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        "${car['brand']} ${car['model']}",
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.teal[50],
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "${car['price']} DT",
                        style: GoogleFonts.poppins(
                          color: Colors.teal[700],
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _iconText(Icons.speed, "${car['mileage']} km"),
                    _iconText(Icons.calendar_today, "${car['year']}"),
                    _iconText(Icons.local_gas_station, "${car['fuel']}"),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  car['desc'] ?? "Aucune description",
                  style: GoogleFonts.poppins(
                    fontStyle: FontStyle.italic,
                    color: Colors.grey[600],
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.grey[200]),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                TextButton.icon(
                  icon: Icon(Icons.edit, size: 18, color: Colors.blue[700]),
                  label: Text(
                    "Modifier",
                    style: GoogleFonts.poppins(
                      color: Colors.blue[700],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onPressed: onEdit,
                ),
                ElevatedButton.icon(
                  icon: Icon(Icons.check, size: 18),
                  label: Text(
                    "VENDU",
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green[700],
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size(0, 36),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: onSold,
                ),
                IconButton(
                  icon: Icon(Icons.delete, size: 20, color: Colors.red[400]),
                  onPressed: onDelete,
                  tooltip: "Supprimer",
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconText(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 14, color: Colors.grey[500]),
        SizedBox(width: 4),
        Text(
          text,
          style: GoogleFonts.poppins(
            fontSize: 12,
            color: Colors.grey[700],
          ),
        ),
      ],
    );
  }
}