import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Client HTTP vers le backend Hedera (`backend/`).
///
/// ⚠️ SÉCURITÉ — Ce fichier ne contient et ne doit JAMAIS contenir :
///   - de clé privée Hedera ;
///   - de seed / mnemonic ;
///   - de logique de signature.
///
/// Toute opération sensible (signature, transfert) est exécutée par le backend
/// Node.js qui détient les secrets dans `backend/.env`.
///
/// Configuration au build :
///   flutter run \
///     --dart-define=HEDERA_API_URL=http://127.0.0.1:4000 \
///     --dart-define=HEDERA_API_KEY=optionnel
class HederaConfig {
  static const String baseUrl = String.fromEnvironment(
    'HEDERA_API_URL',
    defaultValue: 'http://127.0.0.1:4000',
  );

  /// Clé d'API *applicative* (pas une clé de signature). Peut rester vide en local.
  static const String apiKey = String.fromEnvironment(
    'HEDERA_API_KEY',
    defaultValue: '',
  );
}

class HederaApiException implements Exception {
  final String message;
  final int? statusCode;

  HederaApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class HederaNetworkInfo {
  final String key;
  final String label;
  final String mirrorNode;
  final String hashscan;
  final String portal;

  const HederaNetworkInfo({
    required this.key,
    required this.label,
    required this.mirrorNode,
    required this.hashscan,
    required this.portal,
  });

  factory HederaNetworkInfo.fromJson(Map<String, dynamic> json) {
    return HederaNetworkInfo(
      key: (json['key'] ?? 'testnet').toString(),
      label: (json['label'] ?? 'Hedera Testnet').toString(),
      mirrorNode: (json['mirrorNode'] ?? '').toString(),
      hashscan: (json['hashscan'] ?? '').toString(),
      portal: (json['portal'] ?? 'https://portal.hedera.com').toString(),
    );
  }
}

class HederaStatus {
  final bool configured;
  final bool ok;
  final HederaNetworkInfo network;
  final String? operatorId;
  final double? balanceHbar;
  final bool mirrorNodeReachable;
  final String? hashscanAccountUrl;
  final String? reason;
  final String? message;
  final DateTime? checkedAt;

  const HederaStatus({
    required this.configured,
    required this.ok,
    required this.network,
    this.operatorId,
    this.balanceHbar,
    this.mirrorNodeReachable = false,
    this.hashscanAccountUrl,
    this.reason,
    this.message,
    this.checkedAt,
  });

  factory HederaStatus.fromJson(Map<String, dynamic> json) {
    final mirror = json['mirrorNode'];
    return HederaStatus(
      configured: json['configured'] == true,
      ok: json['ok'] == true,
      network: HederaNetworkInfo.fromJson(
        (json['network'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      operatorId: json['operatorId']?.toString(),
      balanceHbar: (json['balanceHbar'] as num?)?.toDouble(),
      mirrorNodeReachable:
          mirror is Map && mirror['reachable'] == true,
      hashscanAccountUrl: json['hashscanAccountUrl']?.toString(),
      reason: json['reason']?.toString(),
      message: json['message']?.toString(),
      checkedAt: DateTime.tryParse(json['checkedAt']?.toString() ?? ''),
    );
  }
}

class HederaAccountInfo {
  final String accountId;
  final double? balanceHbar;
  final String? evmAddress;
  final bool isDeleted;
  final String? hashscanUrl;

  const HederaAccountInfo({
    required this.accountId,
    this.balanceHbar,
    this.evmAddress,
    this.isDeleted = false,
    this.hashscanUrl,
  });

  factory HederaAccountInfo.fromJson(Map<String, dynamic> json) {
    return HederaAccountInfo(
      accountId: (json['accountId'] ?? '').toString(),
      balanceHbar: (json['balanceHbar'] as num?)?.toDouble(),
      evmAddress: json['evmAddress']?.toString(),
      isDeleted: json['isDeleted'] == true,
      hashscanUrl: json['hashscanUrl']?.toString(),
    );
  }
}

class HederaHealth {
  final bool ok;
  final bool hederaOk;
  final bool hederaConfigured;
  final String service;
  final int uptimeSeconds;

  const HederaHealth({
    required this.ok,
    required this.hederaOk,
    required this.hederaConfigured,
    required this.service,
    required this.uptimeSeconds,
  });

  factory HederaHealth.fromJson(Map<String, dynamic> json) {
    final hedera = json['hedera'];
    return HederaHealth(
      ok: json['ok'] == true,
      hederaOk: hedera is Map && hedera['ok'] == true,
      hederaConfigured: hedera is Map && hedera['configured'] == true,
      service: (json['service'] ?? '').toString(),
      uptimeSeconds: (json['uptimeSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}

class HederaService {
  final String baseUrl;
  final String apiKey;
  final http.Client _client;
  final Duration timeout;

  HederaService({
    String? baseUrl,
    String? apiKey,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  })  : baseUrl = (baseUrl ?? HederaConfig.baseUrl).replaceAll(RegExp(r'/+$'), ''),
        apiKey = apiKey ?? HederaConfig.apiKey,
        _client = client ?? http.Client();

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (apiKey.isNotEmpty) 'X-API-Key': apiKey,
      };

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      final http.Response response;
      final headers = {..._headers, 'Content-Type': 'application/json'};
      if (method == 'POST') {
        response = await _client
            .post(_uri(path), headers: headers, body: jsonEncode(body ?? <String, dynamic>{}))
            .timeout(timeout);
      } else if (method == 'DELETE') {
        response = await _client.delete(_uri(path), headers: headers).timeout(timeout);
      } else {
        response = await _client.get(_uri(path), headers: _headers).timeout(timeout);
      }
      return _decode(response);
    } on TimeoutException {
      throw HederaApiException(
        'Le backend Hedera ne répond pas ($baseUrl). Vérifiez qu\'il est démarré.',
      );
    } on http.ClientException catch (e) {
      throw HederaApiException('Backend Hedera injoignable : ${e.message}');
    }
  }

  Future<Map<String, dynamic>> _get(String path) => _request('GET', path);

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      _request('POST', path, body);

  Future<Map<String, dynamic>> _delete(String path) => _request('DELETE', path);

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw HederaApiException(
        'Réponse backend illisible (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode >= 400 || body['ok'] == false) {
      throw HederaApiException(
        (body['message'] ?? 'Erreur backend Hedera (HTTP ${response.statusCode}).').toString(),
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  /// État de santé du backend lui-même (endpoint public /api/health).
  Future<HederaHealth> fetchHealth() async {
    final body = await _get('/api/health');
    return HederaHealth.fromJson(body);
  }

  /// Retente le traitement Hedera d'une vente (POST /api/sales/:saleId/retry).
  Future<void> retrySale(String saleId) async {
    await _post('/api/sales/$saleId/retry', <String, dynamic>{});
  }

  /// Vérifie que le backend est joignable (endpoint public).
  Future<bool> ping() async {
    try {
      final body = await _get('/api/health');
      return body['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// État de la connexion Hedera (compte opérateur, solde, miroir).
  Future<HederaStatus> fetchStatus() async {
    final body = await _get('/api/hedera/status');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    if (data == null) {
      throw HederaApiException('Réponse de statut Hedera invalide.');
    }
    return HederaStatus.fromJson(data);
  }

  /// Informations publiques d'un compte Hedera (`0.0.x`).
  Future<HederaAccountInfo> fetchAccount(String accountId) async {
    final body = await _get('/api/hedera/account/${Uri.encodeComponent(accountId)}');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    if (data == null) {
      throw HederaApiException('Réponse de compte Hedera invalide.');
    }
    return HederaAccountInfo.fromJson(data);
  }

  /// Solde + transactions d'un portefeuille public (compte `0.0.x` ou adresse EVM `0x...`).
  Future<Map<String, dynamic>> fetchWalletOverview(String address, {int limit = 25}) async {
    final body = await _get(
      '/api/hedera/wallet/${Uri.encodeComponent(address)}?limit=$limit',
    );
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  /// Ventes détectées par le relayer.
  Future<List<Map<String, dynamic>>> fetchSales({int limit = 50, int offset = 0}) async {
    final query = 'limit=$limit&offset=$offset';
    final body = await _get('/api/sales?$query');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    final sales = (data?['sales'] as List?)?.cast<Map<String, dynamic>>().toList() ?? <Map<String, dynamic>>[];
    return sales;
  }

  /// Statistiques du relayer.
  Future<Map<String, dynamic>?> fetchStats() async {
    final body = await _get('/api/stats');
    return (body['data'] as Map?)?.cast<String, dynamic>();
  }

  // --- Auth (backend, remplace Auth contract Ganache) ---

  Future<Map<String, dynamic>> login({required String email, required String password, required String role}) async {
    final body = await _post('/api/auth/login', {'email': email, 'password': password, 'role': role});
    return (body['data'] as Map?)?.cast<String, dynamic>()['user'] as Map<String, dynamic>? ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>> register({required String email, required String password, required String role, String wallet = '', String name = ''}) async {
    final body = await _post('/api/auth/register', {'email': email, 'password': password, 'role': role, 'wallet': wallet, 'name': name});
    return (body['data'] as Map?)?.cast<String, dynamic>()['user'] as Map<String, dynamic>? ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>?> fetchUser(String email) async {
    final body = await _get('/api/auth/user/${Uri.encodeComponent(email)}');
    return (body['data'] as Map?)?.cast<String, dynamic>()['user'] as Map<String, dynamic>?;
  }

  // --- Cars / Ads (backend store, remplace Ganache) ---

  Future<List<Map<String, dynamic>>> fetchCars() async {
    final body = await _get('/api/cars');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    return (data?['cars'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
  }

  Future<Map<String, dynamic>?> fetchCar(String vin) async {
    final body = await _get('/api/cars/${Uri.encodeComponent(vin)}');
    return (body['data'] as Map?)?.cast<String, dynamic>()['car'] as Map<String, dynamic>?;
  }

  Future<Map<String, dynamic>> upsertCar(Map<String, dynamic> car) async {
    final body = await _post('/api/cars', car);
    return (body['data'] as Map?)?.cast<String, dynamic>()['car'] as Map<String, dynamic>? ?? car;
  }

  Future<List<Map<String, dynamic>>> fetchAds({bool activeOnly = true}) async {
    final body = await _get('/api/ads?active=${activeOnly ? 'true' : 'false'}');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    return (data?['ads'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
  }

  Future<Map<String, dynamic>?> fetchAd(String vin) async {
    final body = await _get('/api/ads/${Uri.encodeComponent(vin)}');
    return (body['data'] as Map?)?.cast<String, dynamic>()['ad'] as Map<String, dynamic>?;
  }

  Future<Map<String, dynamic>> postAd(Map<String, dynamic> ad) async {
    final body = await _post('/api/ads', ad);
    return (body['data'] as Map?)?.cast<String, dynamic>()['ad'] as Map<String, dynamic>? ?? ad;
  }

  Future<void> removeAd(String vin) async {
    await _delete('/api/ads/${Uri.encodeComponent(vin)}');
  }

  Future<Map<String, dynamic>> buyAd(String vin, {int? price, String? buyerEmail}) async {
    final body = await _post('/api/ads/${Uri.encodeComponent(vin)}/buy', {
      if (price != null) 'price': price,
      if (buyerEmail != null) 'buyerEmail': buyerEmail,
    });
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  Future<List<Map<String, dynamic>>> fetchServices(String vin) async {
    final body = await _get('/api/cars/${Uri.encodeComponent(vin)}/services');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    return (data?['services'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
  }

  Future<Map<String, dynamic>> addService(String vin, Map<String, dynamic> service) async {
    final body = await _post('/api/cars/${Uri.encodeComponent(vin)}/services', service);
    return (body['data'] as Map?)?.cast<String, dynamic>()['service'] as Map<String, dynamic>? ?? service;
  }

  // --- HTS (Hedera Token Service) : NFT unique par voiture ---

  Future<Map<String, dynamic>> fetchHtsStatus() async {
    final body = await _get('/api/hts/status');
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  /// Frappe le NFT d'une voiture (ENABLE_HTS_API=true côté backend).
  Future<Map<String, dynamic>> mintCarNft({
    required String vin,
    String? brand,
    String? model,
  }) async {
    final body = await _post('/api/hts/mint', {
      'vin': vin,
      if (brand != null && brand.isNotEmpty) 'brand': brand,
      if (model != null && model.isNotEmpty) 'model': model,
    });
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>?> fetchCarNft(String vin) async {
    final body = await _get('/api/hts/nft/${Uri.encodeComponent(vin)}');
    return (body['data'] as Map?)?.cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> fetchAccountNfts(String accountId) async {
    final body = await _get('/api/hts/account/${Uri.encodeComponent(accountId)}/nfts');
    final data = (body['data'] as Map?)?.cast<String, dynamic>();
    return (data?['nfts'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
  }

  /// Transfere le NFT d'une voiture (ENABLE_HTS_API=true côté backend).
  Future<Map<String, dynamic>> transferCarNft({
    String? vin,
    required String sender,
    required String receiver,
    String? tokenId,
    int? serial,
  }) async {
    final body = await _post('/api/hts/transfer', {
      if (vin != null && vin.isNotEmpty) 'vin': vin,
      if (tokenId != null) 'tokenId': tokenId,
      if (serial != null) 'serial': serial,
      'sender': sender,
      'receiver': receiver,
    });
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  // --- Paiements HBAR (achat d'un vehicule) ---

  /// Paye un vehicule en HBAR (ENABLE_TRANSFER_API=true côté backend).
  Future<Map<String, dynamic>> payCar({
    required String vin,
    required double amountHbar,
    String? seller,
    String? buyer,
    String? toAccountId,
    String? memo,
  }) async {
    final body = await _post('/api/payments', {
      'vin': vin,
      'amountHbar': amountHbar,
      if (seller != null && seller.isNotEmpty) 'seller': seller,
      if (buyer != null && buyer.isNotEmpty) 'buyer': buyer,
      if (toAccountId != null && toAccountId.isNotEmpty) 'toAccountId': toAccountId,
      if (memo != null && memo.isNotEmpty) 'memo': memo,
    });
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  Future<List<Map<String, dynamic>>> fetchPayments({
    int limit = 50,
    int offset = 0,
    String? status,
    String? vin,
  }) async {
    final data = await fetchPaymentsData(limit: limit, offset: offset, status: status, vin: vin);
    return (data['payments'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
  }

  /// Liste complete : { payments, counts, transferApiEnabled }.
  Future<Map<String, dynamic>> fetchPaymentsData({
    int limit = 50,
    int offset = 0,
    String? status,
    String? vin,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (status != null && status.isNotEmpty) 'status': status,
      if (vin != null && vin.isNotEmpty) 'vin': vin,
    };
    final body = await _get('/api/payments?${Uri(queryParameters: query).query}');
    return (body['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>?> fetchPayment(String paymentId) async {
    final body = await _get('/api/payments/${Uri.encodeComponent(paymentId)}');
    return (body['data'] as Map?)?.cast<String, dynamic>();
  }

  void dispose() => _client.close();
}
