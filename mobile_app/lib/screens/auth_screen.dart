import 'package:flutter/material.dart';
import '../config/theme_controller.dart';
import '../services/api_service.dart';
import 'main_shell.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const List<String> _sarawakDistricts = [
    'Kuching',
    'Samarahan',
    'Serian',
    'Sri Aman',
    'Betong',
    'Sarikei',
    'Sibu',
    'Mukah',
    'Kapit',
    'Bintulu',
    'Miri',
    'Limbang',
  ];

  bool _isLogin = true;
  bool _loading = false;
  bool _obscurePassword = true;
  String _selectedDistrict = 'Kuching';

  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _regOtpCtrl = TextEditingController();
  bool _regPinSent = false;
  String _regMaskedEmail = '';

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _regOtpCtrl.dispose();
    super.dispose();
  }

  Future<void> _openForgotDialog() async {
    final recoveredUsername = await showDialog<String>(
      context: context,
      builder: (_) => const _ForgotAccountDialog(),
    );
    if (recoveredUsername != null && recoveredUsername.isNotEmpty && mounted) {
      setState(() {
        _isLogin = true;
        _usernameCtrl.text = recoveredUsername;
      });
    }
  }

  Future<void> _submit() async {
    final userInput = _usernameCtrl.text.trim();
    final pass = _passwordCtrl.text;
    final email = _emailCtrl.text.trim();

    if (userInput.length < 3 || pass.length < 6) {
      _showMsg('Username (min 3 chars) and password (min 6 chars) are required.');
      return;
    }
    if (!_isLogin && !email.contains('@')) {
      _showMsg('Please enter a valid email address.');
      return;
    }

    setState(() => _loading = true);
    try {
      if (_isLogin) {
        await ApiService.instance.login(userInput, pass);
      } else if (!_regPinSent) {
        final res = await ApiService.instance.sendRegisterPin(username: userInput, email: email, password: pass, district: _selectedDistrict);
        if (!mounted) return;
        setState(() { _regPinSent = true; _regMaskedEmail = res['masked_email']?.toString() ?? email; });
        _showMsg(res['message']?.toString() ?? 'PIN dispatched for $email!');
        return;
      } else {
        final otp = _regOtpCtrl.text.trim();
        if (otp.length != 6) { _showMsg('Enter the 6-digit PIN from your email.'); return; }
        await ApiService.instance.register(username: userInput, email: email, password: pass, district: _selectedDistrict, otpCode: otp);
      }
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const MainShell()),
      );
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: () => ThemeController.instance.toggleTheme(),
                icon: Icon(
                  isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
                tooltip: 'Toggle Theme',
              ),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0F766E), Color(0xFF14B8A6)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F766E).withValues(alpha: 0.3),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.health_and_safety_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Sarawak Dengue Guard',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.3,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Stay informed with district risk alerts and community reporting.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 28),
                      Card(
                        elevation: isDark ? 0 : 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(
                            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SegmentedButton<bool>(
                                segments: const [
                                  ButtonSegment(value: true, label: Text('Sign In')),
                                  ButtonSegment(
                                    value: false,
                                    label: Text('Create Account'),
                                  ),
                                ],
                                selected: {_isLogin},
                                onSelectionChanged: (s) => setState(() { _isLogin = s.first; _regPinSent = false; _regOtpCtrl.clear(); }),
                              ),
                              const SizedBox(height: 20),
                              TextField(
                                controller: _usernameCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: _fieldDecoration(
                                  label: _isLogin ? 'Username or Email' : 'Username',
                                  icon: Icons.person_outline,
                                ),
                              ),
                              if (!_isLogin) ...[
                                const SizedBox(height: 14),
                                TextField(
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  decoration: _fieldDecoration(
                                    label: 'Email Address',
                                    icon: Icons.email_outlined,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                DropdownButtonFormField<String>(
                                  value: _selectedDistrict,
                                  decoration: _fieldDecoration(
                                    label: 'District in Sarawak',
                                    icon: Icons.location_on_outlined,
                                  ),
                                  items: _sarawakDistricts
                                      .map((d) => DropdownMenuItem(
                                          value: d, child: Text(d)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _selectedDistrict = v);
                                    }
                                  },
                                ),
                              ],
                              const SizedBox(height: 14),
                              TextField(
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                onSubmitted: (_) => _loading ? null : _submit(),
                                decoration: _fieldDecoration(
                                  label: 'Password',
                                  icon: Icons.lock_outline,
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                    onPressed: () => setState(
                                      () => _obscurePassword = !_obscurePassword,
                                    ),
                                  ),
                                ),
                              ),
                              if (!_isLogin && _regPinSent) ...[
                                const SizedBox(height: 14),
                                Text('Enter the 6-digit PIN sent to $_regMaskedEmail', style: const TextStyle(fontSize: 12, color: Colors.teal, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 8),
                                TextField(controller: _regOtpCtrl, keyboardType: TextInputType.number, maxLength: 6, decoration: _fieldDecoration(label: '6-Digit Email PIN', icon: Icons.pin_outlined).copyWith(counterText: '')),
                              ],
                              if (_isLogin)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: _openForgotDialog,
                                    child: const Text('Forgot password?'),
                                  ),
                                )
                              else
                                const SizedBox(height: 18),
                              FilledButton(
                                onPressed: _loading ? null : _submit,
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: _loading
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(
                                        _isLogin ? 'Sign In' : (_regPinSent ? 'Verify PIN & Create Account' : 'Send Email PIN'),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 14,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Your identity and location data are protected under PDPA.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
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
          ],
        ),
      ),
    );
  }
}

class _ForgotAccountDialog extends StatefulWidget {
  const _ForgotAccountDialog();

  @override
  State<_ForgotAccountDialog> createState() => _ForgotAccountDialogState();
}

class _ForgotAccountDialogState extends State<_ForgotAccountDialog> {
  bool _isResetPassword = true;
  bool _busy = false;
  String? _statusMsg;
  bool _isError = false;

  final _identifierCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _recoverUsername() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res =
          await ApiService.instance.forgotUsername(_emailCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _statusMsg = res['message']?.toString();
        _isError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = e.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestOtp() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await ApiService.instance
          .forgotPassword(_identifierCtrl.text.trim());
      if (!mounted) return;
      setState(() {
        _statusMsg = res['message']?.toString() ??
            'A 6-digit PIN has been sent to your registered email.';
        _isError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = e.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitResetPassword() async {
    if (_newPassCtrl.text.length < 6) {
      setState(() {
        _statusMsg = 'New password must be at least 6 characters.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final res = await ApiService.instance.resetPassword(
        _identifierCtrl.text.trim(),
        _otpCtrl.text.trim(),
        _newPassCtrl.text,
      );
      if (!mounted) return;
      final uname = res['username']?.toString() ?? _identifierCtrl.text.trim();
      Navigator.pop(context, uname);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res['message']?.toString() ?? 'Password reset!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = e.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Account Recovery'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Reset Password')),
                ButtonSegment(value: false, label: Text('Find Username')),
              ],
              selected: {_isResetPassword},
              onSelectionChanged: (s) => setState(() {
                _isResetPassword = s.first;
                _statusMsg = null;
              }),
            ),
            const SizedBox(height: 12),
            if (_isResetPassword) ...[
              TextField(
                controller: _identifierCtrl,
                decoration: const InputDecoration(
                  labelText: 'Registered Email or Username',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _requestOtp,
                child: const Text('1. Send 6-Digit PIN to Email'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '6-Digit PIN from Email',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _newPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'New Password (min 6 chars)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : _submitResetPassword,
                child: const Text('2. Reset Password'),
              ),
            ] else ...[
              TextField(
                controller: _emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Your Registered Email',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _busy ? null : _recoverUsername,
                child: const Text('Send Username to My Email'),
              ),
            ],
            if (_statusMsg != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusMsg!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _isError ? Colors.red : Colors.teal,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}