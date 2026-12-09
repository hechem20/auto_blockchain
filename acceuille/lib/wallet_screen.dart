import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'hedera_service.dart';

/// Portefeuille public Hedera : saisie d'un compte `0.0.x` ou d'une adresse
/// EVM `0x...`, affichage du solde HBAR et des transactions recentes.
class WalletScreen extends StatefulWidget {
  final String? initialAddress;

  const WalletScreen({super.key, this.initialAddress});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final HederaService _service = HederaService();
  final TextEditingController _addressController = TextEditingController();

  Map<String, dynamic>? _wallet;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = (widget.initialAddress ?? '').trim();
    if (initial.isNotEmpty) {
      _addressController.text = initial;
      _load(initial);
    }
  }

  @override
  void dispose() {
    _addressController.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _load([String? rawAddress]) async {
    final address = (rawAddress ?? _addressController.text).trim();
    if (address.isEmpty) {
      setState(() {
        _error = 'Saisissez un compte Hedera (0.0.x) ou une adresse EVM (0x...).';
        _wallet = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final wallet = await _service.fetchWalletOverview(address);
      if (!mounted) return;
      setState(() {
        _wallet = wallet;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is HederaApiException ? e.message : e.toString();
        _wallet = null;
        _loading = false;
      });
    }
  }

  Future<void> _copy(String value, String label) async {
    if (value.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    messenger.showSnackBar(
      SnackBar(
        content: Text('$label copié'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatHbar(dynamic value) {
    final number = (value as num?)?.toDouble() ?? 0;
    final text = number.toStringAsFixed(4);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  String _formatDate(dynamic timestamp) {
    final ms = (timestamp as num?)?.toInt() ?? 0;
    if (ms <= 0) return '—';
    final date = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          'My Wallet',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            tooltip: 'Rafraîchir',
            icon: Icon(Icons.refresh, color: Colors.blue[700]),
            onPressed: _loading || _wallet == null ? null : _load,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _buildSearchCard(),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _buildError()
            else if (_wallet != null) ...[
              _buildBalanceCard(_wallet!),
              const SizedBox(height: 20),
              _buildTransactionsHeader(_wallet!),
              const SizedBox(height: 10),
              _buildTransactions(_wallet!),
            ] else
              _buildEmpty(),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchCard() {
    return Container(
      padding: const EdgeInsets.all(14),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Consulter un portefeuille',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'Compte Hedera (0.0.x) ou adresse EVM (0x...).',
            style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600]),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addressController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => _load(value),
                  decoration: InputDecoration(
                    hintText: '0.0.1234567 ou 0x...',
                    prefixIcon: const Icon(Icons.account_balance_wallet_outlined),
                    filled: true,
                    fillColor: Colors.grey[50],
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _loading ? null : () => _load(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue[700],
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Icon(Icons.search),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBalanceCard(Map<String, dynamic> wallet) {
    final accountId = (wallet['accountId'] ?? '').toString();
    final evmAddress = (wallet['evmAddress'] ?? '').toString();
    final hashscanUrl = (wallet['hashscanUrl'] ?? '').toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.blue[700]!, Colors.blue[900]!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet, color: Colors.white70, size: 20),
              const SizedBox(width: 8),
              Text(
                'Solde disponible',
                style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${_formatHbar(wallet['balanceHbar'])} HBAR',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          _addressRow('Compte', accountId, 'Compte'),
          if (evmAddress.isNotEmpty) ...[
            const SizedBox(height: 6),
            _addressRow('EVM', evmAddress, 'Adresse EVM'),
          ],
          if (hashscanUrl.isNotEmpty) ...[
            const SizedBox(height: 6),
            _addressRow('HashScan', hashscanUrl, 'Lien HashScan'),
          ],
        ],
      ),
    );
  }

  Widget _addressRow(String label, String value, String copyLabel) {
    return InkWell(
      onTap: value.isEmpty ? null : () => _copy(value, copyLabel),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: GoogleFonts.poppins(color: Colors.white60, fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
          ),
          if (value.isNotEmpty)
            const Icon(Icons.copy, size: 14, color: Colors.white60),
        ],
      ),
    );
  }

  Widget _buildTransactionsHeader(Map<String, dynamic> wallet) {
    final transactions = wallet['transactions'];
    final count = transactions is List ? transactions.length : 0;
    final error = (wallet['transactionsError'] ?? '').toString();

    return Row(
      children: [
        Icon(Icons.receipt_long, color: Colors.blue[900], size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Transactions${count > 0 ? ' ($count)' : ''}',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.blue[900],
            ),
          ),
        ),
        if (error.isNotEmpty)
          Tooltip(
            message: error,
            child: Icon(Icons.info_outline, size: 18, color: Colors.orange[700]),
          ),
      ],
    );
  }

  Widget _buildTransactions(Map<String, dynamic> wallet) {
    final raw = wallet['transactions'];
    final transactions = raw is List ? raw.whereType<Map>() : const <Map>[];

    if (transactions.isEmpty) {
      final error = (wallet['transactionsError'] ?? '').toString();
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(Icons.receipt_long_outlined, size: 40, color: Colors.grey[400]),
            const SizedBox(height: 8),
            Text(
              error.isEmpty
                  ? 'Aucune transaction pour ce portefeuille.'
                  : 'Historique indisponible : $error',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    return Column(
      children: transactions.map((tx) {
        final map = tx.cast<String, dynamic>();
        final result = (map['result'] ?? '').toString();
        final success = result.isEmpty || result == 'SUCCESS';
        final delta = (map['deltaHbar'] as num?)?.toDouble() ?? 0;
        final hashscanUrl = (map['hashscanUrl'] ?? '').toString();
        final memo = (map['memo'] ?? '').toString();
        final txId = (map['transactionId'] ?? '').toString();

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: (success ? Colors.green : Colors.red).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      success ? Icons.swap_horiz : Icons.error_outline,
                      color: success ? Colors.green : Colors.red,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (map['type'] ?? 'TRANSACTION').toString(),
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _formatDate(map['timestamp']),
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${delta >= 0 ? '+' : ''}${_formatHbar(delta)} HBAR',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: delta >= 0 ? Colors.green[700] : Colors.red[700],
                        ),
                      ),
                      Text(
                        success ? 'SUCCESS' : result,
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: success ? Colors.green[700] : Colors.red[700],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (memo.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  memo,
                  style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600]),
                ),
              ],
              if (txId.isNotEmpty) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => _copy(hashscanUrl.isNotEmpty ? hashscanUrl : txId, 'Lien HashScan'),
                  child: Row(
                    children: [
                      Icon(Icons.receipt, size: 13, color: Colors.blue[700]),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          txId,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.blue[700],
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      Icon(Icons.copy, size: 13, color: Colors.blue[700]),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildError() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.red[50],
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.red[100]!),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off, size: 40, color: Colors.red[300]),
          const SizedBox(height: 10),
          Text(
            _error ?? '',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 13, color: Colors.red[700]),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(Icons.account_balance_wallet_outlined, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 12),
          Text(
            'Entrez une adresse pour voir le solde et les transactions.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.grey[700],
            ),
          ),
        ],
      ),
    );
  }
}
