import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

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
  late final VideoPlayerController _controller;
  final MediaLibrary _library = MediaLibrary.instance;
  bool _ready = false;
  bool _controlsVisible = true;
  bool _fullscreen = false;
  bool _resumed = false;
  double _volume = 1;
  bool _muted = false;
  String? _error;
  VideoItem? _item;
  Timer? _hideTimer;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.path));
    _init();
  }

  Future<void> _init() async {
    await _library.init();
    _item = _library.find(widget.path);
    if (_item == null) {
      await _library.addFiles([widget.path]);
      _item = _library.find(widget.path);
    }
    try {
      await _controller.initialize();
    } catch (_) {
      if (mounted) setState(() => _error = 'این فایل قابل پخش نیست یا پشتیبانی نمی‌شود.');
      return;
    }
    if (!mounted) return;
    final saved = _item?.positionSeconds ?? 0;
    final total = _controller.value.duration.inMilliseconds / 1000;
    if (saved > 3 && saved < total - 3) {
      await _controller.seekTo(Duration(milliseconds: (saved * 1000).round()));
      _resumed = true;
    }
    await _controller.setVolume(_volume);
    unawaited(_controller.play());
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _persistProgress());
    if (mounted) {
      setState(() => _ready = true);
      _scheduleHide();
    }
  }

  Future<void> _persistProgress() async {
    final value = _controller.value;
    if (!value.isInitialized) return;
    await _library.updateProgress(widget.path, value.position, value.duration);
    _item = _library.find(widget.path);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controlsVisible) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _controller.value.isPlaying) setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _togglePlay() {
    final value = _controller.value;
    if (value.isPlaying) {
      _controller.pause();
    } else {
      if (value.position >= value.duration && value.duration > Duration.zero) {
        _controller.seekTo(Duration.zero);
      }
      unawaited(_controller.play());
    }
    _scheduleHide();
  }

  void _seekBy(int seconds) {
    final value = _controller.value;
    var target = value.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > value.duration) target = value.duration;
    _controller.seekTo(target);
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
    await _controller.setVolume(_muted ? 0 : _volume);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    final value = _controller.value;
    if (value.isInitialized) {
      _library.updateProgress(widget.path, value.position, value.duration);
    }
    _controller.dispose();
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
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final duration = value.duration;
        final totalMs = duration.inMilliseconds.toDouble();
        final posMs = value.position.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble();
        final aspect = value.aspectRatio <= 0 ? 16 / 9 : value.aspectRatio;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(child: AspectRatio(aspectRatio: aspect, child: VideoPlayer(_controller))),
              if (_controlsVisible) ...[
                _topBar(),
                _centerControls(value),
                _bottomBar(value, posMs, totalMs),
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
      },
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

  Widget _centerControls(VideoPlayerValue value) {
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
              child: Icon(
                value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: gold,
                size: 46,
              ),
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

  Widget _bottomBar(VideoPlayerValue value, double posMs, double totalMs) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 26, 14, 12),
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black.withValues(alpha: .80), Colors.transparent])),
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
                        _controller.seekTo(Duration(milliseconds: v.round()));
                        _scheduleHide();
                      },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Text(_fmtClock(value.position), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  const Text(' / ', style: TextStyle(color: Colors.white38, fontSize: 12)),
                  Text(_fmtClock(value.duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  const Spacer(),
                  IconButton(
                    tooltip: _muted ? 'باصدا' : 'بی‌صدا',
                    onPressed: _toggleMute,
                    icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white70, size: 22),
                  ),
                  SizedBox(
                    width: 96,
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
                          setState(() {
                            _volume = v;
                            _muted = v <= 0.001;
                          });
                          _controller.setVolume(v);
                          _scheduleHide();
                        },
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _fullscreen ? 'خروج از تمام‌صفحه' : 'تمام‌صفحه',
                    onPressed: _toggleFullscreen,
                    icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
