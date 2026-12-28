import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import 'glass.dart';
import 'theme.dart';

class FardinIntro extends StatefulWidget {
  final VoidCallback onFinished;
  const FardinIntro({super.key, required this.onFinished});

  @override
  State<FardinIntro> createState() => _FardinIntroState();
}

class _FardinIntroState extends State<FardinIntro> with TickerProviderStateMixin {
  late final AnimationController _time;
  late final AnimationController _flash;
  final List<Timer> _timers = [];
  _StormSound? _sound;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _time = AnimationController(vsync: this, duration: const Duration(seconds: 5));
    _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _time.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finish();
    });
    _time.forward();
    for (final ms in [850, 2300, 3850]) {
      _timers.add(Timer(Duration(milliseconds: ms), () {
        if (mounted) _flash.forward(from: 0);
      }));
    }
    _startSound();
  }

  Future<void> _startSound() async {
    try {
      final sound = await _StormSound.create();
      if (!mounted) {
        sound.dispose();
        return;
      }
      _sound = sound;
      unawaited(sound.play());
    } catch (_) {}
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _sound?.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _time.dispose();
    _flash.dispose();
    _sound?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      body: AnimatedBuilder(
        animation: Listenable.merge([_time, _flash]),
        builder: (context, _) {
          final t = _time.value;
          final appear = (t / 0.3).clamp(0.0, 1.0).toDouble();
          final fadeOut = t > 0.9 ? (1 - (t - 0.9) / 0.1).clamp(0.0, 1.0).toDouble() : 1.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _StormPainter(progress: t, flash: _flash.value)),
              Center(
                child: Opacity(
                  opacity: appear * fadeOut,
                  child: Transform.scale(
                    scale: 0.92 + 0.08 * appear,
                    child: const FardinWordmark(scale: 1.15),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 56,
                child: Opacity(
                  opacity: fadeOut,
                  child: Center(
                    child: SizedBox(
                      width: 150,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: t, color: gold, backgroundColor: Colors.white12, minHeight: 3),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StormPainter extends CustomPainter {
  final double progress;
  final double flash;
  _StormPainter({required this.progress, required this.flash});

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF04050A), Color(0xFF0E1524), Color(0xFF05060A)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    if (flash > 0.01) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFBFD4FF).withValues(alpha: 0.26 * flash));
    }

    final cloudRandom = math.Random(11);
    final cloudBase = Color.lerp(const Color(0xFF1B2233), const Color(0xFF35405A), flash.clamp(0.0, 1.0).toDouble())!;
    for (var i = 0; i < 15; i++) {
      final startX = cloudRandom.nextDouble();
      final y = size.height * (0.02 + cloudRandom.nextDouble() * 0.5);
      final radius = size.width * (0.20 + cloudRandom.nextDouble() * 0.32);
      final speed = 0.06 + cloudRandom.nextDouble() * 0.14;
      final x = ((startX + progress * speed) % 1.5 - 0.25) * size.width;
      final paint = Paint()
        ..color = cloudBase.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 34);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }

    final rainRandom = math.Random(23);
    final rainPaint = Paint()
      ..color = const Color(0xFFA9C0E4).withValues(alpha: 0.34)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 140; i++) {
      final xBase = rainRandom.nextDouble();
      final offset = rainRandom.nextDouble();
      final speed = 1.1 + rainRandom.nextDouble() * 1.1;
      final length = 9 + rainRandom.nextDouble() * 15;
      final fall = (progress * speed + offset) % 1.0;
      final y = fall * (size.height + 40) - 20;
      final x = xBase * size.width - fall * size.height * 0.10;
      canvas.drawLine(Offset(x, y), Offset(x - length * 0.35, y + length), rainPaint);
    }

    if (flash > 0.03) {
      final bolt = Paint()
        ..color = const Color(0xFFEAF1FF).withValues(alpha: (0.9 * flash).clamp(0.0, 1.0).toDouble())
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke;
      final path = Path();
      var bx = size.width * 0.68;
      var by = size.height * 0.06;
      path.moveTo(bx, by);
      for (var i = 0; i < 6; i++) {
        bx += (i.isEven ? -1 : 1) * size.width * 0.035;
        by += size.height * 0.07;
        path.lineTo(bx, by);
      }
      canvas.drawPath(path, bolt);
    }
  }

  @override
  bool shouldRepaint(covariant _StormPainter oldDelegate) => oldDelegate.progress != progress || oldDelegate.flash != flash;
}

class _StormSound {
  final AudioPlayer player;
  _StormSound(this.player);

  static Future<_StormSound> create() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}fardin_intro_storm.wav');
    if (!await file.exists() || await file.length() < 1000) {
      await file.writeAsBytes(_buildStormWav(), flush: true);
    }
    final player = AudioPlayer();
    await player.setFilePath(file.path, tag: const MediaItem(id: 'fardin_intro_storm', title: 'FARDIN PLAYER'));
    await player.setVolume(0.9);
    return _StormSound(player);
  }

  Future<void> play() => player.play();

  void dispose() {
    try {
      player.stop();
      player.dispose();
    } catch (_) {}
  }
}

Uint8List _buildStormWav() {
  const sampleRate = 22050;
  const seconds = 6;
  final total = sampleRate * seconds;
  final random = math.Random(1337);
  final byteData = ByteData(44 + total * 2);

  void writeString(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      byteData.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  writeString(0, 'RIFF');
  byteData.setUint32(4, 36 + total * 2, Endian.little);
  writeString(8, 'WAVE');
  writeString(12, 'fmt ');
  byteData.setUint32(16, 16, Endian.little);
  byteData.setUint16(20, 1, Endian.little);
  byteData.setUint16(22, 1, Endian.little);
  byteData.setUint32(24, sampleRate, Endian.little);
  byteData.setUint32(28, sampleRate * 2, Endian.little);
  byteData.setUint16(32, 2, Endian.little);
  byteData.setUint16(34, 16, Endian.little);
  writeString(36, 'data');
  byteData.setUint32(40, total * 2, Endian.little);

  var rainLow = 0.0;
  var thunderLow = 0.0;
  const burstStarts = [0.7, 3.1];
  const burstLens = [2.6, 2.8];
  for (var i = 0; i < total; i++) {
    final t = i / sampleRate;
    final white = random.nextDouble() * 2 - 1;
    rainLow += (white - rainLow) * 0.12;
    thunderLow += (white - thunderLow) * 0.018;
    var thunder = 0.0;
    for (var b = 0; b < burstStarts.length; b++) {
      final dt = t - burstStarts[b];
      if (dt > 0 && dt < burstLens[b]) {
        final attack = (dt / 0.08).clamp(0.0, 1.0);
        final decay = math.exp(-dt * 1.6);
        thunder += thunderLow * attack * decay * 2.4;
      }
    }
    final rain = (white * 0.30 + rainLow * 0.85) * 0.14;
    final fade = t > 5.4 ? ((6.0 - t) / 0.6).clamp(0.0, 1.0) : 1.0;
    final value = ((rain + thunder) * fade).clamp(-1.0, 0.98).toDouble();
    byteData.setInt16(44 + i * 2, (value * 32767).round(), Endian.little);
  }
  return byteData.buffer.asUint8List();
}
