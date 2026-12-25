import 'package:flutter/material.dart';
import 'config/api_config.dart';
import 'config/theme_controller.dart';
import 'screens/splash_screen.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiConfig.init();
  await ThemeController.instance.init();
  await NotificationService.instance.init();
  runApp(const SarawakDengueApp());
}

class SarawakDengueApp extends StatelessWidget {
  final bool hasSession;

  const SarawakDengueApp({super.key, this.hasSession = false});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        return MaterialApp(
          title: 'Sarawak Dengue Guard',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeController.instance.themeMode,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: const SplashScreen(),
        );
      },
    );
  }
}