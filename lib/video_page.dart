import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'glass.dart';
import 'library.dart';
import 'theme.dart';

String _fmtClock(Duration d) {
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (d.inHours > 0) return '${d.inHours}:$minutes:$seconds';
  return '$minutes:$seconds';
}

class VideoPlayerPage extends StatefulWidget {
  final String path;
  const VideoPlayerPage({super.key, required this.path});

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final Player _player;
  late final VideoController _videoController;
  final MediaLibrary _library = MediaLibrary.instance;
  final List<SubtitleTrack> _externalSubtitles = [];

  bool _ready = false;
  bool _controlsVisible = true;
  bool _fullscreen = false;
  bool _resumed = false;
  double _volume = 1;
  bool _muted = false;
  double _brightness = 1;
  String? _error;
  VideoItem? _item;
  Timer? _hideTimer;
  Timer? _saveTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _buffering = false;
  AudioTrack? _currentAudio;
  SubtitleTrack? _currentSubtitle;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _videoController = VideoController(_player);
    _bindStreams();
    _init();
  }

  void _bindStreams() {
    _player.stream.position.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _player.stream.duration.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _player.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    });
    _player.stream.buffering.listen((v) {
      if (mounted) setState(() => _buffering = v);
    });
    _player.stream.completed.listen((v) {
      if (v) _persistProgress();
    });
    _player.stream.track.listen((t) {
      if (mounted) {
        setState(() {
          _currentAudio = t.audio;
          _currentSubtitle = t.subtitle;
        });
      }
    });
    _player.stream.error.listen((e) {
      if (mounted && _error == null) setState(() => _error = 'این فایل قابل پخش نیست یا پشتیبانی نمی‌شود.');
    });
  }

  Future<void> _init() async {
    await _library.init();
    _item = _library.find(widget.path);
    if (_item == null) {
      await _library.addFiles([widget.path]);
      _item = _library.find(widget.path);
    }
    try {
      await _player.open(Media(Uri.file(widget.path).toString()), play: false);
    } catch (_) {
      if (mounted) setState(() => _error = 'این فایل قابل پخش نیست یا پشتیبانی نمی‌شود.');
      return;
    }
    if (!mounted) return;
    await _player.setVolume(_volume * 100);
    final saved = _item?.positionSeconds ?? 0;
    final total = _player.state.duration.inMilliseconds / 1000;
    if (saved > 3 && (total <= 0 || saved < total - 3)) {
      try {
        await _player.seek(Duration(milliseconds: (saved * 1000).round()));
        _resumed = true;
      } catch (_) {}
    }
    await _player.play();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _persistProgress());
    if (mounted) {
      setState(() => _ready = true);
      _scheduleHide();
    }
  }

  Future<void> _persistProgress() async {
    if (_duration <= Duration.zero) return;
    await _library.updateProgress(widget.path, _position, _duration);
    _item = _library.find(widget.path);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controlsVisible) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing) setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    if (_position >= _duration && _duration > Duration.zero) {
      await _player.seek(Duration.zero);
    }
    await _player.playOrPause();
    _scheduleHide();
  }

  Future<void> _seekBy(int seconds) async {
    var target = _position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    await _player.seek(target);
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    if (_fullscreen) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    }
    _scheduleHide();
  }

  Future<void> _toggleFavourite() async {
    await _library.toggleFavourite(widget.path);
    _item = _library.find(widget.path);
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _player.setVolume(_muted ? 0 : _volume * 100);
  }

  Future<void> _setVolume(double v) async {
    setState(() {
      _volume = v;
      _muted = v <= 0.001;
    });
    await _player.setVolume(v * 100);
  }

  Future<void> _pickSubtitle() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['srt', 'vtt', 'ass', 'ssa'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final name = path.split(Platform.pathSeparator).last;
    final track = SubtitleTrack.uri(path, title: name);
    _externalSubtitles.add(track);
    try {
      await _player.setSubtitleTrack(track);
    } catch (_) {}
    _scheduleHide();
  }

  void _openSubtitleSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: StreamBuilder<Tracks>(
          stream: _player.stream.tracks,
          initialData: _player.state.tracks,
          builder: (context, tracksSnap) => StreamBuilder<Track>(
            stream: _player.stream.track,
            initialData: _player.state.track,
            builder: (context, trackSnap) {
              final embedded = (tracksSnap.data?.subtitle ?? const <SubtitleTrack>[])
                  .where((t) => t.id != 'auto' && t.id != 'no')
                  .toList();
              final entries = <SubtitleTrack>[...embedded, ..._externalSubtitles];
              final current = trackSnap.data?.subtitle;
              final currentId = current?.id;
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  Row(
                    children: [
                      const Icon(Icons.subtitles_rounded, color: gold),
                      const SizedBox(width: 10),
                      const Text('زیرنویس', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () async {
                          Navigator.pop(sheetContext);
                          await _pickSubtitle();
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 18, color: gold),
                        label: const Text('فایل جداگانه', style: TextStyle(color: gold)),
                      ),
                    ],
                  ),
                  if (entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'این فایل زیرنویس داخلی ندارد. می‌توانی فایل زیرنویس جداگانه (srt / vtt / ass) اضافه کنی.',
                        style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.7),
                      ),
                    ),
                  _TrackOption(
                    label: 'خودکار',
                    selected: currentId == 'auto',
                    onTap: () async {
                      await _player.setSubtitleTrack(SubtitleTrack.auto());
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                  _TrackOption(
                    label: 'خاموش',
                    selected: currentId == 'no' || current == null,
                    onTap: () async {
                      await _player.setSubtitleTrack(SubtitleTrack.no());
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                  for (var i = 0; i < entries.length; i++)
                    _TrackOption(
                      label: _subtitleLabel(entries[i], i),
                      selected: currentId != null && currentId == entries[i].id,
                      onTap: () async {
                        try {
                          await _player.setSubtitleTrack(entries[i]);
                        } catch (_) {}
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _openAudioSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: StreamBuilder<Tracks>(
          stream: _player.stream.tracks,
          initialData: _player.state.tracks,
          builder: (context, tracksSnap) => StreamBuilder<Track>(
            stream: _player.stream.track,
            initialData: _player.state.track,
            builder: (context, trackSnap) {
              final tracks = (tracksSnap.data?.audio ?? const <AudioTrack>[])
                  .where((t) => t.id != 'auto' && t.id != 'no')
                  .toList();
              final currentId = trackSnap.data?.audio.id;
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  const Row(
                    children: [
                      Icon(Icons.audiotrack_rounded, color: gold),
                      SizedBox(width: 10),
                      Text('ترک صوتی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (tracks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('ترک صوتی دیگری در این فایل پیدا نشد.', style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  _TrackOption(
                    label: 'خودکار',
                    selected: currentId == 'auto' || currentId == null,
                    onTap: () async {
                      await _player.setAudioTrack(AudioTrack.auto());
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                  for (var i = 0; i < tracks.length; i++)
                    _TrackOption(
                      label: _audioLabel(tracks[i], i),
                      selected: currentId != null && currentId == tracks[i].id,
                      onTap: () async {
                        try {
                          await _player.setAudioTrack(tracks[i]);
                        } catch (_) {}
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _openBrightnessSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Row(
                  children: [
                    Icon(Icons.brightness_6_rounded, color: gold),
                    SizedBox(width: 10),
                    Text('روشنایی تصویر', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.brightness_low_rounded, color: Colors.white54),
                    Expanded(
                      child: Slider(
                        value: _brightness,
                        min: 0.2,
                        max: 1.0,
                        activeColor: gold,
                        inactiveColor: Colors.white24,
                        onChanged: (v) {
                          setState(() => _brightness = v);
                          setSheet(() {});
                        },
                      ),
                    ),
                    const Icon(Icons.brightness_high_rounded, color: gold),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _subtitleLabel(SubtitleTrack track, int index) {
    final title = (track.title ?? '').trim();
    final language = (track.language ?? '').trim();
    final hasLang = language.isNotEmpty && language != 'und';
    if (title.isNotEmpty) {
      if (hasLang && !title.toLowerCase().contains(language.toLowerCase())) return '$title ($language)';
      return title;
    }
    if (hasLang) return language;
    return track.uri ? 'فایل زیرنویس ${index + 1}' : 'زیرنویس ${index + 1}';
  }

  String _audioLabel(AudioTrack track, int index) {
    final title = (track.title ?? '').trim();
    final language = (track.language ?? '').trim();
    final hasLang = language.isNotEmpty && language != 'und';
    final parts = <String>[];
    if (title.isNotEmpty) parts.add(title);
    if (hasLang) parts.add(language);
    if (track.channels != null && track.channels!.isNotEmpty) parts.add(track.channels!);
    if (parts.isEmpty) return 'ترک صوتی ${index + 1}';
    return parts.join(' • ');
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_duration > Duration.zero) {
      _library.updateProgress(widget.path, _position, _duration);
    }
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline_rounded, color: gold, size: 46),
                      const SizedBox(height: 14),
                      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 18),
                      OutlinedButton(
                        onPressed: () => Navigator.maybePop(context),
                        style: OutlinedButton.styleFrom(foregroundColor: gold, side: const BorderSide(color: gold)),
                        child: const Text('بازگشت'),
                      ),
                    ],
                  ),
                ),
              )
            : !_ready
                ? const Center(child: CircularProgressIndicator(color: gold))
                : _playerView(),
      ),
    );
  }

  Widget _playerView() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Video(
            controller: _videoController,
            controls: NoVideoControls,
            fit: BoxFit.contain,
            subtitleViewConfiguration: const SubtitleViewConfiguration(
              style: TextStyle(
                height: 1.4,
                fontSize: 22,
                color: Colors.white,
                backgroundColor: Color(0xAA000000),
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
              padding: EdgeInsets.fromLTRB(24, 0, 24, 44),
            ),
          ),
          if (_brightness < 1)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: (1 - _brightness) * 0.8)),
              ),
            ),
          if (_controlsVisible) ...[
            _topBar(),
            _centerControls(),
            _bottomBar(),
          ],
          if (_resumed && _controlsVisible)
            Positioned(
              top: 64,
              left: 0,
              right: 0,
              child: Center(
                child: GlassPanel(
                  radius: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: const Text('ادامه از آخرین نقطه', style: TextStyle(color: gold, fontSize: 12)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _topBar() {
    final title = _item?.title ?? widget.path.split(Platform.pathSeparator).last;
    final favourite = _item?.favourite ?? false;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 6, 10, 18),
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: .75), Colors.transparent])),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
            ),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
            IconButton(
              tooltip: 'علاقه‌مندی',
              onPressed: _toggleFavourite,
              icon: Icon(favourite ? Icons.star_rounded : Icons.star_border_rounded, color: favourite ? gold : Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  Widget _centerControls() {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: '۱۰ ثانیه عقب',
            onPressed: () => _seekBy(-10),
            icon: const Icon(Icons.replay_10_rounded, color: Colors.white, size: 40),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: _togglePlay,
            child: Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), shape: BoxShape.circle, border: Border.all(color: gold.withValues(alpha: .55))),
              child: _buffering
                  ? const Padding(padding: EdgeInsets.all(22), child: CircularProgressIndicator(color: gold, strokeWidth: 2.5))
                  : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: gold, size: 46),
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: '۱۰ ثانیه جلو',
            onPressed: () => _seekBy(10),
            icon: const Icon(Icons.forward_10_rounded, color: Colors.white, size: 40),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final totalMs = _duration.inMilliseconds.toDouble();
    final posMs = _position.inMilliseconds.clamp(0, _duration.inMilliseconds).toDouble();
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 26, 14, 10),
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black.withValues(alpha: .82), Colors.transparent])),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                value: posMs,
                max: totalMs <= 0 ? 1 : totalMs,
                activeColor: gold,
                inactiveColor: Colors.white24,
                onChanged: totalMs <= 0
                    ? null
                    : (v) {
                        _player.seek(Duration(milliseconds: v.round()));
                        _scheduleHide();
                      },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Text(_fmtClock(_position), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  const Text(' / ', style: TextStyle(color: Colors.white38, fontSize: 12)),
                  Text(_fmtClock(_duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  const Spacer(),
                  IconButton(
                    tooltip: 'زیرنویس',
                    onPressed: _openSubtitleSheet,
                    icon: Icon(Icons.subtitles_rounded, color: _currentSubtitle != null && _currentSubtitle!.id != 'no' ? gold : Colors.white70, size: 22),
                  ),
                  IconButton(
                    tooltip: 'ترک صوتی',
                    onPressed: _openAudioSheet,
                    icon: const Icon(Icons.audiotrack_rounded, color: Colors.white70, size: 22),
                  ),
                  IconButton(
                    tooltip: 'روشنایی',
                    onPressed: _openBrightnessSheet,
                    icon: Icon(Icons.brightness_6_rounded, color: _brightness < 1 ? gold : Colors.white70, size: 22),
                  ),
                  IconButton(
                    tooltip: _fullscreen ? 'خروج از تمام‌صفحه' : 'تمام‌صفحه',
                    onPressed: _toggleFullscreen,
                    icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: _muted ? 'باصدا' : 'بی‌صدا',
                  onPressed: _toggleMute,
                  icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white70, size: 22),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    ),
                    child: Slider(
                      value: _muted ? 0 : _volume,
                      activeColor: gold,
                      inactiveColor: Colors.white24,
                      onChanged: (v) {
                        _setVolume(v);
                        _scheduleHide();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _TrackOption({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: selected ? gold.withValues(alpha: .14) : Colors.white.withValues(alpha: .04),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? gold.withValues(alpha: .55) : Colors.white.withValues(alpha: .08)),
            ),
            child: Row(
              children: [
                Expanded(child: Text(label, style: TextStyle(color: selected ? gold : Colors.white, fontWeight: selected ? FontWeight.bold : FontWeight.normal))),
                if (selected) const Icon(Icons.check_rounded, color: gold, size: 20),
              ],
            ),
          ),
        ),
      );
}
