import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../widgets/ui_kit.dart';

class _PayMethod {
  final String id;
  final String label;
  final IconData icon;
  final Color color;
  final bool isCard;
  const _PayMethod(this.id, this.label, this.icon, this.color, {this.isCard = false});
}

const _directMethods = [
  _PayMethod('tng_ewallet', "Touch 'n Go eWallet", Icons.phone_android_rounded, Color(0xFF005ABE)),
  _PayMethod('grabpay', 'GrabPay', Icons.account_balance_wallet_outlined, Color(0xFF00B14F)),
  _PayMethod('boost', 'Boost eWallet', Icons.bolt_rounded, Color(0xFFEF4444)),
  _PayMethod('visa', 'Visa Card', Icons.credit_card_rounded, Color(0xFF1A1F71), isCard: true),
  _PayMethod('mastercard', 'Mastercard', Icons.credit_card_rounded, Color(0xFFEA580C), isCard: true),
  _PayMethod('fpx', 'FPX Online Banking', Icons.account_balance_rounded, Color(0xFF7C3AED)),
];

const _fpxBanks = ['Maybank2u', 'CIMB Clicks', 'Public Bank', 'RHB Now', 'Hong Leong Connect', 'Bank Islam'];

_PayMethod _metaFor(String id) {
  if (id == 'wallet') return const _PayMethod('wallet', 'App Wallet', Icons.account_balance_wallet_rounded, Color(0xFF0F766E));
  return _directMethods.firstWhere((m) => m.id == id, orElse: () => _directMethods.first);
}

class PaymentScreen extends StatefulWidget {
  final bool autoOpenProCheckout;
  const PaymentScreen({super.key, this.autoOpenProCheckout = false});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  bool _loading = true;
  String? _error;
  double _balance = 0.0;
  String _tier = 'free';
  List<Map<String, dynamic>> _txs = [];

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.autoOpenProCheckout && mounted && _tier != 'pro') {
        _openProCheckout();
      }
    });
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await ApiService.instance.fetchWallet();
      if (!mounted) return;
      setState(() {
        _balance = (data['balance_myr'] as num?)?.toDouble() ?? 0.0;
        _tier = data['subscription_tier']?.toString() ?? 'free';
        _txs = (data['transactions'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  void _showReceipt(Map<String, dynamic> tx) {
    final m = _metaFor(tx['payment_method']?.toString() ?? 'wallet');
    final amt = ((tx['amount_myr'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    final last4 = tx['card_last4']?.toString();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 48),
        title: const Text('Payment Successful'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: StatusPill(label: 'SANDBOX • PAID', color: Color(0xFF10B981))),
            const SizedBox(height: 14),
            _receiptRow('Reference', tx['tx_ref']?.toString() ?? '-'),
            _receiptRow('Amount', 'RM $amt'),
            _receiptRow('Method', '${m.label}${last4 != null ? ' ••••$last4' : ''}'),
            _receiptRow('Details', tx['description']?.toString() ?? '-'),
            _receiptRow('Date', tx['created_at']?.toString() ?? '-'),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ],
      ),
    );
  }

  Widget _receiptRow(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 78, child: Text(k, style: const TextStyle(fontSize: 12, color: Colors.grey))),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
          ],
        ),
      );

  Future<void> _openTopUp() async {
    final tx = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _TopUpSheet(),
    );
    if (tx != null && mounted) {
      await _load();
      if (mounted) _showReceipt(tx);
    }
  }

  Future<void> _openProCheckout() async {
    final tx = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ProCheckoutSheet(walletBalance: _balance),
    );
    if (tx != null && mounted) {
      await _load();
      if (mounted) _showReceipt(tx);
    }
  }

  Future<void> _confirmUnsubscribe() async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.unsubscribe_outlined, color: Colors.orange, size: 38),
        title: const Text('Unsubscribe Guard Pro?'),
        content: const Text(
          'Your account will return to the Free Plan (2 free AI Advisor questions). '
          'Core map, reporting, and safety features stay 100% free, and your wallet balance will be kept.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Pro')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Unsubscribe'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await ApiService.instance.cancelGuardPro();
      if (!mounted) return;
      await _load();
      messenger.showSnackBar(
        const SnackBar(content: Text('Guard Pro cancelled. Switched back to Free Plan.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ApiService.instance.currentUser?.isAdmin == true;
    final isPro = _tier == 'pro';

    return Scaffold(
      appBar: AppBar(title: const Text('Wallet & Payments')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const SkeletonList(count: 3)
            : _error != null
                ? ListView(padding: const EdgeInsets.all(20), children: [Text(_error!), FilledButton(onPressed: _load, child: const Text('Retry'))])
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Wallet Balance Card
                      FadeSlideIn(
                        index: 0,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0A3D38), Color(0xFF0F766E), Color(0xFF14B8A6)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text('App Wallet Balance', style: TextStyle(color: Colors.white70, fontSize: 13)),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
                                    child: Text(isPro ? 'GUARD PRO' : 'FREE PLAN', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text('RM ${_balance.toStringAsFixed(2)}', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text('Sandbox Mode • TNG, GrabPay, Boost, Visa, FPX', style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11)),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0F766E)),
                                      onPressed: _openTopUp,
                                      icon: const Icon(Icons.add_rounded, size: 20),
                                      label: const Text('Top Up'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  if (!isPro)
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: 0.5))),
                                        onPressed: _openProCheckout,
                                        icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                                        label: const Text('Get Pro'),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Subscription Management Card
                      FadeSlideIn(
                        index: 1,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: (isPro ? Colors.amber : Colors.teal).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  child: Icon(Icons.workspace_premium_rounded, color: isPro ? Colors.amber.shade700 : Colors.teal),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(isPro ? 'Guard Pro Active' : 'Upgrade to Guard Pro', style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text(
                                        isPro ? 'Unlimited AI Advisor • RM 9.90/mo' : 'Unlock unlimited AI Advisor (RM 9.90/mo)',
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                if (isPro && !isAdmin)
                                  TextButton(
                                    onPressed: _confirmUnsubscribe,
                                    child: const Text('Unsubscribe', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                                  )
                                else if (!isPro)
                                  FilledButton.tonal(onPressed: _openProCheckout, child: const Text('Subscribe')),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text('Transaction History (${_txs.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      if (_txs.isEmpty)
                        const Card(child: Padding(padding: EdgeInsets.all(18), child: Center(child: Text('No transactions yet. Tap Top Up to get started!'))))
                      else
                        ..._txs.asMap().entries.map((entry) {
                          final tx = entry.value;
                          final isTopUp = tx['tx_type'] == 'topup';
                          final m = _metaFor(tx['payment_method']?.toString() ?? 'wallet');
                          final amt = ((tx['amount_myr'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
                          final last4 = tx['card_last4']?.toString();
                          return FadeSlideIn(
                            index: entry.key,
                            child: Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: ListTile(
                                onTap: () => _showReceipt(tx),
                                leading: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(color: m.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                                  child: Icon(m.icon, color: m.color, size: 20),
                                ),
                                title: Text(tx['description']?.toString() ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                                subtitle: Text('${tx['tx_ref']} • ${m.label}${last4 != null ? ' ••••$last4' : ''}', style: const TextStyle(fontSize: 11)),
                                trailing: Text(
                                  '${isTopUp ? '+' : '-'}RM $amt',
                                  style: TextStyle(fontWeight: FontWeight.w800, color: isTopUp ? const Color(0xFF10B981) : Colors.redAccent),
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
      ),
    );
  }
}

class _TopUpSheet extends StatefulWidget {
  const _TopUpSheet();
  @override
  State<_TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends State<_TopUpSheet> {
  final _amtCtrl = TextEditingController(text: '20');
  final _cardCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  final _cvvCtrl = TextEditingController();
  String _method = 'tng_ewallet';
  String _bank = _fpxBanks.first;
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _amtCtrl.dispose();
    _cardCtrl.dispose();
    _expCtrl.dispose();
    _cvvCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
    if (amt < 5 || amt > 1000) { setState(() => _err = 'Enter RM 5.00 – RM 1,000.00'); return; }
    final sel = _metaFor(_method);
    String? last4;
    if (sel.isCard) {
      final digits = _cardCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (digits.length < 12) { setState(() => _err = 'Enter a valid card number (demo sandbox).'); return; }
      last4 = digits.substring(digits.length - 4);
    }
    setState(() { _busy = true; _err = null; });
    try {
      final note = _method == 'fpx' ? 'Wallet Top-Up via FPX ($_bank)' : null;
      final res = await ApiService.instance.topUpWallet(amount: amt, method: _method, cardLast4: last4, note: note);
      if (!mounted) return;
      Navigator.pop(context, Map<String, dynamic>.from(res['transaction'] as Map));
    } catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _err = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = _metaFor(_method);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Top Up Wallet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: ['10', '20', '50', '100'].map((v) => ChoiceChip(
                label: Text('RM $v'),
                selected: _amtCtrl.text == v,
                onSelected: (_) => setState(() => _amtCtrl.text = v),
              )).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _amtCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Custom Amount (RM 5 - 1000)', prefixIcon: Icon(Icons.payments_outlined)),
            ),
            const SizedBox(height: 14),
            const Text('Payment Method', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _directMethods.map((m) => ChoiceChip(
                avatar: Icon(m.icon, size: 16, color: _method == m.id ? Colors.white : m.color),
                selectedColor: m.color,
                labelStyle: TextStyle(color: _method == m.id ? Colors.white : null, fontSize: 12),
                label: Text(m.label),
                selected: _method == m.id,
                onSelected: (_) => setState(() { _method = m.id; _err = null; }),
              )).toList(),
            ),
            if (sel.isCard) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _cardCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
                decoration: const InputDecoration(labelText: 'Card Number (only last 4 digits stored)', prefixIcon: Icon(Icons.credit_card_rounded)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: _expCtrl, decoration: const InputDecoration(labelText: 'MM/YY'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: _cvvCtrl, obscureText: true, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)], decoration: const InputDecoration(labelText: 'CVV'))),
                ],
              ),
            ] else if (_method == 'fpx') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _bank,
                decoration: const InputDecoration(labelText: 'Select FPX Bank', prefixIcon: Icon(Icons.account_balance_rounded)),
                items: _fpxBanks.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                onChanged: (v) { if (v != null) setState(() => _bank = v); },
              ),
            ],
            if (_err != null) ...[const SizedBox(height: 8), Text(_err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: _busy ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.lock_rounded, size: 18),
              label: Text(_busy ? 'Processing...' : 'Pay & Top Up (Sandbox)'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProCheckoutSheet extends StatefulWidget {
  final double walletBalance;
  const _ProCheckoutSheet({required this.walletBalance});
  @override
  State<_ProCheckoutSheet> createState() => _ProCheckoutSheetState();
}

class _ProCheckoutSheetState extends State<_ProCheckoutSheet> {
  final _cardCtrl = TextEditingController();
  String _method = 'wallet';
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _cardCtrl.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    final sel = _metaFor(_method);
    String? last4;
    if (sel.isCard) {
      final d = _cardCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (d.length < 12) { setState(() => _err = 'Enter valid card number.'); return; }
      last4 = d.substring(d.length - 4);
    }
    setState(() { _busy = true; _err = null; });
    try {
      final res = await ApiService.instance.payGuardPro(method: _method, cardLast4: last4);
      if (!mounted) return;
      Navigator.pop(context, Map<String, dynamic>.from(res['transaction'] as Map));
    } catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _err = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = [_metaFor('wallet'), ..._directMethods];
    final sel = _metaFor(_method);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Guard Pro Checkout', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('Unlimited AI Advisor • RM 9.90 / month (Wallet: RM ${widget.walletBalance.toStringAsFixed(2)})', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            ...all.map((m) => RadioListTile<String>(
              dense: true,
              value: m.id,
              groupValue: _method,
              onChanged: (v) { if (v != null) setState(() { _method = v; _err = null; }); },
              secondary: Icon(m.icon, color: m.color),
              title: Text(m.id == 'wallet' ? 'App Wallet (RM ${widget.walletBalance.toStringAsFixed(2)})' : m.label),
            )),
            if (sel.isCard) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _cardCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(16)],
                decoration: const InputDecoration(labelText: 'Card Number (last 4 stored)', prefixIcon: Icon(Icons.credit_card_rounded)),
              ),
            ],
            if (_err != null) ...[const SizedBox(height: 8), Text(_err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy ? null : _pay,
              icon: const Icon(Icons.lock_rounded, size: 18),
              label: Text(_busy ? 'Processing...' : 'Confirm Pay RM 9.90'),
            ),
          ],
        ),
      ),
    );
  }
}