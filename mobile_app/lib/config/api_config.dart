import 'package:shared_preferences/shared_preferences.dart';

class ApiConfig {
  static const String emulatorUrl = 'http://10.0.2.2:8000';
  static const String usbLocalUrl = 'http://127.0.0.1:8000';
  static const String ngrokUrl =
      'https://juliette-unattempted-tammara.ngrok-free.dev';

  static const String _prefKey = 'selected_server_url';
  static String baseUrl = ngrokUrl;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    // Force fixed ngrok domain for real-device APK builds
    baseUrl = ngrokUrl;
    await prefs.setString(_prefKey, ngrokUrl);
  }

  static Future<void> setBaseUrl(String url) async {
    baseUrl = url;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, url);
  }

  static Map<String, String> headers({String? token, bool isJson = true}) {
    final map = <String, String>{
      'ngrok-skip-browser-warning': 'true',
      'Accept': 'application/json',
    };
    if (isJson) {
      map['Content-Type'] = 'application/json';
    }
    if (token != null && token.isNotEmpty) {
      map['Authorization'] = 'Bearer $token';
    }
    return map;
  }
}