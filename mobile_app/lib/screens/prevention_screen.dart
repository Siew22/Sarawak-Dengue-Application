import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/api_service.dart';

class PreventionScreen extends StatefulWidget {
  const PreventionScreen({super.key});

  @override
  State<PreventionScreen> createState() => _PreventionScreenState();
}

class _PreventionScreenState extends State<PreventionScreen> {
  bool _loading = true;
  String? _error;
  List<PreventionGuideline> _items = [];
  HomeKitSubscription? _myKit;
  String _selectedCat = 'All';

  @override
  void initState() {
    super.initState();
    _load();
    ApiService.instance.dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    ApiService.instance.dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ApiService.instance.fetchGuidelines();
      final kit = await ApiService.instance.fetchMyHomeKit();
      if (!mounted) return;
      setState(() {
        _items = list;
        _myKit = kit;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openSubscribeDialog() async {
    final user = ApiService.instance.currentUser;
    final nameCtrl = TextEditingController(text: user?.username ?? '');
    final phoneCtrl = TextEditingController(text: '012-8889999');
    final addrCtrl = TextEditingController(text: 'No. 12, Lorong 5, Jalan Foochow');
    String dist = user?.registeredDistrict ?? 'Kuching';
    final messenger = ScaffoldMessenger.of(context);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.inventory_2_outlined, color: Colors.teal),
                  SizedBox(width: 8),
                  Text('Dengue-Safe Home Pack',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Seasonal household prevention kit delivered to your door every 3 months before monsoon peak:\n'
                '• 4x KKM-approved Abate 1SG larvicide packets\n'
                '• 1x Natural plant-based mosquito repellent spray (100ml)\n'
                '• 2x Drain & flower pot mesh covers',
                style: TextStyle(fontSize: 12),
              ),
              const Divider(height: 18),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Receiver Name', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Contact Phone', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: addrCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Sarawak Delivery Address', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty || addrCtrl.text.trim().isEmpty) return;
                  try {
                    final res = await ApiService.instance.subscribeHomeKit(
                      name: nameCtrl.text.trim(),
                      phone: phoneCtrl.text.trim(),
                      address: addrCtrl.text.trim(),
                      district: dist,
                    );
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    messenger.showSnackBar(
                      SnackBar(content: Text(res['message']?.toString() ?? 'Subscribed!')),
                    );
                  } catch (e) {
                    if (!ctx.mounted) return;
                    messenger.showSnackBar(SnackBar(content: Text(e.toString())));
                  }
                },
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Confirm Subscription (RM 19.90 / Quarter)'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = ['All', ..._items.map((e) => e.category).toSet()];
    final visible = _selectedCat == 'All'
        ? _items
        : _items.where((e) => e.category == _selectedCat).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    // B2C 公道订阅卡片：家庭防蚊季配包
                    Card(
                      color: Colors.teal.withValues(alpha: 0.09),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Colors.teal.shade400, width: 1.2),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.local_shipping_outlined, color: Colors.teal),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text('Home Care Kit Delivery',
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.teal,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text('RM 19.90 / Qtr',
                                      style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (_myKit != null && _myKit!.status == 'active') ...[
                              Text(
                                '✓ Active Subscription for ${_myKit!.deliveryName} (${_myKit!.district})\n'
                                'Next Dispatch: ${_myKit!.nextDeliveryDate}\n'
                                'Address: ${_myKit!.deliveryAddress}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              OutlinedButton.icon(
                                onPressed: _openSubscribeDialog,
                                icon: const Icon(Icons.edit_location_alt, size: 16),
                                label: const Text('Update Delivery Address'),
                              ),
                            ] else ...[
                              const Text(
                                'Skip the hassle of looking for genuine Abate larvicide. Get genuine certified larvicide & natural repellent kits delivered every 3 months.',
                                style: TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 8),
                              FilledButton.icon(
                                onPressed: _openSubscribeDialog,
                                icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                                label: const Text('Subscribe Home Pack (RM 19.90 / Quarter)'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: cats.map((c) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(c),
                            selected: _selectedCat == c,
                            onSelected: (_) => setState(() => _selectedCat = c),
                          ),
                        )).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...visible.map((g) => Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  g.category.toUpperCase(),
                                  style: TextStyle(color: Colors.teal.shade700, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 6),
                                Text(g.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 6),
                                Text(g.content),
                                const Divider(height: 18),
                                Text(
                                  'Source: ${g.sourceName} (Verified: ${g.verifiedDate})',
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                ),
                                TextButton.icon(
                                  onPressed: () => launchUrl(
                                    Uri.parse(g.sourceUrl),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: const Text('Official Resource'),
                                ),
                              ],
                            ),
                          ),
                        )),
                  ],
                ),
    );
  }
}