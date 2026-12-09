import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'hedera_service.dart';

/// Écran des transactions de vente détectées par le relayer,
/// avec le statut Hedera (Pending / Confirmed / Failed) et les hashes.
class HederaTransactionsScreen extends StatefulWidget {
  const HederaTransactionsScreen({super.key});

  @override
  State<HederaTransactionsScreen> createState() => _HederaTransactionsScreenState();
}

class _HederaTransactionsScreenState extends State<HederaTransactionsScreen> {
  final HederaService _service = HederaService();
  List<Map<String, dynamic>> _sales = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sales = await _service.fetchSales();
      if (!mounted) return;
      setState(() {
        _sales = sales;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erreur lors du chargement des ventes : $e';
        _loading = false;
      });
    }
  }

  Future<void> _retry(String saleId) async {
    try {
      await _service.retrySale(saleId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Échec du retry : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: Text(
          'Transactions Hedera',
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
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : (_error != null
                  ? _buildError()
                  : (_sales.isEmpty
                      ? _buildEmpty()
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: _sales.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (context, index) => _buildSaleCard(_sales[index]),
                        ))),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 48, color: Colors.red[300]),
            const SizedBox(height: 12),
            Text(
              _error ?? '',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[700]),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 12),
          Text(
            'Aucune transaction de vente pour le moment.',
            style: GoogleFonts.poppins(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Colors.grey[700],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Les ventes conclues sur Hedera via le relayer apparaîtront ici.',
            style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }

  Widget _buildSaleCard(Map<String, dynamic> sale) {
    final status = sale['status']?.toString() ?? '';
    final color = status == 'CONFIRMED'
        ? Colors.green
        : (status == 'FAILED' ? Colors.red : Colors.orange);

    final hedera = sale['hedera'];
    final payout = hedera is Map ? hedera['payout'] : null;
    final payoutTxId = payout is Map ? payout['transactionId']?.toString() : null;
    final hashscanUrl = payout is Map ? payout['hashscanUrl']?.toString() : null;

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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  status == 'CONFIRMED'
                      ? Icons.check_circle
                      : (status == 'FAILED' ? Icons.error : Icons.hourglass_empty),
                  color: color,
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sale['saleId']?.toString() ?? '',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _statusChip(status),
            ],
          ),
          const SizedBox(height: 12),
          _kv('Véhicule (VIN)', sale['vin']?.toString() ?? ''),
          _kv('Vendeur', sale['seller']?.toString() ?? ''),
          _kv('Acheteur', sale['buyer']?.toString() ?? ''),
          _kv('Prix (DT)', '${sale['price'] ?? 0}'),
          _kv('Montant HBAR', '${sale['amountHbar'] ?? 0}'),
          _kv('Tx source', sale['chain'] is Map ? sale['chain']['txHash']?.toString() ?? '' : ''),
          if (payoutTxId != null) _kv('Tx Hedera', payoutTxId),
          if (hashscanUrl != null && hashscanUrl.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(ClipboardData(text: hashscanUrl));
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Lien HashScan copié'),
                    behavior: SnackBarBehavior.floating,
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              child: Row(
                children: [
                  Icon(Icons.open_in_new, size: 14, color: Colors.blue[700]),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'HashScan: $hashscanUrl',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.blue[700],
                        decoration: TextDecoration.underline,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.copy, size: 14, color: Colors.blue[700]),
                ],
              ),
            ),
          ],
          if (status != 'CONFIRMED') ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _retry(sale['saleId']?.toString() ?? ''),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Retenter la confirmation Hedera'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final chipColor = status == 'CONFIRMED'
        ? Colors.green
        : (status == 'FAILED' ? Colors.red : Colors.orange);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: chipColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.isEmpty ? 'PENDING' : status,
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: chipColor,
        ),
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: Colors.grey[600],
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: GoogleFonts.poppins(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.grey[800],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
