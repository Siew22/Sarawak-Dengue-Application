import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/models.dart';

class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const _tokenKey = 'jwt_token';
  String? token;
  UserProfile? currentUser;

  final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

  void notifyDataChanged() {
    dataVersion.value++;
  }

  Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString(_tokenKey);
    if (savedToken == null || savedToken.isEmpty) return false;
    token = savedToken;
    try {
      final data = await _get('/api/auth/me');
      currentUser =
          UserProfile.fromJson(data['user'] as Map<String, dynamic>);
      return true;
    } catch (_) {
      await logout();
      return false;
    }
  }

  Future<void> _saveToken(String jwt) async {
    token = jwt;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, jwt);
  }

  Future<void> logout() async {
    token = null;
    currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  Map<String, dynamic> _decodeResponse(http.Response res) {
    final body = res.body.trimLeft();
    if (body.startsWith('<!DOCTYPE') || body.startsWith('<html')) {
      throw Exception(
          'Received HTML from ngrok/server. Check that FastAPI or Docker is running.');
    }
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return decoded as Map<String, dynamic>;
    }
    final detail = decoded is Map
        ? (decoded['detail']?.toString() ?? 'Request failed')
        : 'Request failed';
    throw Exception(detail);
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final res = await http
        .get(uri, headers: ApiConfig.headers(token: token))
        .timeout(const Duration(seconds: 12));
    return _decodeResponse(res);
  }

  Future<Map<String, dynamic>> _post(
      String path, Map<String, dynamic> body) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final res = await http
        .post(uri,
            headers: ApiConfig.headers(token: token), body: jsonEncode(body))
        .timeout(const Duration(seconds: 12));
    return _decodeResponse(res);
  }  Future<List<CommunityTaskItem>> fetchCommunityTasks({String? district}) async {
    final q = (district != null && district != 'All')
        ? '?district=${Uri.encodeComponent(district)}'
        : '';
    final data = await _get('/api/tasks$q');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => CommunityTaskItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> rsvpCommunityTask(int taskId, String response) async {
    final res = await _post('/api/tasks/$taskId/rsvp', {'response': response});
    notifyDataChanged();
    return res;
  }

  Future<Map<String, dynamic>> claimCommunityTask(int taskId) async {
    final res = await _post('/api/tasks/$taskId/claim', {});
    notifyDataChanged();
    return res;
  }

  Future<Map<String, dynamic>> submitTaskCompletion({
    required int taskId,
    required String notes,
    String? photoPath,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/tasks/$taskId/submit');
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(ApiConfig.headers(token: token, isJson: false));
    req.fields['completion_notes'] = notes;

    if (photoPath != null && photoPath.isNotEmpty) {
      final lower = photoPath.toLowerCase();
      final sub = lower.endsWith('.png') ? 'png' : 'jpeg';
      req.files.add(await http.MultipartFile.fromPath(
        'photo',
        photoPath,
        contentType: MediaType('image', sub),
      ));
    }

    final streamed = await req.send().timeout(const Duration(seconds: 20));
    final res = await http.Response.fromStream(streamed);
    final decoded = _decodeResponse(res);
    notifyDataChanged();
    return decoded;
  }

  Future<List<AdminTaskItem>> adminFetchCommunityTasks() async {
    final data = await _get('/api/admin/tasks');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => AdminTaskItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> adminCreateCommunityTask({
    required String title,
    required String district,
    required String description,
    String priority = 'normal',
    String? assignedToUsername,
    String? scheduledAt,
    String? bannerPhotoPath,
    String? pdfPath,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/admin/tasks');
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(ApiConfig.headers(token: token, isJson: false));
    req.fields['title'] = title;
    req.fields['target_district'] = district;
    req.fields['description'] = description;
    req.fields['priority'] = priority;
    if (assignedToUsername != null && assignedToUsername.isNotEmpty) {
      req.fields['assigned_to_username'] = assignedToUsername;
    }
    if (scheduledAt != null && scheduledAt.isNotEmpty) {
      req.fields['scheduled_at'] = scheduledAt;
    }

    if (bannerPhotoPath != null && bannerPhotoPath.isNotEmpty) {
      final lower = bannerPhotoPath.toLowerCase();
      final sub = lower.endsWith('.png') ? 'png' : 'jpeg';
      req.files.add(await http.MultipartFile.fromPath(
        'banner_photo',
        bannerPhotoPath,
        contentType: MediaType('image', sub),
      ));
    }
    if (pdfPath != null && pdfPath.isNotEmpty) {
      req.files.add(await http.MultipartFile.fromPath('attachment_pdf', pdfPath, contentType: MediaType('application', 'pdf')));
    }

    final streamed = await req.send().timeout(const Duration(seconds: 25));
    final res = await http.Response.fromStream(streamed);
    final decoded = _decodeResponse(res);
    notifyDataChanged();
    return decoded;
  }

  Future<Map<String, dynamic>> adminApproveCommunityTask(int taskId) async {
    final res = await _post('/api/admin/tasks/$taskId/approve', {});
    notifyDataChanged();
    return res;
  }


  Future<Map<String, dynamic>> checkHealth() => _get('/api/health');

  Future<Map<String, dynamic>> fetchAiQuota() => _get('/api/ai/quota');

  Future<Map<String, dynamic>> askAiAdvisor(String question) =>
      _post('/api/ai/ask', {'question': question});

  Future<Map<String, dynamic>> fetchWallet() => _get('/api/wallet/me');

  Future<Map<String, dynamic>> topUpWallet({
    required double amount,
    required String method,
    String? cardLast4,
    String? note,
  }) =>
      _post('/api/wallet/topup', {
        'amount_myr': amount,
        'payment_method': method,
        if (cardLast4 != null && cardLast4.isNotEmpty) 'card_last4': cardLast4,
        if (note != null && note.isNotEmpty) 'note': note,
      });

  Future<Map<String, dynamic>> payGuardPro({
    required String method,
    String? cardLast4,
  }) async {
    final data = await _post('/api/wallet/pay-pro', {
      'payment_method': method,
      if (cardLast4 != null && cardLast4.isNotEmpty) 'card_last4': cardLast4,
    });
    if (data['user'] is Map<String, dynamic>) {
      currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    }
    notifyDataChanged();
    return data;
  }

  Future<UserProfile> cancelGuardPro() async {
    final data = await _post('/api/subscriptions/cancel-pro', {});
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    notifyDataChanged();
    return currentUser!;
  }

  Future<UserProfile> subscribeGuardPro() async {
    final data = await _post('/api/subscriptions/subscribe-pro', {});
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    notifyDataChanged();
    return currentUser!;
  }

  Future<HomeKitSubscription?> fetchMyHomeKit() async {
    final data = await _get('/api/subscriptions/my-kit');
    if (data['has_subscription'] == true && data['subscription'] != null) {
      return HomeKitSubscription.fromJson(data['subscription'] as Map<String, dynamic>);
    }
    return null;
  }

  Future<Map<String, dynamic>> subscribeHomeKit({
    required String name,
    required String phone,
    required String address,
    required String district,
  }) async {
    final res = await _post('/api/subscriptions/subscribe-kit', {
      'delivery_name': name,
      'phone_number': phone,
      'delivery_address': address,
      'district': district,
    });
    notifyDataChanged();
    return res;
  }

  Future<String> createAuditPdfLink() async {
    final data = await _post('/api/admin/official-audit-report/pdf-link', {});
    return data['download_path']?.toString() ?? '';
  }

  Future<Map<String, dynamic>> emailAuditPdfReport(String recipientEmail) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/admin/official-audit-report/email');
    final res = await http
        .post(
          uri,
          headers: ApiConfig.headers(token: token),
          body: jsonEncode({'recipient_email': recipientEmail.trim()}),
        )
        .timeout(const Duration(seconds: 35));
    return _decodeResponse(res);
  }

  Future<Map<String, dynamic>> fetchOfficialAuditReport() =>
      _get('/api/admin/official-audit-report');

  Future<FinancialRoiSummary> fetchAdminFinancialRoi() async {
    final data = await _get('/api/admin/financial-roi');
    return FinancialRoiSummary.fromJson(data);
  }

  Future<AnalyticsSummaryData> fetchAnalyticsSummary() async {
    final data = await _get('/api/analytics/summary');
    return AnalyticsSummaryData.fromJson(data);
  }

  Future<List<String>> fetchDistricts() async {
    final data = await _get('/api/districts');
    return (data['districts'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
  }

  Future<UserProfile> login(String identifier, String password) async {
    final data = await _post('/api/auth/login', {
      'username_or_email': identifier,
      'password': password,
    });
    await _saveToken(data['access_token'] as String);
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    return currentUser!;
  }

  Future<Map<String, dynamic>> sendRegisterPin({
    required String username,
    required String email,
    required String password,
    required String district,
  }) =>
      _post('/api/auth/register/send-pin', {
        'username': username,
        'email': email,
        'password': password,
        'registered_district': district,
      });

  Future<UserProfile> register({
    required String username,
    required String email,
    required String password,
    required String district,
    required String otpCode,
  }) async {
    final data = await _post('/api/auth/register', {
      'username': username,
      'email': email,
      'password': password,
      'registered_district': district,
      'otp_code': otpCode,
    });
    await _saveToken(data['access_token'] as String);
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    return currentUser!;
  }

  Future<Map<String, dynamic>> forgotUsername(String email) =>
      _post('/api/auth/forgot-username', {
        'email': email,
      });

  Future<Map<String, dynamic>> forgotPassword(String usernameOrEmail) =>
      _post('/api/auth/forgot-password', {
        'username_or_email': usernameOrEmail,
      });

  Future<Map<String, dynamic>> resetPassword(
          String usernameOrEmail, String otpCode, String newPassword) =>
      _post('/api/auth/reset-password', {
        'username_or_email': usernameOrEmail,
        'otp_code': otpCode,
        'new_password': newPassword,
      });

  Future<Map<String, dynamic>> validateChangePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) =>
      _post('/api/auth/change-password/validate', {
        'email': email,
        'current_password': currentPassword,
        'new_password': newPassword,
      });

  Future<Map<String, dynamic>> sendChangePasswordPin({
    required String email,
    required String currentPassword,
  }) =>
      _post('/api/auth/change-password/send-pin', {
        'email': email,
        'current_password': currentPassword,
      });

  Future<Map<String, dynamic>> confirmChangePassword({
    required String currentPassword,
    required String otpCode,
    required String newPassword,
  }) =>
      _post('/api/auth/change-password/confirm', {
        'current_password': currentPassword,
        'otp_code': otpCode,
        'new_password': newPassword,
      });

  Future<UserProfile> uploadAvatar(String photoPath) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/auth/avatar');
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(ApiConfig.headers(token: token, isJson: false));
    final lower = photoPath.toLowerCase();
    final sub = lower.endsWith('.png') ? 'png' : lower.endsWith('.webp') ? 'webp' : 'jpeg';
    req.files.add(await http.MultipartFile.fromPath(
      'avatar',
      photoPath,
      contentType: MediaType('image', sub),
    ));
    final streamed = await req.send().timeout(const Duration(seconds: 20));
    final res = await http.Response.fromStream(streamed);
    final decoded = _decodeResponse(res);
    currentUser = UserProfile.fromJson(decoded['user'] as Map<String, dynamic>);
    notifyDataChanged();
    return currentUser!;
  }

  Future<UserProfile> updateProfile({
    String? newUsername,
    String? registeredDistrict,
    String? currentPassword,
    String? newPassword,
  }) async {
    final body = <String, dynamic>{};
    if (newUsername != null && newUsername.trim().isNotEmpty) {
      body['new_username'] = newUsername.trim();
    }
    if (registeredDistrict != null && registeredDistrict.isNotEmpty) {
      body['registered_district'] = registeredDistrict;
    }
    if (newPassword != null && newPassword.isNotEmpty) {
      body['current_password'] = currentPassword ?? '';
      body['new_password'] = newPassword;
    }
    final data = await _post('/api/auth/profile', body);
    await _saveToken(data['access_token'] as String);
    currentUser = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
    return currentUser!;
  }

  Future<({List<DistrictRisk> districts, List<AnonymizedPin> pins})>
      fetchMapRiskSummary() async {
    final data = await _get('/api/map/risk-summary');
    final districts = (data['districts'] as List<dynamic>? ?? [])
        .map((e) => DistrictRisk.fromJson(e as Map<String, dynamic>))
        .toList();
    final pins = (data['anonymized_pins'] as List<dynamic>? ?? [])
        .map((e) => AnonymizedPin.fromJson(e as Map<String, dynamic>))
        .toList();
    return (districts: districts, pins: pins);
  }

  Future<List<FacilityItem>> fetchFacilities() async {
    final data = await _get('/api/facilities');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => FacilityItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<RegionAlert> fetchMyRegionAlert({double? lat, double? lon}) async {
    final query = (lat != null && lon != null) ? '?lat=$lat&lon=$lon' : '';
    final data = await _get('/api/alerts/my-region$query');
    return RegionAlert.fromJson(data);
  }

  Future<List<HazardReport>> fetchPublicReports({String? district}) async {
    final q = (district != null && district != 'All')
        ? '?district=${Uri.encodeComponent(district)}'
        : '';
    final data = await _get('/api/reports$q');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => HazardReport.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> submitHazardReport({
    required String district,
    required String title,
    required String description,
    required double latitude,
    required double longitude,
    String? photoPath,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/reports');
    final req = http.MultipartRequest('POST', uri);
    req.headers.addAll(ApiConfig.headers(token: token, isJson: false));
    req.fields['district'] = district;
    req.fields['title'] = title;
    req.fields['description'] = description;
    req.fields['latitude'] = latitude.toString();
    req.fields['longitude'] = longitude.toString();

    if (photoPath != null && photoPath.isNotEmpty) {
      final lower = photoPath.toLowerCase();
      final sub = lower.endsWith('.png')
          ? 'png'
          : lower.endsWith('.webp')
              ? 'webp'
              : 'jpeg';
      req.files.add(await http.MultipartFile.fromPath(
        'photo',
        photoPath,
        contentType: MediaType('image', sub),
      ));
    }

    final streamed = await req.send().timeout(const Duration(seconds: 20));
    final res = await http.Response.fromStream(streamed);
    final decoded = _decodeResponse(res);
    notifyDataChanged();
    return decoded;
  }

  Future<
      ({
        bool isLocked,
        int commentCount,
        int maxComments,
        List<ReportComment> items
      })> fetchComments(int reportId) async {
    final data = await _get('/api/reports/$reportId/comments');
    final items = (data['items'] as List<dynamic>? ?? [])
        .map((e) => ReportComment.fromJson(e as Map<String, dynamic>))
        .toList();
    return (
      isLocked: data['is_locked'] == true,
      commentCount: (data['comment_count'] as num?)?.toInt() ?? items.length,
      maxComments: (data['max_comments'] as num?)?.toInt() ?? 5,
      items: items,
    );
  }

  Future<Map<String, dynamic>> addComment(int reportId, String text) async {
    final res = await _post(
        '/api/reports/$reportId/comments', {'comment_text': text});
    notifyDataChanged();
    return res;
  }

  Future<Map<String, dynamic>> flagFakeReport(
      int reportId, String reason) async {
    final res =
        await _post('/api/reports/$reportId/flag', {'reason': reason});
    notifyDataChanged();
    return res;
  }

  Future<List<NewsItem>> fetchNews() async {
    final data = await _get('/api/news');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => NewsItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<DengueResource>> fetchDengueResources() async {
    final data = await _get('/api/dengue-info');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => DengueResource.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<PreventionGuideline>> fetchGuidelines() async {
    final data = await _get('/api/prevention-guidelines');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => PreventionGuideline.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<AdminReportItem>> adminFetchReports() async {
    final data = await _get('/api/admin/reports');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => AdminReportItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<AbuseFlagItem>> adminFetchFlags() async {
    final data = await _get('/api/admin/flags');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => AbuseFlagItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ManagedUserItem>> adminFetchUsers() async {
    final data = await _get('/api/admin/users');
    return (data['items'] as List<dynamic>? ?? [])
        .map((e) => ManagedUserItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> adminSetUserRole(
          String usernameOrEmail, String role) =>
      _post('/api/admin/users/set-role', {
        'username_or_email': usernameOrEmail,
        'role': role,
      });

  Future<Map<String, dynamic>> adminModerate(
      int reportId, String action) async {
    final res = await _post(
        '/api/admin/reports/$reportId/moderate', {'action': action});
    notifyDataChanged();
    return res;
  }

  Future<RlDashboardData> adminFetchRlDashboard() async {
    final data = await _get('/api/admin/rl-dashboard');
    return RlDashboardData.fromJson(data);
  }

  Future<Map<String, dynamic>> adminSyncWebNews() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/admin/sync-web-news');
    final res = await http
        .post(uri, headers: ApiConfig.headers(token: token))
        .timeout(const Duration(seconds: 45));
    final decoded = _decodeResponse(res);
    notifyDataChanged();
    return decoded;
  }

  Future<Map<String, dynamic>> adminRunRlStep() async {
    final res = await _post('/api/admin/rl-step', {});
    notifyDataChanged();
    return res;
  }

  Future<Map<String, dynamic>> adminRetrainModel() async {
    final res = await _post('/api/admin/retrain-model', {});
    notifyDataChanged();
    return res;
  }
}