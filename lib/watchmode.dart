import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class WatchmodeException implements Exception {
  final String message;
  WatchmodeException(this.message);
  @override
  String toString() => message;
}

class WatchSource {
  final String name;
  final String type;
  final String url;
  const WatchSource({required this.name, required this.type, required this.url});

  String get typeLabel {
    switch (type) {
      case 'sub':
        return 'اشتراکی';
      case 'free':
        return 'رایگان';
      case 'rent':
        return 'کرایه';
      case 'purchase':
        return 'خرید';
      case 'tve':
        return 'اشتراک تلویزیون';
      default:
        return 'پخش';
    }
  }
}

class Watchmode {
  static const _base = 'https://api.watchmode.com/v1';
  static const prefsKey = 'watchmode_api_key';
  static const region = 'US';

  static Future<String> apiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(prefsKey) ?? '').trim();
  }

  static Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, key.trim());
  }

  static Future<http.Response> _get(String url, String key) async {
    try {
      return await http.get(Uri.parse(url), headers: {'X-API-Key': key}).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw WatchmodeException('اتصال به Watchmode برقرار نشد. اینترنت را بررسی کن.');
    }
  }

  static Future<List<WatchSource>> sources(String key, {required int tmdbId, required String mediaType}) async {
    final field = mediaType == 'tv' ? 'tmdb_tv_id' : 'tmdb_movie_id';
    final searchRes = await _get('$_base/search/?search_field=$field&search_value=$tmdbId', key);
    if (searchRes.statusCode == 401 || searchRes.statusCode == 403) {
      throw WatchmodeException('کلید API Watchmode درست نیست.');
    }
    if (searchRes.statusCode == 429) {
      throw WatchmodeException('سهمیهٔ درخواست‌های Watchmode پر شده است؛ کمی بعد دوباره امتحان کن.');
    }
    if (searchRes.statusCode != 200) {
      throw WatchmodeException('جست‌وجو در Watchmode انجام نشد (${searchRes.statusCode}).');
    }
    int? watchId;
    try {
      final body = jsonDecode(searchRes.body);
      if (body is Map) {
        final titleResults = body['title_results'];
        if (titleResults is List) {
          for (final t in titleResults) {
            if (t is Map && t['id'] != null) {
              watchId = (t['id'] as num?)?.toInt();
              break;
            }
          }
        }
      }
    } catch (_) {
      throw WatchmodeException('پاسخ Watchmode قابل خواندن نبود.');
    }
    if (watchId == null) return [];

    final srcRes = await _get('$_base/title/$watchId/sources/?regions=$region', key);
    if (srcRes.statusCode == 401 || srcRes.statusCode == 403) {
      throw WatchmodeException('کلید API Watchmode درست نیست.');
    }
    if (srcRes.statusCode == 404) return [];
    if (srcRes.statusCode != 200) {
      throw WatchmodeException('فهرست سرویس‌های پخش گرفته نشد (${srcRes.statusCode}).');
    }
    final out = <WatchSource>[];
    try {
      final decoded = jsonDecode(srcRes.body);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is! Map) continue;
          final name = (item['name'] ?? '').toString().trim();
          final type = (item['type'] ?? '').toString().trim();
          var url = (item['web_url'] ?? '').toString().trim();
          if (url.isEmpty) url = (item['ios_url'] ?? item['android_url'] ?? '').toString().trim();
          if (name.isEmpty || url.isEmpty) continue;
          out.add(WatchSource(name: name, type: type, url: url));
        }
      }
    } catch (_) {
      throw WatchmodeException('فهرست سرویس‌های پخش قابل خواندن نبود.');
    }
    final seen = <String>{};
    final unique = <WatchSource>[];
    for (final s in out) {
      if (seen.add('${s.name}|${s.type}')) unique.add(s);
    }
    return unique;
  }
}
