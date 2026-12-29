import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'admin_panel.dart';
import 'backend.dart';
import 'backup.dart';
import 'glass.dart';
import 'lock_screen.dart';
import 'theme.dart';
import 'watchmode.dart';

class TmdbException implements Exception {
  final String message;
  TmdbException(this.message);
  @override
  String toString() => message;
}

class TmdbResult {
  final int id;
  final String mediaType;
  final String title;
  final String? posterPath;
  final String date;
  final String overview;
  final double rating;
  final double popularity;
  const TmdbResult({
    required this.id,
    required this.mediaType,
    required this.title,
    this.posterPath,
    this.date = '',
    this.overview = '',
    this.rating = 0,
    this.popularity = 0,
  });

  String get year => date.length >= 4 ? date.substring(0, 4) : '';
  String get kindLabel => mediaType == 'tv' ? 'سریال' : 'فیلم';

  factory TmdbResult.fromJson(Map<String, dynamic> j, String mediaType) => TmdbResult(
        id: (j['id'] as num?)?.toInt() ?? 0,
        mediaType: mediaType,
        title: ((mediaType == 'tv' ? (j['name'] ?? j['original_name']) : (j['title'] ?? j['original_title'])) ?? '').toString(),
        posterPath: j['poster_path'] as String?,
        date: ((mediaType == 'tv' ? j['first_air_date'] : j['release_date']) ?? '').toString(),
        overview: (j['overview'] ?? '').toString(),
        rating: (j['vote_average'] as num?)?.toDouble() ?? 0,
        popularity: (j['popularity'] as num?)?.toDouble() ?? 0,
      );
}

class TmdbDetails {
  final int id;
  final String mediaType;
  final String title;
  final String? posterPath;
  final String date;
  final List<String> genres;
  final String overview;
  final double rating;
  final int? runtime;
  final List<String> cast;
  final List<String> directors;
  const TmdbDetails({
    required this.id,
    required this.mediaType,
    required this.title,
    this.posterPath,
    this.date = '',
    this.genres = const [],
    this.overview = '',
    this.rating = 0,
    this.runtime,
    this.cast = const [],
    this.directors = const [],
  });

  String get year => date.length >= 4 ? date.substring(0, 4) : '';
  String get kindLabel => mediaType == 'tv' ? 'سریال' : 'فیلم';
}

class Tmdb {
  static const _base = 'https://api.themoviedb.org/3';
  static const _imageBase = 'https://image.tmdb.org/t/p/w500';
  static const prefsKey = 'tmdb_api_key';

  static Future<String> apiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(prefsKey) ?? '').trim();
  }

  static Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, key.trim());
  }

  static String imageUrl(String? path) => (path == null || path.isEmpty) ? '' : '$_imageBase$path';

  static Future<List<TmdbResult>> search(String key, String query) async {
    final enc = Uri.encodeQueryComponent(query.trim());
    final results = <TmdbResult>[];
    String? failure;
    for (final type in ['movie', 'tv']) {
      final uri = Uri.parse('$_base/search/$type?api_key=${Uri.encodeQueryComponent(key)}&query=$enc&include_adult=false');
      http.Response res;
      try {
        res = await http.get(uri).timeout(const Duration(seconds: 20));
      } catch (_) {
        throw TmdbException('اتصال به TMDB برقرار نشد. اینترنت را بررسی کن.');
      }
      if (res.statusCode == 401) throw TmdbException('کلید API درست نیست. کلید را در تنظیمات بررسی کن.');
      if (res.statusCode != 200) {
        failure = 'خطای TMDB (${res.statusCode})';
        continue;
      }
      final body = jsonDecode(res.body);
      if (body is! Map) continue;
      final list = body['results'];
      if (list is List) {
        for (final item in list) {
          if (item is Map) results.add(TmdbResult.fromJson(Map<String, dynamic>.from(item), type));
        }
      }
    }
    if (results.isEmpty && failure != null) throw TmdbException(failure);
    results.sort((a, b) => b.popularity.compareTo(a.popularity));
    return results;
  }

  static Future<TmdbDetails> details(String key, String mediaType, int id) async {
    final uri = Uri.parse('$_base/$mediaType/$id?api_key=${Uri.encodeQueryComponent(key)}&append_to_response=credits');
    http.Response res;
    try {
      res = await http.get(uri).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw TmdbException('اتصال به TMDB برقرار نشد. اینترنت را بررسی کن.');
    }
    if (res.statusCode == 401) throw TmdbException('کلید API درست نیست.');
    if (res.statusCode != 200) throw TmdbException('اطلاعات این عنوان از TMDB گرفته نشد (${res.statusCode}).');
    final raw = jsonDecode(res.body);
    if (raw is! Map) throw TmdbException('پاسخ TMDB قابل خواندن نبود.');
    final j = Map<String, dynamic>.from(raw);
    final isTv = mediaType == 'tv';

    final genres = <String>[];
    final genresRaw = j['genres'];
    if (genresRaw is List) {
      for (final g in genresRaw) {
        if (g is Map && g['name'] != null) genres.add(g['name'].toString());
      }
    }

    final cast = <String>[];
    final credits = j['credits'];
    if (credits is Map) {
      final castRaw = credits['cast'];
      if (castRaw is List) {
        for (final c in castRaw.take(12)) {
          if (c is Map && c['name'] != null) cast.add(c['name'].toString());
        }
      }
    }

    final directors = <String>[];
    if (isTv) {
      final createdBy = j['created_by'];
      if (createdBy is List) {
        for (final c in createdBy) {
          if (c is Map && c['name'] != null) directors.add(c['name'].toString());
        }
      }
    }
    if (directors.isEmpty && credits is Map) {
      final crewRaw = credits['crew'];
      if (crewRaw is List) {
        for (final c in crewRaw) {
          if (c is Map && c['job'] == 'Director' && c['name'] != null) directors.add(c['name'].toString());
        }
      }
    }

    int? runtime;
    if (!isTv && j['runtime'] is num) runtime = (j['runtime'] as num).toInt();
    if (isTv && j['episode_run_time'] is List && (j['episode_run_time'] as List).isNotEmpty) {
      final first = (j['episode_run_time'] as List).first;
      if (first is num) runtime = first.toInt();
    }

    return TmdbDetails(
      id: id,
      mediaType: mediaType,
      title: ((isTv ? (j['name'] ?? j['original_name']) : (j['title'] ?? j['original_title'])) ?? '').toString(),
      posterPath: j['poster_path'] as String?,
      date: ((isTv ? j['first_air_date'] : j['release_date']) ?? '').toString(),
      genres: genres,
      overview: (j['overview'] ?? '').toString(),
      rating: (j['vote_average'] as num?)?.toDouble() ?? 0,
      runtime: runtime,
      cast: cast,
      directors: directors,
    );
  }
}

class _SheetGoldButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool busy;
  const _SheetGoldButton({required this.text, required this.onTap, this.busy = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: busy ? null : onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: gold,
            foregroundColor: const Color(0xFF17130B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF17130B))) : Text(text),
        ),
      );
}

class TmdbSettingsSheet extends StatefulWidget {
  const TmdbSettingsSheet({super.key});
  @override
  State<TmdbSettingsSheet> createState() => _TmdbSettingsSheetState();
}

class _TmdbSettingsSheetState extends State<TmdbSettingsSheet> {
  final controller = TextEditingController();
  final wmController = TextEditingController();
  final bgUrlController = TextEditingController();
  final bgKeyController = TextEditingController();
  final pinController = TextEditingController();
  bool loaded = false;
  bool saving = false;
  bool hasPin = false;
  bool bioSupported = false;
  bool bioEnabled = false;
  String? pinError;
  bool backupBusy = false;
  bool backupOk = true;
  String? backupMessage;

  @override
  void initState() {
    super.initState();
    Tmdb.apiKey().then((k) {
      if (mounted) {
        setState(() {
          controller.text = k;
          loaded = true;
        });
      }
    });
    Watchmode.apiKey().then((k) {
      if (mounted) wmController.text = k;
    });
    Backend.config().then((cfg) {
      if (mounted) {
        bgUrlController.text = cfg.url;
        bgKeyController.text = cfg.anonKey;
      }
    });
    AppLock.isEnabled().then((v) {
      if (mounted) setState(() => hasPin = v);
    });
    AppLock.biometricEnabled().then((v) {
      if (mounted) setState(() => bioEnabled = v);
    });
    AppLock.biometricSupported().then((v) {
      if (mounted) setState(() => bioSupported = v);
    });
  }

  @override
  void dispose() {
    controller.dispose();
    wmController.dispose();
    bgUrlController.dispose();
    bgKeyController.dispose();
    pinController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => saving = true);
    await Tmdb.setApiKey(controller.text);
    await Watchmode.setApiKey(wmController.text);
    await Backend.saveConfig(bgUrlController.text, bgKeyController.text);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _savePin() async {
    final pin = pinController.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(() => pinError = 'رمز باید دقیقاً چهار رقم باشد.');
      return;
    }
    await AppLock.setPin(pin);
    if (!mounted) return;
    setState(() {
      hasPin = true;
      pinError = null;
      pinController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رمز چهاررقمی ذخیره شد.'), backgroundColor: panel));
  }

  Future<void> _removePin() async {
    await AppLock.clearPin();
    if (!mounted) return;
    setState(() {
      hasPin = false;
      bioEnabled = false;
      pinError = null;
    });
  }

  Future<void> _toggleBio(bool value) async {
    await AppLock.setBiometric(value);
    if (mounted) setState(() => bioEnabled = value);
  }

  Future<void> _createBackup() async {
    setState(() {
      backupBusy = true;
      backupMessage = null;
    });
    final result = await BackupService.createBackup();
    if (!mounted) return;
    setState(() {
      backupBusy = false;
      backupOk = result.success;
      backupMessage = result.message;
    });
  }

  Future<void> _restoreBackup() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: panel,
        title: const Text('بازیابی از پشتیبان'),
        content: const Text('داده‌های فعلی کتابخانه، موسیقی و تنظیمات با محتوای فایل پشتیبان جایگزین می‌شوند. ادامه می‌دهی؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('لغو', style: TextStyle(color: Colors.white54))),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('بازیابی', style: TextStyle(color: gold))),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      backupBusy = true;
      backupMessage = null;
    });
    final result = await BackupService.restoreBackup();
    if (!mounted) return;
    setState(() {
      backupBusy = false;
      backupOk = result.success;
      backupMessage = result.message;
    });
    AppLock.isEnabled().then((v) {
      if (mounted) setState(() => hasPin = v);
    });
    AppLock.biometricEnabled().then((v) {
      if (mounted) setState(() => bioEnabled = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 22 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.settings_rounded, color: gold),
                SizedBox(width: 10),
                Text('تنظیمات', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 14),
            const Text('کلید API تی‌ام‌دی‌بی (TMDB)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              decoration: const InputDecoration(hintText: 'کلید API را اینجا بچسبان', prefixIcon: Icon(Icons.key_rounded)),
            ),
            const SizedBox(height: 10),
            const Text(
              'کلید رایگان را از themoviedb.org در بخش Settings ← API می‌گیری. جست‌وجوی جهانی فیلم و سریال با همین کلید کار می‌کند.',
              style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.7),
            ),
            const SizedBox(height: 16),
            const Text('کلید API والچ‌مود (Watchmode)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            TextField(
              controller: wmController,
              decoration: const InputDecoration(hintText: 'کلید Watchmode را اینجا بچسبان', prefixIcon: Icon(Icons.key_rounded)),
            ),
            const SizedBox(height: 10),
            const Text(
              'کلید رایگان از watchmode.com گرفته می‌شود؛ صفحهٔ جزئیات فیلم و سریال با همین کلید سرویس‌های پخش قانونی را نشان می‌دهد. Watchmode فقط محل تماشای قانونی را پیدا می‌کند.',
              style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.7),
            ),
            const SizedBox(height: 16),
            const Text('همگام‌سازی با بک‌اند (Supabase)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            TextField(
              controller: bgUrlController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'https://your-project.supabase.co', prefixIcon: Icon(Icons.cloud_outlined)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bgKeyController,
              decoration: const InputDecoration(hintText: 'کلید anon پروژه', prefixIcon: Icon(Icons.vpn_key_outlined)),
            ),
            const SizedBox(height: 10),
            const Text(
              'جدول‌های سرور با فایل supabase/schema.sql در مخزن ساخته می‌شوند. بعد از ذخیره، برنامه را ببند و باز کن و در صفحهٔ ورود با ایمیل و رمز وارد شو تا حساب و درخواست‌های پرداخت روی سرور همگام شوند.',
              style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.7),
            ),
            const SizedBox(height: 16),
            const Text('قفل برنامه', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            TextField(
              controller: pinController,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              decoration: InputDecoration(
                hintText: hasPin ? 'رمز جدید چهاررقمی' : 'رمز چهاررقمی',
                counterText: '',
                prefixIcon: const Icon(Icons.pin_outlined),
                suffixIcon: IconButton(
                  tooltip: 'ذخیرهٔ رمز',
                  onPressed: _savePin,
                  icon: const Icon(Icons.check_rounded, color: gold),
                ),
              ),
              onSubmitted: (_) => _savePin(),
            ),
            if (pinError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(pinError!, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11)),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Expanded(child: Text('باز کردن با اثر انگشت', style: TextStyle(fontSize: 13))),
                Switch(value: bioEnabled, activeThumbColor: gold, onChanged: (hasPin && bioSupported) ? _toggleBio : null),
              ],
            ),
            const Text(
              'این گزینه فقط در دستگاه‌هایی که اثر انگشت یا تشخیص چهره دارند فعال می‌شود. صفحهٔ قفل پس از افتتاحیه و هنگام ورود دوباره به برنامه نمایش داده می‌شود.',
              style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.7),
            ),
            if (hasPin)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _removePin,
                  child: const Text('حذف رمز برنامه', style: TextStyle(color: Color(0xFFFF8A80), fontSize: 12)),
                ),
              ),
            const SizedBox(height: 16),
            const Text('پشتیبان‌گیری و بازیابی', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            const Text(
              'کتابخانهٔ ویدیو، علاقه‌مندی‌ها، ادامهٔ تماشا، فهرست موسیقی، آمار تماشا و تنظیمات در یک فایل ذخیره می‌شود و در دستگاه دیگر قابل بازیابی است.',
              style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.7),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: backupBusy ? null : _createBackup,
                      icon: const Icon(Icons.backup_outlined, color: gold, size: 18),
                      label: const Text('ساخت فایل پشتیبان', style: TextStyle(color: gold, fontSize: 12)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: gold), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: backupBusy ? null : _restoreBackup,
                      icon: const Icon(Icons.restore_rounded, color: Colors.white70, size: 18),
                      label: const Text('بازیابی از فایل', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white24), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    ),
                  ),
                ),
              ],
            ),
            if (backupMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  backupMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: backupOk ? const Color(0xFF8BC8A0) : const Color(0xFFFF8A80), fontSize: 12, height: 1.7),
                ),
              ),
            const SizedBox(height: 10),
            _SheetGoldButton(text: 'ذخیرهٔ کلید', busy: saving || !loaded, onTap: _save),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: () {
                  final navigator = Navigator.of(context);
                  Navigator.pop(context);
                  navigator.push(MaterialPageRoute(builder: (_) => const AdminPanelPage()));
                },
                icon: const Icon(Icons.admin_panel_settings_outlined, color: gold, size: 20),
                label: const Text('پنل مدیریت پرداخت‌ها و کاربران', style: TextStyle(color: gold, fontSize: 13)),
                style: OutlinedButton.styleFrom(side: const BorderSide(color: gold), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool?> showTmdbSettings(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: panel,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const TmdbSettingsSheet(),
  );
}

class TmdbSearchPage extends StatefulWidget {
  final String? initialQuery;
  const TmdbSearchPage({super.key, this.initialQuery});
  @override
  State<TmdbSearchPage> createState() => _TmdbSearchPageState();
}

class _TmdbSearchPageState extends State<TmdbSearchPage> {
  final search = TextEditingController();
  String apiKey = '';
  bool loading = false;
  bool searched = false;
  String? error;
  List<TmdbResult> results = [];

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) search.text = q;
    _loadKey(q.isNotEmpty);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _loadKey(bool thenSearch) async {
    final key = await Tmdb.apiKey();
    if (!mounted) return;
    setState(() => apiKey = key);
    if (thenSearch && key.isNotEmpty) await _runSearch();
  }

  Future<void> _openSettings() async {
    final saved = await showTmdbSettings(context);
    if (saved != true) return;
    final key = await Tmdb.apiKey();
    if (!mounted) return;
    setState(() => apiKey = key);
    if (search.text.trim().isNotEmpty) await _runSearch();
  }

  Future<void> _runSearch() async {
    final q = search.text.trim();
    if (q.isEmpty) return;
    final key = apiKey;
    if (key.isEmpty) {
      setState(() {
        searched = true;
        results = [];
        error = null;
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
      searched = true;
      results = [];
    });
    try {
      final list = await Tmdb.search(key, q);
      if (mounted) {
        setState(() {
          results = list;
          loading = false;
        });
      }
    } on TmdbException catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'جست‌وجو انجام نشد. دوباره تلاش کن.';
          loading = false;
        });
      }
    }
  }

  void _openDetails(TmdbResult r) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => TmdbDetailPage(result: r)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('جست‌وجوی جهانی TMDB'),
        actions: [
          IconButton(tooltip: 'تنظیمات', onPressed: _openSettings, icon: const Icon(Icons.settings_outlined, color: gold)),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
          children: [
            TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _runSearch(),
              decoration: InputDecoration(
                hintText: 'نام دقیق فیلم یا سریال',
                prefixIcon: const Icon(Icons.search, color: gold),
                suffixIcon: IconButton(tooltip: 'جست‌وجو', onPressed: _runSearch, icon: const Icon(Icons.arrow_forward_rounded, color: gold)),
              ),
            ),
            const SizedBox(height: 18),
            if (apiKey.isEmpty)
              GlassPanel(
                glow: true,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.key_off_rounded, color: gold, size: 38),
                    const SizedBox(height: 12),
                    const Text('کلید API تنظیم نشده است', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text(
                      'برای جست‌وجوی جهانی فیلم و سریال از TMDB، اول کلید API را در تنظیمات وارد کن. کلید رایگان از themoviedb.org گرفته می‌شود.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8),
                    ),
                    const SizedBox(height: 16),
                    _SheetGoldButton(text: 'افزودن کلید در تنظیمات', onTap: _openSettings),
                  ],
                ),
              )
            else ...[
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator(color: gold)),
                )
              else if (error != null)
                GlassPanel(
                  padding: const EdgeInsets.all(18),
                  child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8A80), height: 1.8)),
                )
              else if (!searched)
                const GlassPanel(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(Icons.travel_explore_rounded, color: gold, size: 38),
                      SizedBox(height: 10),
                      Text('نام دقیق فیلم یا سریال را بنویس', style: TextStyle(fontWeight: FontWeight.bold)),
                      SizedBox(height: 6),
                      Text('نتیجه از TMDB گرفته می‌شود؛ TMDB منبع اطلاعات است، نه فایل فیلم.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
                    ],
                  ),
                )
              else if (results.isEmpty)
                const GlassPanel(
                  padding: EdgeInsets.all(18),
                  child: Text('چیزی در TMDB با این نام پیدا نشد. املای نام را دقیق‌تر بررسی کن.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, height: 1.8)),
                )
              else
                for (final r in results) _TmdbResultTile(result: r, onTap: () => _openDetails(r)),
            ],
          ],
        ),
      ),
    );
  }
}

class _TmdbResultTile extends StatelessWidget {
  final TmdbResult result;
  final VoidCallback onTap;
  const _TmdbResultTile({required this.result, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final poster = Tmdb.imageUrl(result.posterPath);
    final meta = [if (result.year.isNotEmpty) result.year, result.kindLabel, 'امتیاز ${result.rating.toStringAsFixed(1)}'].join(' • ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _PosterImage(url: poster, width: 56, height: 84, radius: 10),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(result.title.isEmpty ? 'بدون عنوان' : result.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(meta, style: const TextStyle(color: gold, fontSize: 11)),
                    if (result.overview.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(result.overview, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.6)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterImage extends StatelessWidget {
  final String url;
  final double width;
  final double height;
  final double radius;
  const _PosterImage({required this.url, required this.width, required this.height, required this.radius});

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF3A2A14), Color(0xFF121318)])),
      child: Icon(Icons.movie_rounded, color: gold.withValues(alpha: .6), size: width * 0.45),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? fallback
          : Image.network(
              url,
              width: width,
              height: height,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
              loadingBuilder: (context, child, progress) => progress == null ? child : Container(width: width, height: height, color: panel, child: const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: gold)))),
            ),
    );
  }
}

class TmdbDetailPage extends StatefulWidget {
  final TmdbResult result;
  const TmdbDetailPage({super.key, required this.result});
  @override
  State<TmdbDetailPage> createState() => _TmdbDetailPageState();
}

class _TmdbDetailPageState extends State<TmdbDetailPage> {
  TmdbDetails? details;
  String? error;
  bool wmLoading = false;
  bool wmLoaded = false;
  bool wmNoKey = false;
  String? wmError;
  List<WatchSource> wmSources = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = await Tmdb.apiKey();
    if (key.isEmpty) {
      if (mounted) setState(() => error = 'کلید API در تنظیمات وارد نشده است.');
      return;
    }
    try {
      final d = await Tmdb.details(key, widget.result.mediaType, widget.result.id);
      if (mounted) setState(() => details = d);
      await _loadWatchmode();
    } on TmdbException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'اطلاعات این عنوان از TMDB گرفته نشد.');
    }
  }

  Future<void> _loadWatchmode() async {
    final key = await Watchmode.apiKey();
    if (!mounted) return;
    setState(() {
      wmError = null;
      wmSources = [];
      wmLoaded = false;
      wmLoading = false;
      wmNoKey = key.isEmpty;
    });
    if (key.isEmpty) return;
    setState(() => wmLoading = true);
    try {
      final list = await Watchmode.sources(key, tmdbId: widget.result.id, mediaType: widget.result.mediaType);
      if (mounted) {
        setState(() {
          wmSources = list;
          wmLoaded = true;
          wmLoading = false;
        });
      }
    } on WatchmodeException catch (e) {
      if (mounted) {
        setState(() {
          wmError = e.message;
          wmLoaded = true;
          wmLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          wmError = 'فهرست سرویس‌های پخش گرفته نشد.';
          wmLoaded = true;
          wmLoading = false;
        });
      }
    }
  }

  Future<void> _openSource(String url) async {
    try {
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok && mounted) _snack('پیوند باز نشد.');
    } catch (_) {
      if (mounted) _snack('پیوند باز نشد.');
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: panel));
  }

  List<Widget> _watchmodeSection() {
    if (wmLoading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: gold)),
              SizedBox(width: 10),
              Text('در حال گرفتن سرویس‌های پخش…', style: TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ),
      ];
    }
    if (wmNoKey) {
      return [
        const Text('برای دیدن سرویس‌های پخش قانونی این عنوان، کلید API والچ‌مود (Watchmode) را در تنظیمات وارد کن.', style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8)),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () async {
              final saved = await showTmdbSettings(context);
              if (saved == true) await _loadWatchmode();
            },
            icon: const Icon(Icons.settings_outlined, color: gold, size: 16),
            label: const Text('افزودن کلید در تنظیمات', style: TextStyle(color: gold, fontSize: 12)),
          ),
        ),
      ];
    }
    if (wmError != null) {
      return [Text(wmError!, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12, height: 1.8))];
    }
    if (wmLoaded && wmSources.isEmpty) {
      return const [Text('سرویس پخش قانونی برای این عنوان در منطقهٔ US پیدا نشد.', style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8))];
    }
    return [
      for (final s in wmSources)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: gold.withValues(alpha: .25))),
            child: Row(
              children: [
                const Icon(Icons.play_circle_outline_rounded, color: gold, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      Text(s.typeLabel, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _openSource(s.url),
                  child: const Text('باز کردن', style: TextStyle(color: gold)),
                ),
              ],
            ),
          ),
        ),
      if (wmSources.isNotEmpty) ...[
        const SizedBox(height: 2),
        const Text('Watchmode فقط محل تماشای قانونی را نشان می‌دهد و خودش فایل فیلم را تأمین نمی‌کند. سرویس‌ها برای منطقهٔ US نمایش داده می‌شوند.', style: TextStyle(color: Colors.white38, fontSize: 10, height: 1.7)),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = details;
    return Scaffold(
      appBar: AppBar(title: Text(widget.result.title.isEmpty ? 'جزئیات' : widget.result.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: d == null
            ? Center(
                child: error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.error_outline_rounded, color: gold, size: 42),
                            const SizedBox(height: 12),
                            Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.8)),
                          ],
                        ),
                      )
                    : const CircularProgressIndicator(color: gold),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 34),
                children: [
                  Center(child: _PosterImage(url: Tmdb.imageUrl(d.posterPath), width: 170, height: 255, radius: 18)),
                  const SizedBox(height: 18),
                  Text(d.title.isEmpty ? 'بدون عنوان' : d.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      if (d.year.isNotEmpty) _MetaChip(icon: Icons.calendar_today_rounded, text: d.year),
                      _MetaChip(icon: d.mediaType == 'tv' ? Icons.tv_rounded : Icons.movie_rounded, text: d.kindLabel),
                      _MetaChip(icon: Icons.star_rounded, text: d.rating.toStringAsFixed(1)),
                      if (d.runtime != null && d.runtime! > 0) _MetaChip(icon: Icons.schedule_rounded, text: '${d.runtime} دقیقه'),
                    ],
                  ),
                  if (d.genres.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in d.genres)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: gold.withValues(alpha: .35))),
                            child: Text(g, style: const TextStyle(color: gold, fontSize: 12)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text('خلاصه', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(d.overview.isEmpty ? 'خلاصه‌ای برای این عنوان ثبت نشده است.' : d.overview, style: const TextStyle(color: Colors.white70, height: 1.9, fontSize: 13)),
                  const SizedBox(height: 20),
                  Text(d.mediaType == 'tv' ? 'سازنده' : 'کارگردان', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(d.directors.isEmpty ? 'ثبت نشده' : d.directors.join('، '), style: const TextStyle(color: Colors.white70, height: 1.8, fontSize: 13)),
                  const SizedBox(height: 20),
                  const Text('بازیگران', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(d.cast.isEmpty ? 'ثبت نشده' : d.cast.join('، '), style: const TextStyle(color: Colors.white70, height: 1.9, fontSize: 13)),
                  const SizedBox(height: 20),
                  const Text('کجا تماشا کنم؟', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ..._watchmodeSection(),
                  const SizedBox(height: 18),
                  const Text('اطلاعات از TMDB؛ TMDB منبع اطلاعات است، نه فایل فیلم.', style: TextStyle(color: Colors.white30, fontSize: 10, height: 1.7)),
                ],
              ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _MetaChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: gold),
            const SizedBox(width: 5),
            Text(text, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      );
}
