import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'hedera_service.dart';

/// Écran minimal d'intégration Hedera Testnet.
///
/// Il ne fait qu'afficher l'état renvoyé par le backend : aucune clé privée,
/// aucune signature, aucun transfert. Le tableau de bord complet des ventes
/// arrivera à l'étape 5 de la mission.
class HederaStatusPage extends StatefulWidget {
  const HederaStatusPage({super.key});

  @override
  State<HederaStatusPage> createState() => _HederaStatusPageState();
}

class _HederaStatusPageState extends State<HederaStatusPage> {
  final HederaService _service = HederaService();

  HederaStatus? _status;
  HederaHealth? _health;
  String? _error;
  bool _loading = true;

  final TextEditingController _accountController = TextEditingController();
  HederaAccountInfo? _accountInfo;
  bool _isLookingUp = false;
  List<Map<String, dynamic>> _sales = <Map<String, dynamic>>[];
  Map<String, dynamic>? _stats;
  Map<String, dynamic>? _hts;
  List<Map<String, dynamic>> _payments = <Map<String, dynamic>>[];
  Map<String, dynamic>? _paymentCounts;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _accountController.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _lookupAccount() async {
    final id = _accountController.text.trim();
    if (id.isEmpty) return;

    setState(() => _isLookingUp = true);
    try {
      final info = await _service.fetchAccount(id);
      if (!mounted) return;
      setState(() {
        _accountInfo = info;
        _isLookingUp = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Compte ${info.accountId} : ${_formatHbar(info.balanceHbar ?? 0)} HBAR',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    } on HederaApiException catch (e) {
      if (!mounted) return;
      setState(() => _isLookingUp = false);
      _showErrorSnack(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLookingUp = false);
      _showErrorSnack('Erreur lors de la lecture du compte : $e');
    }
  }

  void _showErrorSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _service.fetchStatus();
      final health = await _service.fetchHealth();
      List<Map<String, dynamic>> sales = <Map<String, dynamic>>[];
      Map<String, dynamic>? stats;
      Map<String, dynamic>? hts;
      List<Map<String, dynamic>> payments = <Map<String, dynamic>>[];
      Map<String, dynamic>? paymentCounts;
      try {
        sales = await _service.fetchSales();
      } catch (_) {}
      try {
        stats = await _service.fetchStats();
      } catch (_) {}
      try {
        hts = await _service.fetchHtsStatus();
      } catch (_) {}
      try {
        final payData = await _service.fetchPaymentsData(limit: 10);
        payments = (payData['payments'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
        paymentCounts = (payData['counts'] as Map?)?.cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _status = status;
        _health = health;
        _sales = sales;
        _stats = stats;
        _hts = hts;
        _payments = payments;
        _paymentCounts = paymentCounts;
        _loading = false;
      });
    } on HederaApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erreur inattendue : $e';
        _loading = false;
      });
    }
  }

  Future<void> _copy(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copié'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          'Hedera Testnet',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            tooltip: 'Rafraîchir',
            icon: Icon(Icons.refresh, color: Colors.blue[700]),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _buildBackendCard(),
            _buildAccountCard(),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _buildErrorCard()
            else if (_status != null) ...[
              _buildConnectionCard(_status!),
              const SizedBox(height: 16),
              _buildNetworkCard(_status!),
              _buildRelayerCard(),
              const SizedBox(height: 16),
              _buildHtsCard(),
              const SizedBox(height: 16),
              _buildPaymentsCard(),
              const SizedBox(height: 16),
              if (!_status!.configured) ...[
                const SizedBox(height: 16),
                _buildSetupCard(),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBackendCard() {
    final healthy = _health?.ok ?? _status?.ok ?? false;
    final healthColor = healthy ? Colors.green : Colors.red;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.dns_outlined, color: Colors.blue[700]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Backend relais',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.grey[600],
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      _service.baseUrl,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copier l\'URL',
                icon: Icon(Icons.copy, size: 18, color: Colors.grey[600]),
                onPressed: () => _copy(_service.baseUrl, 'URL backend'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: healthColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _health != null
                      ? (_health!.ok ? 'Backend en ligne' : 'Backend hors ligne')
                      : 'Santé backend : ...',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: healthColor[800],
                  ),
                ),
              ),
              if (_health != null && _health!.hederaConfigured)
                Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Text(
                    'Hedera ${_health!.hederaOk ? 'connecté' : 'non joignable'}',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.purple.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.account_balance_wallet, color: Colors.purple),
              ),
              const SizedBox(width: 12),
              Text(
                'Compte Hedera',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _accountController,
                  enabled: !_isLookingUp,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: "Identifiant (0.0.xxxxx)",
                    labelStyle: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: Colors.grey[50],
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _isLookingUp ? null : _lookupAccount,
                icon: _isLookingUp
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 18),
                label: const Text('Vérifier'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.purple,
                  minimumSize: const Size(110, 40),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_accountInfo != null) _buildAccountResult(_accountInfo!),
        ],
      ),
    );
  }

  Widget _buildAccountResult(HederaAccountInfo info) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.accountId,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          _row('Solde', '${_formatHbar(info.balanceHbar ?? 0)} HBAR'),
          _row('Adresse EVM', info.evmAddress ?? '—'),
          if (info.hashscanUrl != null) ...[
            const SizedBox(height: 6),
            _linkRow(
              icon: Icons.travel_explore,
              label: 'Voir le compte sur HashScan',
              value: info.hashscanUrl!,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConnectionCard(HederaStatus status) {
    final connected = status.ok;
    final color = connected
        ? Colors.green
        : status.configured
            ? Colors.orange
            : Colors.red;
    final label = connected
        ? 'Connecté'
        : status.configured
            ? 'Erreur de connexion'
            : 'Non configuré';

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  color: color[800],
                ),
              ),
              const Spacer(),
              if (status.checkedAt != null)
                Text(
                  _formatTime(status.checkedAt!),
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey[500],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _row('Réseau', status.network.label),
          _row('Compte opérateur', status.operatorId ?? '—'),
          _row(
            'Solde opérateur',
            status.balanceHbar != null
                ? '${_formatHbar(status.balanceHbar!)} HBAR'
                : '—',
          ),
          _row(
            'Nœud miroir',
            status.mirrorNodeReachable ? 'Joignable' : 'Injoignable',
          ),
          if (status.message != null && !connected) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                status.message!,
                style: GoogleFonts.poppins(fontSize: 12, color: color[900]),
              ),
            ),
          ],
          if (status.hashscanAccountUrl != null) ...[
            const SizedBox(height: 12),
            _linkRow(
              icon: Icons.open_in_new,
              label: 'Voir le compte sur HashScan',
              value: status.hashscanAccountUrl!,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNetworkCard(HederaStatus status) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Configuration réseau',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          _row('Réseau', status.network.key),
          _linkRow(
            icon: Icons.link,
            label: 'Nœud miroir',
            value: status.network.mirrorNode,
          ),
          _linkRow(
            icon: Icons.travel_explore,
            label: 'Explorateur',
            value: status.network.hashscan,
          ),
          const SizedBox(height: 8),
          Text(
            'Les clés privées restent exclusivement dans backend/.env. '
            'Cette application ne signe aucune transaction Hedera.',
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: Colors.grey[600],
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRelayerCard() {
    final stats = _stats;
    final sales = _sales;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Relayer — Ventes détectées',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          if (stats != null) ...[
            _row('Ventes détectées', '${stats['salesDetected'] ?? 0}'),
            _row('Ventes confirmées', '${stats['salesConfirmed'] ?? 0}'),
            _row('Ventes en échec', '${stats['salesFailed'] ?? 0}'),
            _row('En attente', '${stats['salesPending'] ?? 0}'),
            _row('Événements traités', '${stats['eventsProcessed'] ?? 0}'),
            const SizedBox(height: 8),
          ],
          if (sales.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Aucune vente détectée pour le moment.',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
            )
          else
            ...sales.map((s) => _buildSaleCard(s)),
        ],
      ),
    );
  }

  Widget _buildHtsCard() {
    final hts = _hts;
    final configured = hts?['configured'] == true;
    final writeEnabled = hts?['writeApiEnabled'] == true;
    final collection = hts?['collection'];
    final hashscanUrl = hts?['hashscanUrl']?.toString();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.token_outlined, color: Colors.purple[700], size: 18),
              const SizedBox(width: 8),
              Text(
                'HTS — NFT véhicule',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const Spacer(),
              _statusChip(configured ? 'CONFIGURÉ' : 'NON CONFIGURÉ', configured ? Colors.green : Colors.orange),
            ],
          ),
          const SizedBox(height: 12),
          _row('Collection (HTS_TOKEN_ID)', hts?['tokenId']?.toString() ?? '—'),
          _row('Auto-mint', hts?['autoMint'] == true ? 'activé' : 'désactivé'),
          _row('Écritures (ENABLE_HTS_API)', writeEnabled ? 'autorisées' : 'désactivées'),
          if (collection is Map && collection['name'] != null) ...[
            _row('Nom', '${collection['name']} (${collection['symbol'] ?? ''})'),
            _row('Supply', '${collection['totalSupply'] ?? '—'}'),
            _row('Trésor', '${collection['treasury'] ?? '—'}'),
          ],
          if (collection is Map && collection['error'] != null)
            _row('Lecture', '${collection['error']}'),
          if (hashscanUrl != null && hashscanUrl.isNotEmpty)
            _linkRow(
              icon: Icons.travel_explore,
              label: 'Voir la collection sur HashScan',
              value: hashscanUrl,
            ),
          if (!configured)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Créez la collection : npm run setup:hts -- --create',
                style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaymentsCard() {
    final counts = _paymentCounts;
    final payments = _payments;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.payments_outlined, color: Colors.green[700], size: 18),
              const SizedBox(width: 8),
              Text(
                'Paiements HBAR',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const Spacer(),
              _statusChip(
                payments.isEmpty && (counts == null || counts.values.every((v) => v == 0))
                    ? 'AUCUN'
                    : '${counts?['CONFIRMED'] ?? 0} OK',
                Colors.green,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (counts != null) ...[
            _row('Confirmés', '${counts['CONFIRMED'] ?? 0}'),
            _row('En attente', '${counts['PENDING'] ?? 0}'),
            _row('Échecs', '${counts['FAILED'] ?? 0}'),
            const SizedBox(height: 8),
          ],
          if (payments.isEmpty)
            Text(
              'Aucun paiement enregistré pour le moment.',
              style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[600]),
            )
          else
            ...payments.map(_buildPaymentRow),
        ],
      ),
    );
  }

  Widget _buildPaymentRow(Map<String, dynamic> payment) {
    final status = payment['status']?.toString() ?? '';
    final color = status == 'CONFIRMED'
        ? Colors.green
        : (status == 'FAILED' ? Colors.red : Colors.orange);
    final hashscanUrl = payment['hashscanUrl']?.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                status == 'CONFIRMED'
                    ? Icons.check_circle
                    : (status == 'FAILED' ? Icons.error : Icons.hourglass_empty),
                color: color,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  payment['vin']?.toString() ?? '',
                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${payment['amountHbar'] ?? 0} HBAR',
                style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _row('Destinataire', payment['toAccountId']?.toString() ?? '—'),
          if (payment['transactionId'] != null)
            _row('Tx Hedera', payment['transactionId'].toString()),
          if (hashscanUrl != null && hashscanUrl.isNotEmpty)
            _linkRow(
              icon: Icons.travel_explore,
              label: 'Voir la transaction sur HashScan',
              value: hashscanUrl,
            ),
        ],
      ),
    );
  }

  Widget _statusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildSaleCard(Map<String, dynamic> sale) {
    final status = sale['status']?.toString() ?? '';
    final color =
        status == 'CONFIRMED'
            ? Colors.green
            : (status == 'FAILED' ? Colors.red : Colors.orange);
    final chain = sale['chain'];
    final chainTxHash =
        chain is Map ? chain['txHash']?.toString() ?? '' : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                status == 'CONFIRMED'
                    ? Icons.check_circle
                    : (status == 'FAILED' ? Icons.error : Icons.hourglass_empty),
                color: color,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  sale['saleId']?.toString() ?? '',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          _row('Véhicule (VIN)', sale['vin']?.toString() ?? ''),
          _row('Vendeur', sale['seller']?.toString() ?? ''),
          _row('Acheteur', sale['buyer']?.toString() ?? ''),
          _row('Prix (DT)', '${sale['price'] ?? 0}'),
          _row('Montant HBAR', '${sale['amountHbar'] ?? 0}'),
          _row('Tx source', chainTxHash),
        ],
      ),
    );
  }

  Widget _buildSetupCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, color: Colors.orange[800], size: 20),
              const SizedBox(width: 8),
              Text(
                'Activer Hedera Testnet',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '1. Créez un compte gratuit sur portal.hedera.com\n'
            '2. Copiez backend/.env.example vers backend/.env\n'
            '3. Renseignez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY\n'
            '4. Lancez : npm start (dans backend/)\n'
            '5. Rafraîchissez cet écran',
            style: GoogleFonts.poppins(
              fontSize: 12,
              height: 1.6,
              color: Colors.grey[700],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _copy(
              'https://portal.hedera.com',
              'Lien du portail Hedera',
            ),
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copier le lien du portail'),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return _card(
      child: Column(
        children: [
          Icon(Icons.cloud_off, size: 48, color: Colors.red[300]),
          const SizedBox(height: 12),
          Text(
            'Backend injoignable',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? '',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[600]),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: Colors.grey[600],
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.grey[850],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: Colors.blue[600]),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey[600],
                  ),
                ),
                SelectableText(
                  value,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.blue[700],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.copy, size: 14, color: Colors.grey[500]),
            onPressed: () => _copy(value, label),
          ),
        ],
      ),
    );
  }

  String _formatHbar(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(4);
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')}';
  }
}
