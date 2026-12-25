import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../config/theme_controller.dart';
import '../models/notification_item.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../services/permission_service.dart';
import '../config/api_config.dart';
import '../widgets/ui_kit.dart';
import 'profile_screen.dart';
import 'admin_screen.dart';
import 'ai_advisor_screen.dart';
import 'analytics_screen.dart';
import 'auth_screen.dart';
import 'info_news_screen.dart';
import 'map_screen.dart';
import 'prevention_screen.dart';
import 'reports_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _userIndex = 0;
  int _adminIndex = 0;
  Timer? _alertTimer;
  int? _lastNotifiedTaskId;

  final List<AppNotificationItem> _inbox = [];
  bool get _hasUnread => _inbox.any((n) => !n.isRead);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await PermissionService.promptOnFirstLaunch(context);
      _checkRegionalAlert(useGps: false, onlyIfWarning: true);
    });
    _alertTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (ApiService.instance.currentUser?.isAdmin != true) {
        _checkRegionalAlert(
            useGps: false, onlyIfWarning: true, backgroundPoll: true);
      }
    });
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkRegionalAlert({
    required bool useGps,
    required bool onlyIfWarning,
    bool backgroundPoll = false,
  }) async {
    try {
      double? lat;
      double? lon;
      if (useGps) {
        final enabled = await Geolocator.isLocationServiceEnabled();
        if (enabled) {
          var perm = await Geolocator.checkPermission();
          if (perm == LocationPermission.denied) {
            perm = await Geolocator.requestPermission();
          }
          if (perm == LocationPermission.always ||
              perm == LocationPermission.whileInUse) {
            final pos = await Geolocator.getCurrentPosition(
              locationSettings:
                  const LocationSettings(accuracy: LocationAccuracy.medium),
            ).timeout(const Duration(seconds: 6));
            lat = pos.latitude;
            lon = pos.longitude;
          }
        }
      }

      final alert =
          await ApiService.instance.fetchMyRegionAlert(lat: lat, lon: lon);

      final notifId =
          '${alert.checkedDistrict}-${DateTime.now().minute ~/ 5}-${alert.riskScore}';
      if (!_inbox.any((n) => n.id == notifId)) {
        _inbox.insert(
          0,
          AppNotificationItem(
            id: notifId,
            title: alert.warningTitle,
            body: alert.warningMessage,
            district: alert.checkedDistrict,
            type: alert.latestTaskId != null ? 'activity' : 'alert',
            timestamp: DateTime.now(),
            isRead: false,
          ),
        );
      }

      if (alert.latestTaskId != null &&
          alert.latestTaskId != _lastNotifiedTaskId) {
        _lastNotifiedTaskId = alert.latestTaskId;
        await NotificationService.instance.showDengueWarning(
          title: alert.warningTitle,
          body: alert.warningMessage,
        );
        ApiService.instance.notifyDataChanged();
      } else if (alert.shouldNotifyWarning && !backgroundPoll) {
        await NotificationService.instance.showDengueWarning(
          title: alert.warningTitle,
          body: alert.warningMessage,
        );
      }

      if (!mounted) return;
      setState(() {});
      if (onlyIfWarning && !alert.shouldNotifyWarning) return;
      if (backgroundPoll) return;

      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(
            alert.shouldNotifyWarning
                ? Icons.warning_amber_rounded
                : Icons.verified_user_rounded,
            color: alert.shouldNotifyWarning ? Colors.red : Colors.teal,
            size: 40,
          ),
          title: Text(alert.warningTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(alert.warningMessage),
              const SizedBox(height: 8),
              Text(
                'Matched via: ${alert.locationSource}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _checkRegionalAlert(useGps: true, onlyIfWarning: false);
              },
              child: const Text('Check GPS'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
    } catch (_) {}
  }

  void _openNotificationInbox() {
    setState(() {
      for (final n in _inbox) {
        n.isRead = true;
      }
    });

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.72,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.notifications_active_rounded,
                        color: Colors.teal),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Alerts & Updates',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (_inbox.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setSheetState(() => _inbox.clear());
                          setState(() {});
                        },
                        child: const Text('Clear all'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _inbox.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.notifications_none_rounded,
                                  size: 56,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant
                                      .withValues(alpha: 0.45)),
                              const SizedBox(height: 10),
                              const Text('All caught up!',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              Text('No recent alerts in your district.',
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: _inbox.length,
                          itemBuilder: (_, idx) {
                            final item = _inbox[idx];
                            final isActivity = item.type == 'activity';
                            final timeStr =
                                '${item.timestamp.hour.toString().padLeft(2, '0')}:${item.timestamp.minute.toString().padLeft(2, '0')}';
                            return FadeSlideIn(
                              index: idx,
                              child: Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          StatusPill(
                                            label: isActivity
                                                ? 'ACTIVITY'
                                                : 'RISK ALERT',
                                            color: isActivity
                                                ? Colors.teal
                                                : Colors.orange.shade800,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(item.district,
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600)),
                                          const Spacer(),
                                          Text(timeStr,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(item.title,
                                          style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 4),
                                      Text(item.body,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _checkRegionalAlert(useGps: true, onlyIfWarning: false);
                    },
                    icon: const Icon(Icons.my_location_rounded),
                    label: const Text('Refresh with Live GPS'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openEditProfile() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    await ApiService.instance.logout();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const AuthScreen()),
    );
  }

  Widget _brandTitle(String username, String subtitle, {bool isAdmin = false}) {
    final initial = username.isNotEmpty ? username[0].toUpperCase() : 'U';
    final avatarUrl = ApiService.instance.currentUser?.avatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    return Row(
      children: [
        GestureDetector(
          onTap: _openEditProfile,
          child: Container(
            width: 36,
            height: 36,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isAdmin
                    ? [const Color(0xFFB91C1C), const Color(0xFFEF4444)]
                    : [const Color(0xFF0F766E), const Color(0xFF14B8A6)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: hasAvatar
                ? Image.network(
                    '${ApiConfig.baseUrl}$avatarUrl',
                    headers: const {'ngrok-skip-browser-warning': 'true'},
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Text(initial,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                  )
                : Text(
                    initial,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16),
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(username,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
              Text(
                subtitle,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _animatedBody(int activeIndex, List<Widget> pages) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(activeIndex),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: 0.55 + (t * 0.45),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 10),
          child: child,
        ),
      ),
      child: IndexedStack(index: activeIndex, children: pages),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiService.instance.currentUser;
    final isAdmin = user?.isAdmin == true;
    final isDark = ThemeController.instance.isDark;
    final uname = user?.username ?? 'User';
    final dist = user?.registeredDistrict ?? 'Sarawak';

    final commonActions = <Widget>[
      IconButton(
        onPressed: () => ThemeController.instance.toggleTheme(),
        icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
        tooltip: 'Theme',
      ),
      IconButton(
        onPressed: _openEditProfile,
        icon: const Icon(Icons.manage_accounts_rounded),
        tooltip: 'Account',
      ),
      IconButton(
        onPressed: _logout,
        icon: const Icon(Icons.logout_rounded),
        tooltip: 'Logout',
      ),
    ];

    if (isAdmin) {
      final adminPages = <Widget>[
        const AdminActivityAssignView(),
        MapScreen(onViewDistrictReports: (_) {}),
        const AnalyticsScreen(),
        const AdminModerationAndCrawlerView(),
      ];

      final safeIdx = _adminIndex < adminPages.length ? _adminIndex : 0;
      return Scaffold(
        appBar: AppBar(
          title: _brandTitle(uname, 'Admin • $dist', isAdmin: true),
          actions: commonActions,
        ),
        body: _animatedBody(safeIdx, adminPages),
        bottomNavigationBar: NavigationBar(
          selectedIndex: safeIdx,
          onDestinationSelected: (i) => setState(() => _adminIndex = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.assignment_add),
              selectedIcon: Icon(Icons.assignment_turned_in_rounded),
              label: 'Assign',
            ),
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map_rounded),
              label: 'Monitor',
            ),
            NavigationDestination(
              icon: Icon(Icons.analytics_outlined),
              selectedIcon: Icon(Icons.analytics_rounded),
              label: 'Analytics',
            ),
            NavigationDestination(
              icon: Icon(Icons.admin_panel_settings_outlined),
              selectedIcon: Icon(Icons.admin_panel_settings_rounded),
              label: 'Control',
            ),
          ],
        ),
      );
    }

    final userPages = <Widget>[
      MapScreen(onViewDistrictReports: (_) => setState(() => _userIndex = 1)),
      const ReportsScreen(),
      const InfoNewsScreen(),
      const PreventionScreen(),
      const AnalyticsScreen(),
    ];

    final safeIdx = _userIndex < userPages.length ? _userIndex : 0;
    return Scaffold(
      appBar: AppBar(
        title: _brandTitle(uname, dist),
        actions: [
          IconButton(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AiAdvisorScreen())),
            icon: const Icon(Icons.auto_awesome_rounded, color: Colors.amber),
            tooltip: 'AI Advisor',
          ),
          IconButton(
            onPressed: _openNotificationInbox,
            tooltip: 'Alerts',
            icon: Badge(
              isLabelVisible: _hasUnread,
              backgroundColor: Colors.redAccent,
              smallSize: 8,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          ...commonActions,
        ],
      ),
      body: _animatedBody(safeIdx, userPages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIdx,
        onDestinationSelected: (i) => setState(() => _userIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map_rounded),
            label: 'Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.task_alt_outlined),
            selectedIcon: Icon(Icons.task_alt_rounded),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.newspaper_outlined),
            selectedIcon: Icon(Icons.newspaper_rounded),
            label: 'News',
          ),
          NavigationDestination(
            icon: Icon(Icons.health_and_safety_outlined),
            selectedIcon: Icon(Icons.health_and_safety_rounded),
            label: 'Safety',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics_rounded),
            label: 'Analytics',
          ),
        ],
      ),
    );
  }
}
