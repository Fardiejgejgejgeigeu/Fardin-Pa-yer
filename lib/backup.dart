import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'music_player.dart';

class BackupResult {
  final bool success;
  final String message;
  const BackupResult(this.success, this.message);
}

class BackupService {
  static const _appTag = 'fardin_player';
  static const _version = 1;

  static const backupKeys = [
    'video_library_v1',
    'watch_daily_v1',
    'music_playlist_v1',
    'music_repeat_v1',
    'music_shuffle_v1',
    'music_eq_enabled_v1',
    'music_eq_gains_v1',
    'tmdb_api_key',
    'watchmode_api_key',
    'supabase_url',
    'supabase_anon_key',
    'app_lock_pin',
    'app_lock_biometric',
    'display_name',
  ];

  static Future<BackupResult> createBackup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = <String, dynamic>{};
      for (final key in backupKeys) {
        if (!prefs.containsKey(key)) continue;
        final value = prefs.get(key);
        if (value == null) continue;
        if (value is List) {
          data[key] = {
            'type': 'list',
            'value': value.map((e) => e.toString()).toList(),
          };
        } else {
          data[key] = value;
        }
      }
      final now = DateTime.now();
      final payload = jsonEncode({
        'app': _appTag,
        'version': _version,
        'createdAt': now.toIso8601String(),
        'data': data,
      });
      final bytes = Uint8List.fromList(utf8.encode(payload));
      final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
          '_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'ذخیرهٔ فایل پشتیبان',
        fileName: 'fardin_backup_$stamp.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (path == null) return const BackupResult(false, 'پشتیبان‌گیری لغو شد.');
      try {
        final file = File(path);
        if (!await file.exists() || await file.length() < 10) {
          await file.writeAsBytes(bytes, flush: true);
        }
      } catch (_) {}
      return BackupResult(true, 'فایل پشتیبان ساخته شد و ذخیره گردید ($stamp).');
    } catch (_) {
      return const BackupResult(false, 'ساخت فایل پشتیبان انجام نشد.');
    }
  }

  static Future<BackupResult> restoreBackup() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'انتخاب فایل پشتیبان',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return const BackupResult(false, 'بازیابی لغو شد.');
      final picked = result.files.single;
      Uint8List? bytes = picked.bytes;
      if (bytes == null && picked.path != null) {
        final f = File(picked.path!);
        if (await f.exists()) bytes = await f.readAsBytes();
      }
      if (bytes == null) return const BackupResult(false, 'خواندن فایل پشتیبان ممکن نشد.');
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map || decoded['app'] != _appTag || decoded['data'] is! Map) {
        return const BackupResult(false, 'این فایل، پشتیبان معتبر FARDIN PLAYER نیست.');
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      final prefs = await SharedPreferences.getInstance();
      for (final entry in data.entries) {
        if (!backupKeys.contains(entry.key)) continue;
        final value = entry.value;
        if (value is bool) {
          await prefs.setBool(entry.key, value);
        } else if (value is int) {
          await prefs.setInt(entry.key, value);
        } else if (value is double) {
          await prefs.setDouble(entry.key, value);
        } else if (value is String) {
          await prefs.setString(entry.key, value);
        } else if (value is Map && value['type'] == 'list' && value['value'] is List) {
          await prefs.setStringList(entry.key, (value['value'] as List).map((e) => e.toString()).toList());
        }
      }
      await MediaLibrary.instance.reloadFromPrefs();
      await MusicController.instance.reloadFromPrefs();
      final videos = MediaLibrary.instance.items.length;
      final songs = MusicController.instance.tracks.length;
      return BackupResult(true, 'بازیابی انجام شد: $videos ویدیو و $songs آهنگ بازیابی شد.');
    } catch (_) {
      return const BackupResult(false, 'بازیابی انجام نشد؛ فایل پشتیبان را بررسی کن.');
    }
  }
}
