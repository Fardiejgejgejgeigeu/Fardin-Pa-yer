import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'glass.dart';
import 'theme.dart';

class AppLock {
  static const _kPin = 'app_lock_pin';
  static const _kBiometric = 'app_lock_biometric';
  static bool lockVisible = false;

  static Future<String> pin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPin) ?? '';
  }

  static Future<bool> isEnabled() async => (await pin()).length == 4;

  static Future<void> setPin(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPin, value);
  }

  static Future<void> clearPin() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPin);
    await prefs.setBool(_kBiometric, false);
  }

  static Future<bool> biometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kBiometric) ?? false;
  }

  static Future<void> setBiometric(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kBiometric, value);
  }

  static Future<bool> biometricSupported() async {
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      final canCheck = await auth.canCheckBiometrics;
      return supported && canCheck;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric() async {
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: 'برای باز کردن قفل FARDIN PLAYER',
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }
}

class AppLockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const AppLockScreen({super.key, required this.onUnlocked});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> with SingleTickerProviderStateMixin {
  String _pin = '';
  String _entered = '';
  bool _bioEnabled = false;
  late final AnimationController _shake;
  String? _hint;

  @override
  void initState() {
    super.initState();
    AppLock.lockVisible = true;
    _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
    _load();
  }

  Future<void> _load() async {
    _pin = await AppLock.pin();
    final bio = await AppLock.biometricEnabled();
    if (!mounted) return;
    setState(() => _bioEnabled = bio);
    if (bio && await AppLock.biometricSupported()) {
      await _tryBiometric();
    }
  }

  Future<void> _tryBiometric() async {
    if (!mounted) return;
    final ok = await AppLock.authenticateBiometric();
    if (ok && mounted) _unlock();
  }

  void _unlock() {
    AppLock.lockVisible = false;
    widget.onUnlocked();
  }

  void _press(String digit) {
    if (_entered.length >= 4) return;
    setState(() {
      _entered += digit;
      _hint = null;
    });
    if (_entered.length == 4) {
      Future<void>.delayed(const Duration(milliseconds: 120), _check);
    }
  }

  void _backspace() {
    if (_entered.isEmpty) return;
    setState(() => _entered = _entered.substring(0, _entered.length - 1));
  }

  void _check() {
    if (!mounted) return;
    if (_entered == _pin && _pin.length == 4) {
      _unlock();
      return;
    }
    setState(() {
      _entered = '';
      _hint = 'رمز اشتباه است؛ دوباره امتحان کن.';
    });
    _shake.forward(from: 0);
  }

  Future<void> _forgotPin() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: panel,
        title: const Text('رمز را فراموش کردی؟'),
        content: const Text('اگر رمز چهاررقمی را فراموش کرده‌ای، قفل برنامه حذف می‌شود و می‌توانی رمز جدید در تنظیمات تعیین کنی.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('لغو', style: TextStyle(color: Colors.white54))),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حذف قفل و باز کردن', style: TextStyle(color: gold))),
        ],
      ),
    );
    if (reset == true) {
      await AppLock.clearPin();
      if (mounted) _unlock();
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    AppLock.lockVisible = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF090A0D), Color(0xFF12100B), Color(0xFF06060A)]),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              const FardinWordmark(scale: 1.05),
              const SizedBox(height: 34),
              AnimatedBuilder(
                animation: _shake,
                builder: (context, child) {
                  final t = _shake.value;
                  final dx = t == 0 ? 0.0 : (1 - t) * 18 * math.sin(t * math.pi * 6);
                  return Transform.translate(offset: Offset(dx, 0), child: child);
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 4; i++)
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _entered.length ? gold : Colors.transparent,
                          border: Border.all(color: i < _entered.length ? gold : Colors.white24, width: 2),
                          boxShadow: i < _entered.length ? [BoxShadow(color: gold.withValues(alpha: .5), blurRadius: 10)] : null,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 20,
                child: Text(_hint ?? '', style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12)),
              ),
              const Spacer(),
              _keypad(),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _forgotPin,
                child: const Text('رمز را فراموش کردی؟', style: TextStyle(color: Colors.white38, fontSize: 12)),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _keypad() {
    final digits = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];
    Widget key(Widget child, {VoidCallback? onTap}) => SizedBox(
          width: 76,
          height: 76,
          child: InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: onTap,
            child: GlassPanel(
              radius: 40,
              blur: 14,
              padding: EdgeInsets.zero,
              child: Center(child: child),
            ),
          ),
        );
    Widget digitKey(String d) => key(Text(d, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: Colors.white)), onTap: () => _press(d));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < 3; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var col = 0; col < 3; col++) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: digitKey(digits[row * 3 + col])),
              ],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _bioEnabled
                  ? key(const Icon(Icons.fingerprint_rounded, color: gold, size: 30), onTap: _tryBiometric)
                  : key(const Icon(Icons.fingerprint_rounded, color: Colors.white24, size: 30)),
            ),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: digitKey('0')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: key(const Icon(Icons.backspace_outlined, color: Colors.white70, size: 24), onTap: _backspace),
            ),
          ],
        ),
      ],
    );
  }
}
