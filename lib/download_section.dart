import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'access_store.dart';
import 'glass.dart';
import 'theme.dart';

enum DownloadStatus { queued, downloading, paused, completed, failed }

class DownloadItem {
  final String id;
  final String url;
  final String title;
  final String fileName;
  String path;
  DownloadStatus status;
  int received;
  int total;
  String? error;
  final int createdAt;

  DownloadItem({
    required this.id,
    required this.url,
    required this.title,
    required this.fileName,
    required this.path,
    required this.status,
    required this.received,
    required this.total,
    this.error,
    this.createdAt = 0,
  });

  double? get progress => total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'fileName': fileName,
        'path': path,
        'status': status.name,
        'received': received,
        'total': total,
        'error': error,
        'createdAt': createdAt,
      };

  static DownloadItem fromJson(Map<String, dynamic> j) => DownloadItem(
        id: (j['id'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        fileName: (j['fileName'] ?? '').toString(),
        path: (j['path'] ?? '').toString(),
        status: DownloadStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => DownloadStatus.paused),
        received: (j['received'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        error: j['error'] as String?,
        createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      );
}

class _ActiveDownload {
  bool paused = false;
  http.Client? client;
}

class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();
  static const _kKey = 'fardin_downloads_v1';

  final List<DownloadItem> items = [];
  final Map<String, _ActiveDownload> _active = {};
  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              final item = DownloadItem.fromJson(Map<String, dynamic>.from(e));
              if (item.status == DownloadStatus.downloading || item.status == DownloadStatus.queued) {
                item.status = DownloadStatus.paused;
              }
              items.add(item);
            }
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kKey, jsonEncode(items.map((i) => i.toJson()).toList()));
    } catch (_) {}
  }

  Future<Directory> _downloadsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _fileNameFromUrl(Uri uri, String fallbackId) {
    if (uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last;
      if (last.trim().isNotEmpty) {
        try {
          final decoded = Uri.decodeComponent(last).trim();
          if (decoded.isNotEmpty) return decoded;
        } catch (_) {}
      }
    }
    return 'download_$fallbackId';
  }

  Future<DownloadItem?> addDownload(String rawUrl, {String? fileName}) async {
    var url = rawUrl.trim();
    if (url.isEmpty) return null;
    if (!url.toLowerCase().startsWith('http://') && !url.toLowerCase().startsWith('https://')) {
      url = 'https://$url';
    }
    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return null;
    }
    if (uri.host.isEmpty) return null;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final rawName = (fileName ?? '').trim().isNotEmpty ? fileName!.trim() : _fileNameFromUrl(uri, id);
    final name = rawName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final dir = await _downloadsDir();
    final item = DownloadItem(
      id: id,
      url: url,
      title: name,
      fileName: name,
      path: '${dir.path}${Platform.pathSeparator}${id}_$name',
      status: DownloadStatus.queued,
      received: 0,
      total: 0,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    items.insert(0, item);
    await _start(item);
    return item;
  }

  Future<void> _start(DownloadItem item) async {
    if (_active.containsKey(item.id)) return;
    if (item.status == DownloadStatus.completed) return;
    final active = _ActiveDownload();
    _active[item.id] = active;
    item.status = DownloadStatus.downloading;
    item.error = null;
    notifyListeners();

    RandomAccessFile? raf;
    final client = http.Client();
    active.client = client;
    try {
      final file = File(item.path);
      if (!await file.parent.exists()) await file.parent.create(recursive: true);
      var offset = 0;
      if (await file.exists()) offset = await file.length();
      item.received = offset;

      final request = http.Request('GET', Uri.parse(item.url));
      request.headers['Range'] = 'bytes=$offset-';
      final response = await client.send(request).timeout(const Duration(seconds: 40));
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final append = response.statusCode == 206 && offset > 0;
      if (!append) {
        offset = 0;
        item.received = 0;
      }
      final contentLength = response.contentLength ?? 0;
      item.total = contentLength > 0 ? offset + contentLength : (append ? item.total : 0);
      item.status = DownloadStatus.downloading;
      notifyListeners();

      raf = await file.open(mode: append ? FileMode.append : FileMode.write);
      var lastNotify = DateTime.now();
      var paused = false;
      await for (final chunk in response.stream) {
        if (active.paused) {
          paused = true;
          break;
        }
        await raf.writeFrom(chunk);
        item.received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds > 150) {
          lastNotify = now;
          notifyListeners();
        }
      }
      await raf.close();
      raf = null;
      client.close();

      if (paused || active.paused) {
        item.status = DownloadStatus.paused;
      } else if (item.total > 0 && item.received < item.total) {
        item.status = DownloadStatus.paused;
      } else {
        item.status = DownloadStatus.completed;
      }
    } catch (e) {
      try {
        await raf?.close();
      } catch (_) {}
      client.close();
      item.status = DownloadStatus.failed;
      item.error = e is TimeoutException ? 'اتصال به سرور برقرار نشد.' : 'دانلود کامل نشد؛ دوباره تلاش کن.';
    } finally {
      _active.remove(item.id);
      await _save();
      notifyListeners();
    }
  }

  Future<void> pause(String id) async {
    final active = _active[id];
    final item = _find(id);
    if (active != null) {
      active.paused = true;
      return;
    }
    if (item != null && item.status == DownloadStatus.downloading) {
      item.status = DownloadStatus.paused;
      await _save();
      notifyListeners();
    }
  }

  Future<void> resume(String id) async {
    final item = _find(id);
    if (item == null) return;
    if (item.status == DownloadStatus.completed || _active.containsKey(id)) return;
    await _start(item);
  }

  Future<void> remove(String id) async {
    final active = _active[id];
    if (active != null) {
      active.paused = true;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    final index = items.indexWhere((i) => i.id == id);
    if (index >= 0) {
      final item = items[index];
      try {
        final file = File(item.path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
      items.removeAt(index);
    }
    await _save();
    notifyListeners();
  }

  DownloadItem? _find(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }
}

String _fmtBytes(int bytes) {
  if (bytes <= 0) return '0 KB';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});
  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  final DownloadManager manager = DownloadManager.instance;
  final AccessStore access = AccessStore.instance;
  final urlController = TextEditingController();
  String? currentUser;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    manager.addListener(_changed);
    access.addListener(_changed);
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    currentUser = prefs.getString('current_user');
    await access.refresh();
    await manager.init();
    if (mounted) setState(() => loading = false);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    manager.removeListener(_changed);
    access.removeListener(_changed);
    urlController.dispose();
    super.dispose();
  }

  bool get unlocked => currentUser != null && currentUser!.isNotEmpty && access.isActive(currentUser!);

  Future<void> _startDownload() async {
    final url = urlController.text.trim();
    if (url.isEmpty) return;
    urlController.clear();
    await manager.addDownload(url);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('بخش دانلود')),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: gold))
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
                children: [
                  if (!unlocked) ..._lockedView() else ..._unlockedView(),
                ],
              ),
      ),
    );
  }

  List<Widget> _lockedView() {
    return [
      GlassPanel(
        glow: true,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock_outline_rounded, color: gold, size: 44),
            const SizedBox(height: 12),
            const Text('بخش دانلود قفل است', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              'برای استفاده از بخش دانلود، دسترسی فعال لازم است. با یک پرداخت ۲۰۰ افغانی، هر دو بخش (پخش آنلاین و دانلود) به مدت یک ماه فعال می‌شوند.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8),
            ),
            const SizedBox(height: 14),
            const Text('عنوان: درخواست فعال سازی دسترسی', textAlign: TextAlign.center, style: TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 8),
            const Text(
              'برای فعال سازی این بخش با شماره رسمی برنامه ۲۰۰ افغانی پرداخت را انجام دهید. پس از تأیید پرداخت، دسترسی در مدت سه ساعت فعال می‌شود.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.8),
            ),
            const SizedBox(height: 12),
            const Text('شماره رسمی پرداخت: +93798387418', textAlign: TextAlign.center, style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    ];
  }

  List<Widget> _unlockedView() {
    final items = manager.items;
    return [
      GlassPanel(
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.download_rounded, color: gold),
                SizedBox(width: 10),
                Text('دانلود فایل', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlController,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _startDownload(),
              decoration: const InputDecoration(
                hintText: 'لینک مستقیم فایل (https://...)',
                prefixIcon: Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _startDownload,
                icon: const Icon(Icons.download_rounded, size: 20),
                label: const Text('شروع دانلود'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: gold,
                  foregroundColor: const Color(0xFF17130B),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text('فایل در پوشهٔ downloads داخل حافظهٔ برنامه ذخیره می‌شود و دانلود قابل توقف و ادامه است.', style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.7)),
          ],
        ),
      ),
      const SizedBox(height: 18),
      const Text('دانلودها', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      if (items.isEmpty)
        const GlassPanel(
          padding: EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(Icons.download_for_offline_outlined, color: gold, size: 38),
              SizedBox(height: 10),
              Text('هنوز دانلودی شروع نشده است', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('لینک مستقیم فایل را وارد کن تا دانلود شروع شود؛ پیشرفت، توقف و ادامهٔ آن اینجا نمایش داده می‌شود.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7)),
            ],
          ),
        )
      else
        for (final item in items) _DownloadTile(manager: manager, item: item),
    ];
  }
}

class _DownloadTile extends StatelessWidget {
  final DownloadManager manager;
  final DownloadItem item;
  const _DownloadTile({required this.manager, required this.item});

  @override
  Widget build(BuildContext context) {
    final progress = item.progress;
    late final String statusText;
    late final Color statusColor;
    switch (item.status) {
      case DownloadStatus.queued:
        statusText = 'در صف';
        statusColor = Colors.white54;
        break;
      case DownloadStatus.downloading:
        statusText = progress != null ? 'در حال دانلود (${(progress * 100).round()}٪)' : 'در حال دانلود';
        statusColor = gold;
        break;
      case DownloadStatus.paused:
        statusText = 'متوقف شده';
        statusColor = const Color(0xFFFFC46B);
        break;
      case DownloadStatus.completed:
        statusText = 'ذخیره شد';
        statusColor = const Color(0xFF8BC8A0);
        break;
      case DownloadStatus.failed:
        statusText = item.error ?? 'دانلود کامل نشد';
        statusColor = const Color(0xFFFF8A80);
        break;
    }
    final sizeText = item.total > 0 ? '${_fmtBytes(item.received)} از ${_fmtBytes(item.total)}' : _fmtBytes(item.received);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.status == DownloadStatus.downloading ? gold.withValues(alpha: .45) : Colors.white.withValues(alpha: .05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.insert_drive_file_outlined, color: gold, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: item.status == DownloadStatus.completed ? 1 : progress,
              color: gold,
              backgroundColor: Colors.white24,
              minHeight: 4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text('$statusText • $sizeText', style: TextStyle(color: statusColor, fontSize: 11))),
              if (item.status == DownloadStatus.downloading)
                IconButton(
                  tooltip: 'توقف',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => manager.pause(item.id),
                  icon: const Icon(Icons.pause_rounded, color: gold, size: 22),
                ),
              if (item.status == DownloadStatus.paused || item.status == DownloadStatus.failed)
                IconButton(
                  tooltip: 'ادامه',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => manager.resume(item.id),
                  icon: const Icon(Icons.play_arrow_rounded, color: gold, size: 24),
                ),
              IconButton(
                tooltip: 'حذف',
                visualDensity: VisualDensity.compact,
                onPressed: () => manager.remove(item.id),
                icon: const Icon(Icons.close_rounded, color: Colors.white38, size: 20),
              ),
            ],
          ),
          if (item.status == DownloadStatus.completed)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(item.path, style: const TextStyle(color: Colors.white38, fontSize: 10), maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
  }
}
