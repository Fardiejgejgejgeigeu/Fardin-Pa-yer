import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MediaKind { movie, series }

class VideoItem {
  final String path;
  final String title;
  final MediaKind kind;
  final int addedAt;
  final int sizeBytes;
  final double? positionSeconds;
  final double? durationSeconds;
  final bool favourite;
  final double watchedSeconds;
  final int? lastWatchedAt;

  const VideoItem({
    required this.path,
    required this.title,
    required this.kind,
    this.addedAt = 0,
    this.sizeBytes = 0,
    this.positionSeconds,
    this.durationSeconds,
    this.favourite = false,
    this.watchedSeconds = 0,
    this.lastWatchedAt,
  });

  double get progress {
    final d = durationSeconds;
    final p = positionSeconds;
    if (d == null || p == null || d <= 0) return 0;
    return (p / d).clamp(0.0, 1.0).toDouble();
  }

  bool get inProgress => progress > 0.01 && progress < 0.97;

  int? get remainingMinutes {
    final d = durationSeconds;
    final p = positionSeconds;
    if (d == null || p == null) return null;
    final remaining = d - p;
    if (remaining <= 0) return 0;
    return (remaining / 60).ceil();
  }

  VideoItem copyWith({double? positionSeconds, double? durationSeconds, bool? favourite, double? watchedSeconds, int? lastWatchedAt}) => VideoItem(
        path: path,
        title: title,
        kind: kind,
        addedAt: addedAt,
        sizeBytes: sizeBytes,
        positionSeconds: positionSeconds ?? this.positionSeconds,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        favourite: favourite ?? this.favourite,
        watchedSeconds: watchedSeconds ?? this.watchedSeconds,
        lastWatchedAt: lastWatchedAt ?? this.lastWatchedAt,
      );

  Map<String, dynamic> toJson() => {
        'path': path,
        'title': title,
        'kind': kind.name,
        'addedAt': addedAt,
        'sizeBytes': sizeBytes,
        'positionSeconds': positionSeconds,
        'durationSeconds': durationSeconds,
        'favourite': favourite,
        'watchedSeconds': watchedSeconds,
        'lastWatchedAt': lastWatchedAt,
      };

  static VideoItem fromJson(Map<String, dynamic> j) => VideoItem(
        path: (j['path'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        kind: j['kind'] == 'series' ? MediaKind.series : MediaKind.movie,
        addedAt: (j['addedAt'] as num?)?.toInt() ?? 0,
        sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
        positionSeconds: (j['positionSeconds'] as num?)?.toDouble(),
        durationSeconds: (j['durationSeconds'] as num?)?.toDouble(),
        favourite: j['favourite'] == true,
        watchedSeconds: (j['watchedSeconds'] as num?)?.toDouble() ?? 0,
        lastWatchedAt: (j['lastWatchedAt'] as num?)?.toInt(),
      );
}

class MediaLibrary extends ChangeNotifier {
  MediaLibrary._();
  static final MediaLibrary instance = MediaLibrary._();
  static const _kKey = 'video_library_v1';
  static const _kDaily = 'watch_daily_v1';

  final List<VideoItem> items = [];
  final Map<String, double> dailyWatch = {};
  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= _load();

  Future<void> reloadFromPrefs() async {
    _initFuture = _load();
    await _initFuture;
  }

  String _dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      dailyWatch.clear();
      final dailyRaw = prefs.getString(_kDaily);
      if (dailyRaw != null) {
        final decoded = jsonDecode(dailyRaw);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (value is num) dailyWatch[key.toString()] = value.toDouble();
          });
        }
      }
      items.clear();
      final raw = prefs.getString(_kKey);
      if (raw != null) {
        final list = jsonDecode(raw) as List<dynamic>;
        items.addAll(list.map((e) => VideoItem.fromJson(Map<String, dynamic>.from(e as Map))));
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kKey, jsonEncode(items.map((i) => i.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> _saveDaily() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDaily, jsonEncode(dailyWatch));
    } catch (_) {}
  }

  Future<List<VideoItem>> addFiles(List<String> paths) async {
    final added = <VideoItem>[];
    for (final path in paths) {
      if (items.any((i) => i.path == path)) continue;
      var size = 0;
      try {
        size = await File(path).length();
      } catch (_) {}
      var name = _baseName(path);
      final dot = name.lastIndexOf('.');
      if (dot > 0) name = name.substring(0, dot);
      final isSeries = RegExp(r'[sS]\d{1,2}\s*[eE]\s*\d{1,3}|\d{1,2}x\d{1,3}').hasMatch(name) || name.contains('قسمت') || name.contains('سریال');
      final item = VideoItem(
        path: path,
        title: name,
        kind: isSeries ? MediaKind.series : MediaKind.movie,
        addedAt: DateTime.now().millisecondsSinceEpoch,
        sizeBytes: size,
      );
      items.add(item);
      added.add(item);
    }
    if (added.isNotEmpty) {
      await _save();
      notifyListeners();
    }
    return added;
  }

  Future<void> updateProgress(String path, Duration position, Duration duration) async {
    final index = items.indexWhere((i) => i.path == path);
    if (index < 0 || duration <= Duration.zero) return;
    final item = items[index];
    final now = DateTime.now();
    final posSec = position.inMilliseconds / 1000;
    var delta = posSec - (item.positionSeconds ?? 0);
    if (delta < 0 || delta > 15) delta = 0;
    final nearEnd = position >= duration - const Duration(seconds: 5);
    items[index] = item.copyWith(
      positionSeconds: nearEnd ? 0 : posSec,
      durationSeconds: duration.inMilliseconds / 1000,
      watchedSeconds: item.watchedSeconds + delta,
      lastWatchedAt: now.millisecondsSinceEpoch,
    );
    if (delta > 0) {
      final key = _dayKey(now);
      dailyWatch[key] = (dailyWatch[key] ?? 0) + delta;
      final cutoff = _dayKey(now.subtract(const Duration(days: 30)));
      dailyWatch.removeWhere((k, _) => k.compareTo(cutoff) < 0);
      await _saveDaily();
    }
    await _save();
    notifyListeners();
  }

  int get watchedMoviesCount => items.where((i) => i.kind == MediaKind.movie && i.watchedSeconds > 0).length;

  int get watchedSeriesCount => items.where((i) => i.kind == MediaKind.series && i.watchedSeconds > 0).length;

  double get totalWatchedSeconds {
    var total = 0.0;
    for (final item in items) {
      total += item.watchedSeconds;
    }
    return total;
  }

  List<VideoItem> get recentlyWatched {
    final list = items.where((i) => i.lastWatchedAt != null).toList();
    list.sort((a, b) => (b.lastWatchedAt ?? 0).compareTo(a.lastWatchedAt ?? 0));
    return list;
  }

  double watchedSecondsOn(DateTime day) => dailyWatch[_dayKey(day)] ?? 0;

  Future<void> toggleFavourite(String path) async {
    final index = items.indexWhere((i) => i.path == path);
    if (index < 0) return;
    items[index] = items[index].copyWith(favourite: !items[index].favourite);
    await _save();
    notifyListeners();
  }

  Future<void> remove(String path) async {
    items.removeWhere((i) => i.path == path);
    await _save();
    notifyListeners();
  }

  VideoItem? find(String path) {
    for (final item in items) {
      if (item.path == path) return item;
    }
    return null;
  }

  List<VideoItem> byKind(MediaKind kind) {
    final list = items.where((i) => i.kind == kind).toList();
    list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return list;
  }

  List<VideoItem> get movies => byKind(MediaKind.movie);
  List<VideoItem> get series => byKind(MediaKind.series);

  List<VideoItem> get continueWatching {
    final list = items.where((i) => i.inProgress).toList();
    list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return list;
  }

  List<VideoItem> get favourites {
    final list = items.where((i) => i.favourite).toList();
    list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return list;
  }

  List<VideoItem> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return items.where((i) => i.title.toLowerCase().contains(q)).toList();
  }

  String _baseName(String path) {
    final parts = path.split(Platform.pathSeparator);
    return parts.isEmpty ? path : parts.last;
  }
}
