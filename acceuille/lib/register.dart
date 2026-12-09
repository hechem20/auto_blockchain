import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'hedera_service.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'dart:typed_data';
import 'package:http_parser/http_parser.dart';
import 'package:google_fonts/google_fonts.dart';

class RegisterPage extends StatefulWidget {
  @override
  _RegisterPageState createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController nomprenom = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController walletController = TextEditingController();
  
  String selectedRole = "Manufacturer";
  bool isLoading = false;
  bool _obscurePassword = true;

  // Variables de vérification AI améliorées
  XFile? _documentImage;
  bool _isVerifyingAI = false;
  bool _isIdentityVerified = false;
  String _aiFeedback = "";
  String _extractedText = "";
  double _confidenceScore = 0.0;
  List<String> _detectedKeywords = [];

  // Liste améliorée des mots-clés par type de document
  final Map<String, List<String>> diplomaKeywords = {
    'formation': [
      'formation', 'diplôme', 'diplome', 'certificat', 'certificate',
      'université', 'universite', 'école', 'ecole', 'institut',
      'licence', 'master', 'doctorat', 'bachelor'
    ],
    'attestation': [
      'attestation', 'certification', 'certifie', 'certifié', 'certified',
      'valide', 'validé', 'valid', 'authentique', 'authentic'
    ],
    'industrielle': [
      'industrielle', 'industriel', 'industrial', 'manufacturing',
      'mécanique', 'mecanique', 'mécanique', 'mechanical',
      'ingénierie', 'ingenierie', 'engineering', 'technique'
    ],
    'constructeur': [
      'constructeur', 'construction', 'automobile', 'manufacturer',
      'conception', 'design', 'prototype',"d'expert"
    ],
    'gouvernemental': [
      'république', 'republic', 'gouvernement', 'government',
      'ministère', 'ministere', 'ministry', 'officiel', 'official',
      'académie', 'academie', 'academy'
    ],
    'professionnel': [
      'professionnel', 'professional', 'expérience', 'experience',
      'compétence', 'competence', 'skill', 'expertise'
    ]
  };

  // Liste des indicateurs d'authenticité
  final List<String> authenticityIndicators = [
    'cachet', 'stamp', 'sceau', 'seal',
    'signature', 'signed', 'signé',
    'date', 'daté', 'dated',
    'n°', 'no.', 'numéro', 'number',
    'mention', 'marginalia'
  ];

  Future<void> _pickDocument() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);

    if (image != null) {
      setState(() {
        _documentImage = image;
        _isIdentityVerified = false;
        _aiFeedback = "";
        _extractedText = "";
        _confidenceScore = 0.0;
        _detectedKeywords = [];
      });
      _verifyDocumentWithRealHybridAI(image);
    }
  }

  Future<void> _verifyDocumentWithRealHybridAI(XFile imageFile) async {
    setState(() => _isVerifyingAI = true);
    String scannedText = "";

    try {
      if (kIsWeb) {
        scannedText = await _analyzeImageOnWeb(imageFile);
        if (scannedText.length < 50) {
          print("⚠️ Texte OCR.space insuffisant, essai avec Tesseract...");
          scannedText = await _analyzeImageWithTesseractWeb(imageFile);
        }
      } else {
        final inputImage = InputImage.fromFilePath(imageFile.path);
        final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
        final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
        scannedText = recognizedText.text;
        textRecognizer.close();
      }

      print("📝 Texte extrait: $scannedText");
      
      if (scannedText.isEmpty) {
        setState(() {
          _isVerifyingAI = false;
          _isIdentityVerified = false;
          _aiFeedback = "Aucun texte détecté dans le document";
          _confidenceScore = 0.0;
        });
        return;
      }

      String lowerText = scannedText.toLowerCase();
      List<String> foundKeywords = [];
      int totalMatchCount = 0;
      int keywordGroupsFound = 0;

      diplomaKeywords.forEach((group, keywords) {
        List<String> found = keywords.where((keyword) => lowerText.contains(keyword)).toList();
        if (found.isNotEmpty) {
          foundKeywords.addAll(found);
          keywordGroupsFound++;
        }
        totalMatchCount += found.length;
      });

      List<String> foundAuthIndicators = authenticityIndicators.where((indicator) => 
        lowerText.contains(indicator)
      ).toList();

      double confidence = 0.0;
      if (totalMatchCount >= 1) confidence += 10.0 * totalMatchCount.clamp(0, 3);
      confidence += 8.0 * keywordGroupsFound.clamp(0, 4);
      confidence += 5.0 * foundAuthIndicators.length.clamp(0, 4);
      
      int textLength = scannedText.length;
      if (textLength > 200) confidence += 15.0;
      else if (textLength > 100) confidence += 10.0;
      else if (textLength > 50) confidence += 5.0;
      
      bool hasDate = RegExp(r'\d{1,2}[/-]\d{1,2}[/-]\d{2,4}').hasMatch(scannedText);
      bool hasNumber = RegExp(r'\b\d{3,}\b').hasMatch(scannedText);
      if (hasDate) confidence += 5.0;
      if (hasNumber) confidence += 5.0;

      bool isAuthentic = confidence >= 50.0;
      
      setState(() {
        _isVerifyingAI = false;
        _isIdentityVerified = isAuthentic;
        _extractedText = scannedText;
        _detectedKeywords = foundKeywords;
        _confidenceScore = confidence;
        
        if (isAuthentic) {
          _aiFeedback = "Document authentifié avec ${confidence.toStringAsFixed(1)}% de confiance";
        } else if (foundKeywords.isEmpty) {
          _aiFeedback = "Aucun mot-clé de diplôme reconnu dans ce document";
        } else {
          _aiFeedback = "Document partiellement reconnu (${confidence.toStringAsFixed(1)}%)";
        }
      });

    } catch (e) {
      print("❌ Erreur AI: $e");
      setState(() {
        _isVerifyingAI = false;
        _isIdentityVerified = false;
        _aiFeedback = "Erreur lors de la vérification";
        _confidenceScore = 0.0;
      });
    }
  }

  Future<String> _analyzeImageOnWeb(XFile image) async {
    try {
      print("🌐 Tentative d'OCR via OCR.space...");
      Uint8List bytes = await image.readAsBytes();
      String base64Image = "data:image/jpeg;base64," + base64Encode(bytes);
      
      var url = Uri.parse('https://api.ocr.space/parse/image');
      
      var response = await http.post(
        url, 
        headers: {
          'apikey': 'K81255989388957',
        },
        body: {
          'base64Image': base64Image,
          'language': 'fre',
          'isOverlayRequired': 'false',
          'OCREngine': '2',
          'scale': 'true',
          'detectOrientation': 'true',
          'filetype': 'jpg',
        },
      );

      if (response.statusCode == 200) {
        var jsonResponse = jsonDecode(response.body);
        if (jsonResponse['IsErroredOnProcessing'] == true) {
          return "";
        }
        if (jsonResponse['ParsedResults'] != null && 
            jsonResponse['ParsedResults'].isNotEmpty &&
            jsonResponse['ParsedResults'][0]['ParsedText'] != null) {
          return jsonResponse['ParsedResults'][0]['ParsedText'];
        }
      }
    } catch (e) {
      print("❌ Exception OCR.space: $e");
    }
    return "";
  }

  Future<String> _analyzeImageWithTesseractWeb(XFile image) async {
    try {
      print("🌐 Tentative d'OCR via Tesseract...");
      Uint8List bytes = await image.readAsBytes();
      String base64Image = base64Encode(bytes);
      
      var url = Uri.parse('https://corsproxy.io/?https://api.ocr.space/parse/image');
      
      var response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'base64Image': 'data:image/jpeg;base64,' + base64Image,
          'apikey': 'helloworld',
          'language': 'fre',
          'isOverlayRequired': 'false',
          'OCREngine': '1',
        },
      );

      if (response.statusCode == 200) {
        var jsonResponse = jsonDecode(response.body);
        if (jsonResponse['ParsedResults'] != null && 
            jsonResponse['ParsedResults'].isNotEmpty) {
          return jsonResponse['ParsedResults'][0]['ParsedText'] ?? "";
        }
      }
    } catch (e) {
      print("❌ Exception Tesseract: $e");
    }
    return "";
  }

  Future<void> registerUser(String nom, String email, String password, String role, String wallet) async {
    if (selectedRole == 'Manufacturer' || selectedRole == 'Mechanic') {
      if (!_isIdentityVerified) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Vérification du diplôme requise avant l'inscription"),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
    }

    setState(() => isLoading = true);
    final api = HederaService();
    try {
      await api.register(email: email, password: password, role: role, wallet: wallet, name: nom);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Inscription réussie !"),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Erreur: ${e.toString()}"),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      api.dispose();
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    bool needsVerification = (selectedRole == 'Manufacturer' || selectedRole == 'Mechanic');
    bool needsWallet = (selectedRole == 'Seller');

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          "AutoLedger AI",
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        backgroundColor: Colors.blue[800],
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20),
          child: Container(
            constraints: BoxConstraints(maxWidth: 500),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header avec logo
                Container(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    children: [
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Colors.blue[600]!, Colors.blue[800]!],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.verified_user, color: Colors.white, size: 40),
                      ),
                      SizedBox(height: 12),
                      Text(
                        "Créer un compte",
                        style: GoogleFonts.poppins(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        "Rejoignez AutoLedger AI dès aujourd'hui",
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),

                if (kIsWeb) 
                  Container(
                    margin: EdgeInsets.only(bottom: 16),
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.green[50],
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.green[200]!),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.cloud_circle, color: Colors.green[700]),
                        SizedBox(width: 8),
                        Text(
                          "Mode Web - OCR en ligne",
                          style: GoogleFonts.poppins(
                            color: Colors.green[700],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                
                // Champs du formulaire
                _buildTextField(
                  controller: nomprenom,
                  label: "Nom complet",
                  icon: Icons.person,
                  hint: "Entrez votre nom complet",
                ),
                SizedBox(height: 14),
                
                _buildTextField(
                  controller: emailController,
                  label: "Email",
                  icon: Icons.email,
                  hint: "exemple@email.com",
                  keyboardType: TextInputType.emailAddress,
                ),
                SizedBox(height: 14),
                
                _buildTextField(
                  controller: passwordController,
                  label: "Mot de passe",
                  icon: Icons.lock,
                  hint: "Minimum 6 caractères",
                  obscureText: _obscurePassword,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off : Icons.visibility,
                      color: Colors.grey[500],
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                ),
                SizedBox(height: 14),
                
                // Rôle
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: DropdownButtonFormField<String>(
                    value: selectedRole,
                    items: const ["Manufacturer", "Seller", "Mechanic"]
                        .map((role) => DropdownMenuItem(
                          value: role,
                          child: Row(
                            children: [
                              Icon(
                                role == 'Manufacturer' ? Icons.factory :
                                role == 'Seller' ? Icons.storefront :
                                Icons.build,
                                color: Colors.blue[700],
                                size: 20,
                              ),
                              SizedBox(width: 10),
                              Text(role),
                            ],
                          ),
                        ))
                        .toList(),
                    onChanged: (value) {
                      setState(() {
                        selectedRole = value!;
                        _isIdentityVerified = false;
                        _documentImage = null;
                        _aiFeedback = "";
                        _extractedText = "";
                        _confidenceScore = 0.0;
                        _detectedKeywords = [];
                      });
                    },
                    decoration: InputDecoration(
                      labelText: "Rôle",
                      labelStyle: GoogleFonts.poppins(color: Colors.grey[600]),
                      prefixIcon: Icon(Icons.work, color: Colors.blue[700]),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
                SizedBox(height: 14),

                // Wallet (si Seller)
                if (needsWallet) ...[
                  _buildTextField(
                    controller: walletController,
                    label: "Adresse du portefeuille",
                    icon: Icons.account_balance_wallet,
                    hint: "0x...",
                  ),
                  SizedBox(height: 14),
                ],

                // Vérification du diplôme
                if (needsVerification) ...[
                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.blue[50]!, Colors.blue[100]!.withOpacity(0.3)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.blue[200]!),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.blue[100],
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.verified, color: Colors.blue[700]),
                            ),
                            SizedBox(width: 12),
                            Text(
                              "Vérification du diplôme",
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600,
                                fontSize: 16,
                                color: Colors.blue[900],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 12),
                        
                        if (_documentImage == null)
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _pickDocument,
                              icon: Icon(Icons.upload_file),
                              label: Text(
                                "Télécharger le diplôme",
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.blue[700],
                                side: BorderSide(color: Colors.blue[300]!),
                                padding: EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          )
                        else
                          Column(
                            children: [
                              if (_isVerifyingAI) ...[
                                Center(
                                  child: Column(
                                    children: [
                                      CircularProgressIndicator(color: Colors.blue[700]),
                                      SizedBox(height: 12),
                                      Text(
                                        "Analyse du document en cours...",
                                        style: GoogleFonts.poppins(
                                          color: Colors.grey[600],
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ] else ...[
                                Container(
                                  padding: EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: _isIdentityVerified ? Colors.green[50] : Colors.red[50],
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _isIdentityVerified ? Colors.green[300]! : Colors.red[300]!,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            _isIdentityVerified ? Icons.check_circle : Icons.error,
                                            color: _isIdentityVerified ? Colors.green[700] : Colors.red[700],
                                          ),
                                          SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              _aiFeedback,
                                              style: GoogleFonts.poppins(
                                                color: _isIdentityVerified ? Colors.green[800] : Colors.red[800],
                                                fontWeight: FontWeight.w500,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (_confidenceScore > 0) ...[
                                        SizedBox(height: 10),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(4),
                                          child: LinearProgressIndicator(
                                            value: _confidenceScore / 100,
                                            backgroundColor: Colors.grey[200],
                                            color: _confidenceScore >= 50 ? Colors.green : Colors.orange,
                                            minHeight: 6,
                                          ),
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          "Score de confiance: ${_confidenceScore.toStringAsFixed(1)}%",
                                          style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            color: Colors.grey[600],
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                      if (_detectedKeywords.isNotEmpty) ...[
                                        SizedBox(height: 8),
                                        Text(
                                          "Mots-clés reconnus: ${_detectedKeywords.take(3).join(', ')}${_detectedKeywords.length > 3 ? '...' : ''}",
                                          style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _pickDocument,
                                      icon: Icon(Icons.refresh, size: 18),
                                      label: Text(
                                        "Changer",
                                        style: GoogleFonts.poppins(
                                          color: Colors.blue[700],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      ),
                                    ),
                                    if (!_isIdentityVerified)
                                      TextButton.icon(
                                        onPressed: () {
                                          if (_documentImage != null) {
                                            _verifyDocumentWithRealHybridAI(_documentImage!);
                                          }
                                        },
                                        icon: Icon(Icons.replay, size: 18),
                                        label: Text(
                                          "Réessayer",
                                          style: GoogleFonts.poppins(
                                            color: Colors.blue[700],
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16),
                ],

                // Bouton d'inscription
                ElevatedButton(
                  onPressed: (isLoading || (needsVerification && !_isIdentityVerified))
                      ? null
                      : () {
                          registerUser(
                            nomprenom.text,
                            emailController.text,
                            passwordController.text,
                            selectedRole,
                            needsWallet ? walletController.text : "",
                          );
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: (needsVerification && !_isIdentityVerified) 
                        ? Colors.grey[400] 
                        : Colors.blue[700],
                    minimumSize: Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  child: isLoading
                      ? SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              "S'inscrire",
                              style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (needsVerification && _isIdentityVerified) ...[
                              SizedBox(width: 10),
                              Icon(Icons.verified, color: Colors.white, size: 20),
                            ],
                          ],
                        ),
                ),
                
                if (needsVerification && !_isIdentityVerified && _documentImage != null && !_isVerifyingAI) ...[
                  SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange[50],
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.orange[200]!),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning, color: Colors.orange[700], size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            "La vérification du diplôme est requise pour continuer",
                            style: GoogleFonts.poppins(
                              color: Colors.orange[800],
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                
                SizedBox(height: 20),
                
                // Lien vers login
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      "Déjà un compte ?",
                      style: GoogleFonts.poppins(
                        color: Colors.grey[600],
                        fontSize: 14,
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        "Se connecter",
                        style: GoogleFonts.poppins(
                          color: Colors.blue[700],
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    bool obscureText = false,
    TextInputType? keyboardType,
    Widget? suffixIcon,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        keyboardType: keyboardType,
        style: GoogleFonts.poppins(
          fontSize: 15,
          color: Colors.black87,
        ),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: GoogleFonts.poppins(
            color: Colors.grey[600],
            fontSize: 14,
          ),
          hintText: hint,
          hintStyle: GoogleFonts.poppins(
            color: Colors.grey[400],
            fontSize: 14,
          ),
          prefixIcon: Icon(icon, color: Colors.blue[700]),
          suffixIcon: suffixIcon,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        ),
      ),
    );
  }
}