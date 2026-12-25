import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../config/api_config.dart';
import '../config/theme_controller.dart';
import '../services/api_service.dart';
import '../widgets/ui_kit.dart';
import 'auth_screen.dart';
import 'payment_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _uploadingAvatar = false;

  Future<void> _pickAndUploadAvatar() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        imageQuality: 85,
      );
      if (file == null) return;
      setState(() => _uploadingAvatar = true);
      await ApiService.instance.uploadAvatar(file.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _openEditProfileSheet() async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _EditProfileSheet(),
    );
    if (saved == true && mounted) {
      setState(() {});
      messenger.showSnackBar(const SnackBar(content: Text('Profile saved!')));
    }
  }

  Future<void> _openChangePasswordSheet() async {
    final messenger = ScaffoldMessenger.of(context);
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ChangePasswordSheet(),
    );
    if (msg != null && msg.isNotEmpty && mounted) {
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }
  Future<void> _confirmLogout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign Out?'),
        content: const Text('Are you sure you want to log out of your account?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await ApiService.instance.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const AuthScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final u = ApiService.instance.currentUser;
    final cs = Theme.of(context).colorScheme;
    final initial = (u?.username.isNotEmpty == true) ? u!.username[0].toUpperCase() : 'U';
    final hasAvatar = u?.avatarUrl != null && u!.avatarUrl!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: u == null
          ? const Center(child: Text('No active user session.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FadeSlideIn(
                  index: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: u.isAdmin
                            ? [const Color(0xFF991B1B), const Color(0xFFDC2626)]
                            : [const Color(0xFF0F766E), const Color(0xFF14B8A6)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            Container(
                              width: 92,
                              height: 92,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.22),
                                border: Border.all(color: Colors.white, width: 3),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _uploadingAvatar
                                  ? const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                                  : hasAvatar
                                      ? Image.network(
                                          '${ApiConfig.baseUrl}${u.avatarUrl}',
                                          headers: const {'ngrok-skip-browser-warning': 'true'},
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => Center(
                                            child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold)),
                                          ),
                                        )
                                      : Center(child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold))),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: GestureDetector(
                                onTap: _uploadingAvatar ? null : _pickAndUploadAvatar,
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                                  child: Icon(Icons.photo_library_rounded, size: 16, color: u.isAdmin ? const Color(0xFFB91C1C) : const Color(0xFF0F766E)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(u.username, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(u.email, style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 13)),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            _heroChip(Icons.location_on_outlined, u.registeredDistrict),
                            _heroChip(
                              u.isAdmin ? Icons.admin_panel_settings_outlined : u.isPro ? Icons.workspace_premium_rounded : Icons.person_outline,
                              u.isAdmin ? 'ADMIN' : u.isPro ? 'GUARD PRO' : 'FREE PLAN',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                FadeSlideIn(
                  index: 1,
                  child: Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(Icons.person_outline, color: cs.primary),
                          title: const Text('Username', style: TextStyle(fontSize: 12)),
                          subtitle: Text(u.username, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _openEditProfileSheet,
                        ),
                        const Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(Icons.email_outlined, color: cs.primary),
                          title: const Text('Email Address', style: TextStyle(fontSize: 12)),
                          subtitle: Text(u.email, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          trailing: const StatusPill(label: 'LINKED', color: Colors.teal),
                        ),
                        const Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(Icons.location_on_outlined, color: cs.primary),
                          title: const Text('District', style: TextStyle(fontSize: 12)),
                          subtitle: Text(u.registeredDistrict, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _openEditProfileSheet,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FadeSlideIn(
                  index: 2,
                  child: Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(Icons.account_balance_wallet_outlined, color: cs.primary),
                          title: const Text('My Wallet & Billing'),
                          subtitle: const Text('Top-up, e-Wallet, Visa & subscription', style: TextStyle(fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => const PaymentScreen())); if (mounted) setState(() {}); },
                        ),
                        const Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(Icons.photo_library_outlined, color: cs.primary),
                          title: const Text('Change Profile Photo'),
                          subtitle: const Text('Choose an image from Gallery', style: TextStyle(fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _pickAndUploadAvatar,
                        ),
                        const Divider(height: 1, indent: 56),
                        ListTile(
                          leading: Icon(Icons.lock_outline, color: cs.primary),
                          title: const Text('Change Password'),
                          subtitle: const Text('Verified by Email PIN before saving', style: TextStyle(fontSize: 12)),
                          trailing: const StatusPill(label: 'PIN', color: Colors.teal),
                          onTap: _openChangePasswordSheet,
                        ),
                        const Divider(height: 1, indent: 56),
                        ListenableBuilder(
                          listenable: ThemeController.instance,
                          builder: (_, __) => SwitchListTile(
                            secondary: Icon(ThemeController.instance.isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: cs.primary),
                            title: const Text('Dark Mode'),
                            value: ThemeController.instance.isDark,
                            onChanged: (_) => ThemeController.instance.toggleTheme(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                FadeSlideIn(
                  index: 3,
                  child: PressScale(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade600,
                        side: BorderSide(color: Colors.red.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _confirmLogout,
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Sign Out'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _heroChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: Colors.white),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet();

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  static const List<String> _districts = [
    'Kuching', 'Samarahan', 'Serian', 'Sri Aman', 'Betong', 'Sarikei',
    'Sibu', 'Mukah', 'Kapit', 'Bintulu', 'Miri', 'Limbang',
  ];

  late final TextEditingController _nameCtrl;
  late String _dist;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    final u = ApiService.instance.currentUser;
    _nameCtrl = TextEditingController(text: u?.username ?? '');
    _dist = _districts.contains(u?.registeredDistrict) ? u!.registeredDistrict : 'Kuching';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final uname = _nameCtrl.text.trim();
    if (uname.length < 3) {
      setState(() => _err = 'Username must be at least 3 characters.');
      return;
    }
    setState(() { _saving = true; _err = null; });
    try {
      await ApiService.instance.updateProfile(newUsername: uname, registeredDistrict: _dist);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() { _saving = false; _err = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Edit Profile', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline))),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _dist,
            decoration: const InputDecoration(labelText: 'Registered District', prefixIcon: Icon(Icons.location_on_outlined)),
            items: _districts.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
            onChanged: (v) { if (v != null) setState(() => _dist = v); },
          ),
          if (_err != null) ...[
            const SizedBox(height: 8),
            Text(_err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save Changes'),
          ),
        ],
      ),
    );
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet();

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  late final TextEditingController _emailCtrl;
  final _curCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  int _step = 1;
  bool _busy = false;
  bool _hide = true;
  bool _pinSent = false;
  String _maskedEmail = '';
  String? _statusMsg;
  bool _isErr = false;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(
      text: ApiService.instance.currentUser?.email ?? '',
    );
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _curCtrl.dispose();
    _newCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _goToPinStep() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() { _statusMsg = 'Enter your registered email account.'; _isErr = true; });
      return;
    }
    if (_curCtrl.text.isEmpty) {
      setState(() { _statusMsg = 'Enter your current password.'; _isErr = true; });
      return;
    }
    if (_newCtrl.text.length < 6) {
      setState(() { _statusMsg = 'New password must be at least 6 characters.'; _isErr = true; });
      return;
    }
    setState(() { _busy = true; _statusMsg = null; });
    try {
      final res = await ApiService.instance.validateChangePassword(
        email: email,
        currentPassword: _curCtrl.text,
        newPassword: _newCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _maskedEmail = res['masked_email']?.toString() ?? email;
        _step = 2;
        _statusMsg = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMsg = e.toString().replaceFirst('Exception: ', ''); _isErr = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendPin() async {
    setState(() { _busy = true; _statusMsg = null; });
    try {
      final res = await ApiService.instance.sendChangePasswordPin(
        email: _emailCtrl.text.trim(),
        currentPassword: _curCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _pinSent = true;
        _statusMsg = res['message']?.toString() ?? '6-digit PIN sent!';
        _isErr = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMsg = e.toString().replaceFirst('Exception: ', ''); _isErr = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmPin() async {
    if (_otpCtrl.text.trim().length != 6) {
      setState(() { _statusMsg = 'Enter the 6-digit PIN from your email.'; _isErr = true; });
      return;
    }
    setState(() { _busy = true; _statusMsg = null; });
    try {
      final res = await ApiService.instance.confirmChangePassword(
        currentPassword: _curCtrl.text,
        otpCode: _otpCtrl.text.trim(),
        newPassword: _newCtrl.text,
      );
      if (!mounted) return;
      Navigator.pop(context, res['message']?.toString() ?? 'Password changed securely!');
    } catch (e) {
      if (!mounted) return;
      setState(() { _statusMsg = e.toString().replaceFirst('Exception: ', ''); _isErr = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (_step == 2)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: _busy ? null : () => setState(() { _step = 1; _statusMsg = null; }),
                    ),
                  Expanded(
                    child: Text(
                      _step == 1 ? 'Change Password' : 'Verify Email PIN',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  StatusPill(label: 'STEP $_step/2', color: Colors.teal),
                ],
              ),
              const SizedBox(height: 14),
              if (_step == 1) ...[
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email Account',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _curCtrl,
                  obscureText: _hide,
                  decoration: InputDecoration(
                    labelText: 'Current Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _newCtrl,
                  obscureText: _hide,
                  decoration: const InputDecoration(
                    labelText: 'New Password (min 6 chars)',
                    prefixIcon: Icon(Icons.lock_reset_rounded),
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(_statusMsg!, style: TextStyle(color: _isErr ? Colors.redAccent : Colors.teal, fontSize: 12, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _goToPinStep,
                  child: _busy
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Update Password'),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'Send a 6-digit PIN number to:\n$_maskedEmail',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _sendPin,
                  icon: const Icon(Icons.mark_email_read_outlined, size: 18),
                  label: Text(_pinSent ? 'Resend Email PIN Number' : 'Send Email PIN Number'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _otpCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: 'Enter 6-Digit PIN Number',
                    prefixIcon: Icon(Icons.pin_outlined),
                    counterText: '',
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(_statusMsg!, style: TextStyle(color: _isErr ? Colors.redAccent : Colors.teal, fontSize: 12, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : _confirmPin,
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: _busy
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Confirm & Save Password'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}