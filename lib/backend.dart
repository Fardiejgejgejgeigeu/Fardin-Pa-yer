import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class BackendException implements Exception {
  final String message;
  BackendException(this.message);
  @override
  String toString() => message;
}

class BackendConfig {
  final String url;
  final String anonKey;
  const BackendConfig({required this.url, required this.anonKey});
  bool get isValid => url.trim().isNotEmpty && anonKey.trim().isNotEmpty;
}

class Backend {
  static const _kUrl = 'supabase_url';
  static const _kKey = 'supabase_anon_key';
  static const _kToken = 'backend_access_token';
  static const _kRefresh = 'backend_refresh_token';
  static const _kUserId = 'backend_user_id';
  static const _kEmail = 'backend_user_email';

  static Future<BackendConfig> config() async {
    final prefs = await SharedPreferences.getInstance();
    var url = (prefs.getString(_kUrl) ?? '').trim();
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    return BackendConfig(url: url, anonKey: (prefs.getString(_kKey) ?? '').trim());
  }

  static Future<bool> isEnabled() async => (await config()).isValid;

  static Future<void> saveConfig(String url, String key) async {
    final prefs = await SharedPreferences.getInstance();
    var u = url.trim();
    if (u.endsWith('/')) u = u.substring(0, u.length - 1);
    await prefs.setString(_kUrl, u);
    await prefs.setString(_kKey, key.trim());
  }

  static Future<String?> accessToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kToken);
  }

  static Future<String?> refreshToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kRefresh);
  }

  static Future<String?> userId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kUserId);
  }

  static Future<String?> email() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kEmail);
  }

  static Future<bool> hasSession() async {
    final token = await accessToken();
    final uid = await userId();
    return token != null && token.isNotEmpty && uid != null && uid.isNotEmpty;
  }

  static Future<void> _storeSession(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final token = data['access_token']?.toString();
    final refresh = data['refresh_token']?.toString();
    final user = data['user'];
    final uid = user is Map ? user['id']?.toString() : null;
    final mail = user is Map ? user['email']?.toString() : null;
    if (token != null && token.isNotEmpty) await prefs.setString(_kToken, token);
    if (refresh != null && refresh.isNotEmpty) await prefs.setString(_kRefresh, refresh);
    if (uid != null && uid.isNotEmpty) await prefs.setString(_kUserId, uid);
    if (mail != null && mail.isNotEmpty) await prefs.setString(_kEmail, mail);
  }

  static Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kToken);
    await prefs.remove(_kRefresh);
    await prefs.remove(_kUserId);
    await prefs.remove(_kEmail);
  }

  static String _authError(String msg, int status) {
    final lower = msg.toLowerCase();
    if (lower.contains('invalid login credentials')) return 'ایمیل یا رمز عبور درست نیست.';
    if (lower.contains('already registered') || lower.contains('already been registered')) return 'این ایمیل قبلاً ثبت شده است؛ وارد شو.';
    if (lower.contains('password')) return 'رمز عبور باید حداقل ۶ حرف باشد.';
    if (lower.contains('email')) return 'ایمیل درست وارد نشده یا تأیید نشده است.';
    if (lower.contains('rate limit') || status == 429) return 'درخواست‌ها زیاد شد؛ کمی بعد دوباره امتحان کن.';
    if (status == 422) return 'اطلاعات وارد شده کامل نیست.';
    return 'ورود انجام نشد (${status}).';
  }

  static Future<Map<String, dynamic>> _authPost(String path, Map<String, dynamic> body) async {
    final cfg = await config();
    if (!cfg.isValid) throw BackendException('بک‌اند تنظیم نشده است.');
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('${cfg.url}/auth/v1/$path'),
            headers: {'apikey': cfg.anonKey, 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw BackendException('اتصال به سرور برقرار نشد. اینترنت را بررسی کن.');
    }
    var data = <String, dynamic>{};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode >= 400) {
      final msg = (data['error_description'] ?? data['msg'] ?? data['message'] ?? data['error'] ?? '').toString();
      throw BackendException(_authError(msg, res.statusCode));
    }
    return data;
  }

  static Future<Map<String, dynamic>> signUp({required String email, required String password, required String name}) async {
    final data = await _authPost('signup', {
      'email': email,
      'password': password,
      'data': {'name': name},
    });
    if (data['access_token'] != null) await _storeSession(data);
    return data;
  }

  static Future<void> signIn({required String email, required String password}) async {
    final data = await _authPost('token?grant_type=password', {'email': email, 'password': password});
    if (data['access_token'] == null) throw BackendException('ورود انجام نشد.');
    await _storeSession(data);
  }

  static Future<bool> refreshSession() async {
    final refresh = await refreshToken();
    if (refresh == null || refresh.isEmpty) return false;
    final cfg = await config();
    if (!cfg.isValid) return false;
    try {
      final res = await http
          .post(
            Uri.parse('${cfg.url}/auth/v1/token?grant_type=refresh_token'),
            headers: {'apikey': cfg.anonKey, 'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refresh}),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode >= 400) return false;
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['access_token'] != null) {
        await _storeSession(Map<String, dynamic>.from(decoded));
        return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<dynamic> _rest(String method, String path, {Map<String, dynamic>? body, Map<String, String>? query}) async {
    final cfg = await config();
    if (!cfg.isValid) throw BackendException('بک‌اند تنظیم نشده است.');
    final token = await accessToken();
    if (token == null || token.isEmpty) throw BackendException('ابتدا وارد حساب کاربری شو.');
    var uri = Uri.parse('${cfg.url}/rest/v1/$path');
    if (query != null && query.isNotEmpty) uri = uri.replace(queryParameters: query);
    final headers = <String, String>{
      'apikey': cfg.anonKey,
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      if (method == 'POST') 'Prefer': 'return=representation',
    };

    Future<http.Response> send() {
      switch (method) {
        case 'POST':
          return http.post(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        case 'PATCH':
          return http.patch(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        case 'DELETE':
          return http.delete(uri, headers: headers, body: body == null ? null : jsonEncode(body));
        default:
          return http.get(uri, headers: headers);
      }
    }

    http.Response res;
    try {
      res = await send().timeout(const Duration(seconds: 25));
    } catch (_) {
      throw BackendException('اتصال به سرور برقرار نشد.');
    }
    if (res.statusCode == 401) {
      final refreshed = await refreshSession();
      if (refreshed) {
        final newToken = await accessToken();
        headers['Authorization'] = 'Bearer ${newToken ?? ''}';
        try {
          res = await send().timeout(const Duration(seconds: 25));
        } catch (_) {
          throw BackendException('اتصال به سرور برقرار نشد.');
        }
      }
    }
    if (res.statusCode >= 400) {
      String msg = 'خطای سرور (${res.statusCode})';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          msg = (decoded['message'] ?? decoded['details'] ?? decoded['hint'] ?? msg).toString();
        }
      } catch (_) {}
      if (res.statusCode == 401 || res.statusCode == 403) {
        msg = 'اجازهٔ این کار را نداری یا نشست منقضی شده است.';
      }
      throw BackendException(msg);
    }
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> _rows(String path, {Map<String, String>? query}) async {
    final data = await _rest('GET', path, query: query);
    final out = <Map<String, dynamic>>[];
    if (data is List) {
      for (final item in data) {
        if (item is Map) out.add(Map<String, dynamic>.from(item));
      }
    }
    return out;
  }

  static Future<void> submitPaymentRequest({required String userName}) async {
    await _rest('POST', 'rpc/submit_payment_request', body: {'user_name': userName});
  }

  static Future<List<Map<String, dynamic>>> allRequests() => _rows('payment_requests', query: {'select': '*', 'order': 'created_at.desc'});

  static Future<List<Map<String, dynamic>>> allAccess() => _rows('access', query: {'select': 'user_id,expires_at'});

  static Future<List<Map<String, dynamic>>> allProfiles() => _rows('profiles', query: {'select': 'id,name', 'order': 'created_at.asc'});

  static Future<void> approveRequest(int id) async {
    await _rest('POST', 'rpc/approve_payment_request', body: {'req_id': id});
  }

  static Future<void> rejectRequest(int id) async {
    await _rest('POST', 'rpc/reject_payment_request', body: {'req_id': id});
  }

  static Future<void> grantMonth(String userId) async {
    await _rest('POST', 'rpc/admin_grant_month', body: {'target': userId});
  }

  static Future<void> revokeAccess(String userId) async {
    await _rest('POST', 'rpc/admin_revoke_access', body: {'target': userId});
  }

  static Future<void> deleteUser(String userId) async {
    await _rest('POST', 'rpc/admin_delete_user', body: {'target': userId});
  }
}
