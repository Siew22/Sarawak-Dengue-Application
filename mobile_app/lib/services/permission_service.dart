import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PermissionService {
  PermissionService._();
  static const _promptedKey = 'permissions_prompted_v1';

  static Future<void> promptOnFirstLaunch(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_promptedKey) == true) return;
    await prefs.setBool(_promptedKey, true);
    if (!context.mounted) return;
    await showPermissionSheet(context);
  }

  static Future<void> showPermissionSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PermissionOnboardingSheet(),
    );
  }
}

class _PermissionOnboardingSheet extends StatefulWidget {
  const _PermissionOnboardingSheet();

  @override
  State<_PermissionOnboardingSheet> createState() =>
      _PermissionOnboardingSheetState();
}

class _PermissionOnboardingSheetState
    extends State<_PermissionOnboardingSheet> {
  bool _busy = false;

  Future<void> _requestAll() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final loc = await Permission.locationWhenInUse.request();
      final noti = await Permission.notification.request();
      await Permission.camera.request();
      await Permission.photos.request();
      if (!mounted) return;
      Navigator.pop(context);
      final granted = [
        if (loc.isGranted) 'Location',
        if (noti.isGranted) 'Notifications',
      ];
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            granted.isEmpty
                ? 'You can enable permissions anytime in Settings.'
                : 'Enabled: ${granted.join(', ')} (Camera & Photos ready).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(Icons.shield_outlined, color: cs.primary, size: 30),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Enable App Permissions',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Allow access so alerts, hazard maps, and photo uploads work smoothly.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 18),
          _permRow(Icons.location_on_outlined, Colors.teal, 'Location (GPS)',
              'Accurate district alerts & hazard pin placement'),
          _permRow(Icons.notifications_active_outlined, Colors.orange,
              'Notifications', 'Outbreak risk warnings & task updates'),
          _permRow(Icons.camera_alt_outlined, Colors.blue, 'Camera',
              'Capture breeding site & clean-up proof photos'),
          _permRow(Icons.photo_library_outlined, Colors.purple,
              'Photos & Storage', 'Attach gallery images & profile avatar'),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _requestAll,
            child: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Allow Permissions'),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Not Now'),
              ),
              TextButton(
                onPressed: _busy ? null : () => openAppSettings(),
                child: const Text('Open Settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _permRow(IconData icon, Color c, String title, String desc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: c, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text(desc, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}