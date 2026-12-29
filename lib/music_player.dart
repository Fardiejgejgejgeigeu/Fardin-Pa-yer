import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'music_metadata.dart';
import 'theme.dart';

enum RepeatMode { off, all, one }

class Track {
  final String path;
  final String title;
  final String artist;
  final String album;
  final String? artPath;
  const Track({required this.path, required this.title, required this.artist, this.album = '', this.artPath});

  Map<String, dynamic> toJson() => {'path': path, 'title': title, 'artist': artist, 'album': album, 'artPath': artPath};

  static Track fromJson(Map<String, dynamic> j) => Track(
        path: (j['path'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        artist: (j['artist'] ?? '') as String,
        album: (j['album'] ?? '') as String,
        artPath: j['artPath'] as String?,
      );
}

class EqualizerBandInfo {
  final double centerFrequency;
  final double minDecibels;
  final double maxDecibels;
  const EqualizerBandInfo({required this.centerFrequency, required this.minDecibels, required this.maxDecibels});
}

class MusicController extends ChangeNotifier {
  MusicController._();
  static final MusicController instance = MusicController._();

  static const _kPlaylist = 'music_playlist_v1';
  static const _kRepeat = 'music_repeat_v1';
  static const _kShuffle = 'music_shuffle_v1';
  static const _kEqEnabled = 'music_eq_enabled_v1';
  static const _kEqGains = 'music_eq_gains_v1';

  final AndroidEqualizer _equalizer = AndroidEqualizer();
  AudioPlayer? _player;
  Future<void>? _initFuture;
  AndroidEqualizerParameters? _eqParams;

  final List<Track> tracks = [];
  RepeatMode repeat = RepeatMode.off;
  bool shuffle = false;
  bool eqEnabled = false;
  List<EqualizerBandInfo> eqBands = const [];
  List<double> eqGains = [];

  AudioPlayer get player => _player ??= AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: [_equalizer]));

  bool get supportsEqualizer => Platform.isAndroid;

  int? get currentIndex => _player?.currentIndex;

  Track? get currentTrack {
    final i = currentIndex;
    if (i == null || i < 0 || i >= tracks.length) return null;
    return tracks[i];
  }

  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPlaylist);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        tracks
          ..clear()
          ..addAll(list.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map))));
      } catch (_) {}
    }
    repeat = RepeatMode.values[(prefs.getInt(_kRepeat) ?? 0).clamp(0, RepeatMode.values.length - 1).toInt()];
    shuffle = prefs.getBool(_kShuffle) ?? false;
    eqEnabled = prefs.getBool(_kEqEnabled) ?? false;
    final gainsRaw = prefs.getString(_kEqGains);
    if (gainsRaw != null) {
      try {
        eqGains = (jsonDecode(gainsRaw) as List<dynamic>).map((e) => (e as num).toDouble()).toList();
      } catch (_) {}
    }

    if (Platform.isAndroid) {
      try {
        final params = await _equalizer.parameters;
        _eqParams = params;
        eqBands = params.bands
            .map((b) => EqualizerBandInfo(centerFrequency: b.centerFrequency, minDecibels: params.minDecibels, maxDecibels: params.maxDecibels))
            .toList();
      } catch (_) {}
    }
    if (eqBands.isEmpty) {
      eqBands = const [
        EqualizerBandInfo(centerFrequency: 60, minDecibels: -15, maxDecibels: 15),
        EqualizerBandInfo(centerFrequency: 230, minDecibels: -15, maxDecibels: 15),
        EqualizerBandInfo(centerFrequency: 910, minDecibels: -15, maxDecibels: 15),
        EqualizerBandInfo(centerFrequency: 3600, minDecibels: -15, maxDecibels: 15),
        EqualizerBandInfo(centerFrequency: 14000, minDecibels: -15, maxDecibels: 15),
      ];
    }
    if (eqGains.length != eqBands.length) {
      final resized = List<double>.filled(eqBands.length, 0);
      for (var i = 0; i < eqBands.length && i < eqGains.length; i++) {
        resized[i] = eqGains[i];
      }
      eqGains = resized;
    }

    final p = player;
    p.playerStateStream.listen((_) => notifyListeners());
    p.currentIndexStream.listen((_) => notifyListeners());
    p.durationStream.listen((_) => notifyListeners());

    if (tracks.isNotEmpty) {
      try {
        await p.setAudioSource(_buildSource(), preload: false);
      } catch (_) {}
    }
    try {
      await p.setLoopMode(_loopModeOf(repeat));
    } catch (_) {}
    if (shuffle && tracks.isNotEmpty) {
      try {
        await p.setShuffleModeEnabled(true);
        await p.shuffle();
      } catch (_) {}
    }
    await _applyEqualizer();
    notifyListeners();
  }

  LoopMode _loopModeOf(RepeatMode mode) {
    switch (mode) {
      case RepeatMode.one:
        return LoopMode.one;
      case RepeatMode.all:
        return LoopMode.all;
      case RepeatMode.off:
        return LoopMode.off;
    }
  }

  Future<void> reloadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPlaylist);
      tracks.clear();
      if (raw != null) {
        final list = jsonDecode(raw) as List<dynamic>;
        tracks.addAll(list.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map))));
      }
      repeat = RepeatMode.values[(prefs.getInt(_kRepeat) ?? 0).clamp(0, RepeatMode.values.length - 1).toInt()];
      shuffle = prefs.getBool(_kShuffle) ?? false;
      eqEnabled = prefs.getBool(_kEqEnabled) ?? false;
      final gainsRaw = prefs.getString(_kEqGains);
      if (gainsRaw != null) {
        try {
          eqGains = (jsonDecode(gainsRaw) as List<dynamic>).map((e) => (e as num).toDouble()).toList();
        } catch (_) {}
      }
      if (eqGains.length != eqBands.length) {
        final resized = List<double>.filled(eqBands.length, 0);
        for (var i = 0; i < eqBands.length && i < eqGains.length; i++) {
          resized[i] = eqGains[i];
        }
        eqGains = resized;
      }
      if (_player != null) {
        try {
          await _player!.stop();
        } catch (_) {}
        await _reload(index: 0);
        try {
          await _player!.setLoopMode(_loopModeOf(repeat));
        } catch (_) {}
        if (shuffle && tracks.isNotEmpty) {
          try {
            await _player!.setShuffleModeEnabled(true);
            await _player!.shuffle();
          } catch (_) {}
        }
      }
      await _applyEqualizer();
      notifyListeners();
    } catch (_) {}
  }

  ConcatenatingAudioSource _buildSource() => ConcatenatingAudioSource(
        children: [
          for (final t in tracks)
            AudioSource.uri(
              Uri.file(t.path),
              tag: MediaItem(
                id: t.path,
                title: t.title,
                artist: t.artist.isEmpty ? null : t.artist,
                album: t.album.isEmpty ? null : t.album,
                artUri: t.artPath == null ? null : Uri.file(t.artPath!),
              ),
            ),
        ],
      );

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPlaylist, jsonEncode(tracks.map((t) => t.toJson()).toList()));
    await prefs.setInt(_kRepeat, repeat.index);
    await prefs.setBool(_kShuffle, shuffle);
    await prefs.setBool(_kEqEnabled, eqEnabled);
    await prefs.setString(_kEqGains, jsonEncode(eqGains));
  }

  Future<void> _reload({int? index, Duration? position}) async {
    final p = player;
    final wasPlaying = p.playing;
    if (tracks.isEmpty) {
      try {
        await p.stop();
        await p.setAudioSource(ConcatenatingAudioSource(children: const []), preload: false);
      } catch (_) {}
      notifyListeners();
      return;
    }
    final listIndex = (index ?? p.currentIndex ?? 0).clamp(0, tracks.length - 1).toInt();
    try {
      await p.setAudioSource(_buildSource(), initialIndex: listIndex, initialPosition: position);
    } catch (_) {
      try {
        await p.setAudioSource(_buildSource(), preload: false);
      } catch (_) {}
    }
    if (shuffle) {
      try {
        await p.setShuffleModeEnabled(true);
        await p.shuffle();
      } catch (_) {}
    }
    if (wasPlaying) unawaited(p.play());
    notifyListeners();
  }

  Future<void> addPaths(List<String> paths) async {
    final existing = tracks.map((t) => t.path).toSet();
    var added = 0;
    final wasEmpty = tracks.isEmpty;
    for (final path in paths) {
      if (existing.contains(path)) continue;
      existing.add(path);
      final meta = await readTrackMetadata(path);
      var title = meta.title.trim();
      var artist = meta.artist.trim();
      if (title.isEmpty) {
        var name = _baseName(path);
        final dot = name.lastIndexOf('.');
        if (dot > 0) name = name.substring(0, dot);
        final sep = name.indexOf(' - ');
        if (sep > 0) {
          if (artist.isEmpty) artist = name.substring(0, sep).trim();
          title = name.substring(sep + 3).trim();
        } else {
          title = name.trim();
        }
      }
      String? artPath;
      if (meta.cover != null && meta.cover!.isNotEmpty) {
        artPath = await _saveCover(path, meta.cover!);
      }
      tracks.add(Track(path: path, title: title.isEmpty ? _baseName(path) : title, artist: artist, album: meta.album.trim(), artPath: artPath));
      added++;
    }
    if (added == 0) return;
    await _save();
    if (wasEmpty) {
      await _reload(index: 0, position: Duration.zero);
    } else {
      await _reload(position: player.position);
    }
  }

  Future<void> removeAt(int index) async {
    if (index < 0 || index >= tracks.length) return;
    final current = player.currentIndex;
    final position = player.position;
    tracks.removeAt(index);
    await _save();
    if (tracks.isEmpty) {
      await _reload();
    } else if (current != null && index == current) {
      final next = index >= tracks.length ? tracks.length - 1 : index;
      await _reload(index: next, position: Duration.zero);
    } else {
      final nextIndex = current == null ? null : (index < current ? current - 1 : current);
      await _reload(index: nextIndex, position: position);
    }
  }

  Future<void> clearAll() async {
    tracks.clear();
    await _save();
    await _reload();
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= tracks.length) return;
    final p = player;
    if (p.currentIndex == index && p.processingState != ProcessingState.idle && p.processingState != ProcessingState.completed) {
      if (!p.playing) unawaited(p.play());
      return;
    }
    try {
      await p.setAudioSource(_buildSource(), initialIndex: index);
    } catch (_) {
      return;
    }
    if (shuffle) {
      try {
        await p.setShuffleModeEnabled(true);
        await p.shuffle();
      } catch (_) {}
    }
    unawaited(p.play());
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (tracks.isEmpty) return;
    final p = player;
    if (p.playing) {
      await p.pause();
    } else if (p.currentIndex == null || p.processingState == ProcessingState.idle) {
      await playAt(currentIndex ?? 0);
    } else {
      unawaited(p.play());
    }
  }

  Future<void> next() async {
    if (tracks.isEmpty) return;
    final p = player;
    try {
      if (p.hasNext) {
        await p.seekToNext();
      } else if (repeat != RepeatMode.off) {
        await p.seek(Duration.zero, index: 0);
      }
      if (!p.playing) unawaited(p.play());
    } catch (_) {}
  }

  Future<void> previous() async {
    if (tracks.isEmpty) return;
    final p = player;
    try {
      if (p.position > const Duration(seconds: 3)) {
        await p.seek(Duration.zero);
        return;
      }
      if (p.hasPrevious) {
        await p.seekToPrevious();
      } else if (repeat != RepeatMode.off) {
        await p.seek(Duration.zero, index: tracks.length - 1);
      }
      if (!p.playing) unawaited(p.play());
    } catch (_) {}
  }

  Future<void> cycleRepeat() async {
    repeat = RepeatMode.values[(repeat.index + 1) % RepeatMode.values.length];
    try {
      await player.setLoopMode(_loopModeOf(repeat));
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> toggleShuffle() async {
    shuffle = !shuffle;
    final p = player;
    try {
      await p.setShuffleModeEnabled(shuffle);
      if (shuffle && tracks.isNotEmpty) await p.shuffle();
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> setEqEnabled(bool value) async {
    eqEnabled = value;
    await _applyEqualizer();
    await _save();
    notifyListeners();
  }

  Future<void> setBandGain(int index, double gain) async {
    if (index < 0 || index >= eqGains.length) return;
    eqGains[index] = gain;
    await _applyEqualizer();
    await _save();
    notifyListeners();
  }

  Future<void> applyPreset(int preset) async {
    final n = eqGains.length;
    for (var i = 0; i < n; i++) {
      final t = n <= 1 ? 0.0 : i / (n - 1);
      double gain;
      switch (preset) {
        case 1:
          gain = 6 - 9 * t;
          break;
        case 2:
          gain = 5 * math.exp(-math.pow((t - 0.45) / 0.25, 2)) - 1;
          break;
        case 3:
          gain = 5 * (2 * t - 1).abs() - 1.5;
          break;
        default:
          gain = 0;
      }
      eqGains[i] = gain.clamp(eqBands[i].minDecibels, eqBands[i].maxDecibels).toDouble();
    }
    await _applyEqualizer();
    await _save();
    notifyListeners();
  }

  Future<void> _applyEqualizer() async {
    if (!Platform.isAndroid) return;
    try {
      final params = _eqParams;
      if (params != null) {
        for (final band in params.bands) {
          final i = band.index;
          if (i >= 0 && i < eqGains.length) {
            await band.setGain(eqGains[i].clamp(params.minDecibels, params.maxDecibels).toDouble());
          }
        }
      }
      await _equalizer.setEnabled(eqEnabled);
    } catch (_) {}
  }

  Future<String?> _saveCover(String trackPath, Uint8List bytes) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final covers = Directory('${dir.path}${Platform.pathSeparator}covers');
      if (!await covers.exists()) await covers.create(recursive: true);
      var hash = 0;
      for (final unit in trackPath.codeUnits) {
        hash = (hash * 31 + unit) & 0x7fffffff;
      }
      final file = File('${covers.path}${Platform.pathSeparator}cover_$hash.img');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  String _baseName(String path) {
    final parts = path.split(Platform.pathSeparator);
    return parts.isEmpty ? path : parts.last;
  }
}

String _fmt(Duration d) {
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

String _freqLabel(double hz) {
  if (hz >= 1000) return '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)}k';
  return hz.toStringAsFixed(0);
}

class MusicPage extends StatefulWidget {
  final String? initialPath;
  final bool standalone;
  const MusicPage({super.key, this.initialPath, this.standalone = false});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final MusicController c = MusicController.instance;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChanged);
    c.init().then((_) async {
      final path = widget.initialPath;
      if (path == null) return;
      var i = c.tracks.indexWhere((t) => t.path == path);
      if (i < 0) {
        await c.addPaths([path]);
        i = c.tracks.indexWhere((t) => t.path == path);
      }
      if (i >= 0) await c.playAt(i);
    });
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'm4a', 'm4b', 'aac', 'wav', 'flac', 'ogg', 'opus'],
      allowMultiple: true,
    );
    if (result == null) return;
    final paths = result.files.map((f) => f.path).whereType<String>().toList();
    if (paths.isEmpty) return;
    await c.addPaths(paths);
  }

  void _openEqualizer() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const EqualizerSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
      children: [
        Row(
          children: [
            const Text('موسیقی', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
            const Spacer(),
            IconButton(tooltip: 'اکولایزر', onPressed: _openEqualizer, icon: const Icon(Icons.equalizer_rounded, color: gold)),
          ],
        ),
        const SizedBox(height: 14),
        _NowPlayingCard(controller: c),
        const SizedBox(height: 16),
        _GoldAction(text: 'افزودن موسیقی از دستگاه', icon: Icons.library_music_rounded, onTap: _pickFiles),
        const SizedBox(height: 22),
        Row(
          children: [
            const Text('فهرست پخش', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            Text('${c.tracks.length} آهنگ', style: const TextStyle(color: Colors.white38, fontSize: 12)),
            const Spacer(),
            if (c.tracks.isNotEmpty)
              TextButton(onPressed: c.clearAll, child: const Text('پاک کردن لیست', style: TextStyle(color: Colors.white54, fontSize: 12))),
          ],
        ),
        const SizedBox(height: 8),
        if (c.tracks.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18)),
            child: const Column(
              children: [
                Icon(Icons.queue_music_rounded, color: gold, size: 40),
                SizedBox(height: 10),
                Text('فهرست پخش خالی است', style: TextStyle(fontWeight: FontWeight.bold)),
                SizedBox(height: 6),
                Text('چند فایل موسیقی را با هم انتخاب کن تا به فهرست اضافه شوند.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          )
        else
          for (var i = 0; i < c.tracks.length; i++) _TrackTile(controller: c, index: i),
      ],
    );
    if (!widget.standalone) return content;
    return Scaffold(
      appBar: AppBar(title: const Text('FARDIN MUSIC'), leading: const BackButton()),
      body: SafeArea(child: content),
    );
  }
}

class _GoldAction extends StatelessWidget {
  final String text;
  final IconData icon;
  final VoidCallback onTap;
  const _GoldAction({required this.text, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 54,
        child: ElevatedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 20),
          label: Text(text),
          style: ElevatedButton.styleFrom(
            backgroundColor: gold,
            foregroundColor: const Color(0xFF17130B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
      );
}

class AlbumArt extends StatelessWidget {
  final Track? track;
  final double size;
  const AlbumArt({super.key, this.track, this.size = 190});

  @override
  Widget build(BuildContext context) {
    final art = track?.artPath;
    Widget child;
    if (art != null && File(art).existsSync()) {
      child = Image.file(
        File(art),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      child = _placeholder();
    }
    return ClipRRect(borderRadius: BorderRadius.circular(size > 80 ? 20 : 10), child: SizedBox(width: size, height: size, child: child));
  }

  Widget _placeholder() => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2A2114), panel])),
        child: Icon(Icons.music_note_rounded, color: gold.withValues(alpha: .7), size: size * 0.42),
      );
}

class _NowPlayingCard extends StatelessWidget {
  final MusicController controller;
  const _NowPlayingCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.player;
    final track = c.currentTrack;
    final artistText = [if (track != null && track.artist.isNotEmpty) track.artist, if (track != null && track.album.isNotEmpty) track.album].join(' • ');
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: gold.withValues(alpha: .25)),
      ),
      child: Column(
        children: [
          AlbumArt(track: track, size: 190),
          const SizedBox(height: 16),
          Text(track?.title ?? 'آهنگی انتخاب نشده', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            track == null ? 'از فهرست پخش یک آهنگ را انتخاب کن' : (artistText.isEmpty ? 'نام هنرمند در فایل ثبت نشده' : artistText),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 10),
          StreamBuilder<Duration?>(
            stream: p.durationStream,
            builder: (context, durSnap) {
              final duration = durSnap.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: p.positionStream,
                builder: (context, posSnap) {
                  final position = posSnap.data ?? Duration.zero;
                  final maxMs = duration.inMilliseconds.toDouble();
                  final value = maxMs <= 0 ? 0.0 : position.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble();
                  return Column(
                    children: [
                      Slider(
                        value: value,
                        max: maxMs <= 0 ? 1 : maxMs,
                        activeColor: gold,
                        inactiveColor: Colors.white12,
                        onChanged: maxMs <= 0 ? null : (v) => p.seek(Duration(milliseconds: v.round())),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_fmt(position), style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            Text(_fmt(duration), style: const TextStyle(color: Colors.white54, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'پخش تصادفی',
                onPressed: c.toggleShuffle,
                icon: Icon(Icons.shuffle_rounded, color: c.shuffle ? gold : Colors.white54),
              ),
              IconButton(
                tooltip: 'قبلی',
                onPressed: c.tracks.isEmpty ? null : c.previous,
                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 34),
              ),
              StreamBuilder<PlayerState>(
                stream: p.playerStateStream,
                builder: (context, snap) {
                  final state = snap.data;
                  final playing = state?.playing ?? false;
                  final busy = state?.processingState == ProcessingState.loading || state?.processingState == ProcessingState.buffering;
                  return GestureDetector(
                    onTap: c.togglePlay,
                    child: Container(
                      width: 66,
                      height: 66,
                      decoration: const BoxDecoration(color: gold, shape: BoxShape.circle),
                      child: busy
                          ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: bg, strokeWidth: 2.5))
                          : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: bg, size: 38),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: 'بعدی',
                onPressed: c.tracks.isEmpty ? null : c.next,
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 34),
              ),
              IconButton(
                tooltip: 'تکرار',
                onPressed: c.cycleRepeat,
                icon: Icon(c.repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: c.repeat == RepeatMode.off ? Colors.white54 : gold),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  final MusicController controller;
  final int index;
  const _TrackTile({required this.controller, required this.index});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final track = c.tracks[index];
    final isCurrent = c.currentIndex == index;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isCurrent ? gold.withValues(alpha: .5) : Colors.white.withValues(alpha: .05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => c.playAt(index),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              AlbumArt(track: track, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: isCurrent ? gold : Colors.white)),
                    const SizedBox(height: 2),
                    Text(track.artist.isEmpty ? 'نام هنرمند ثبت نشده' : track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ],
                ),
              ),
              if (isCurrent) const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.graphic_eq_rounded, color: gold, size: 18)),
              IconButton(tooltip: 'حذف از فهرست', onPressed: () => c.removeAt(index), icon: const Icon(Icons.close_rounded, color: Colors.white38, size: 20)),
            ],
          ),
        ),
      ),
    );
  }
}

class EqualizerSheet extends StatefulWidget {
  const EqualizerSheet({super.key});

  @override
  State<EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<EqualizerSheet> {
  final MusicController c = MusicController.instance;
  static const _presets = ['تخت', 'بیس', 'صدای انسان', 'راک'];

  @override
  void initState() {
    super.initState();
    c.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.equalizer_rounded, color: gold),
                const SizedBox(width: 10),
                const Text('اکولایزر', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                const Spacer(),
                Switch(value: c.eqEnabled, activeThumbColor: gold, onChanged: c.setEqEnabled),
              ],
            ),
            if (!c.supportsEqualizer)
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 8),
                child: Text('اعمال اکولایزر در اندروید انجام می‌شود؛ در این دستگاه تنظیمات ذخیره می‌شوند.', style: TextStyle(color: Colors.white38, fontSize: 11)),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _presets.length; i++)
                  ActionChip(
                    label: Text(_presets[i]),
                    backgroundColor: panel,
                    side: BorderSide(color: gold.withValues(alpha: .35)),
                    labelStyle: const TextStyle(color: Colors.white70, fontSize: 12),
                    onPressed: () => c.applyPreset(i),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < c.eqBands.length && i < c.eqGains.length; i++)
              Row(
                children: [
                  SizedBox(
                    width: 46,
                    child: Text('${_freqLabel(c.eqBands[i].centerFrequency)}Hz', style: const TextStyle(color: Colors.white54, fontSize: 11)),
                  ),
                  Expanded(
                    child: Slider(
                      value: c.eqGains[i].clamp(c.eqBands[i].minDecibels, c.eqBands[i].maxDecibels).toDouble(),
                      min: c.eqBands[i].minDecibels,
                      max: c.eqBands[i].maxDecibels,
                      activeColor: gold,
                      inactiveColor: Colors.white12,
                      onChanged: (v) => c.setBandGain(i, v),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text('${c.eqGains[i] >= 0 ? '+' : ''}${c.eqGains[i].toStringAsFixed(1)}dB', textAlign: TextAlign.end, style: const TextStyle(color: Colors.white54, fontSize: 10)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
