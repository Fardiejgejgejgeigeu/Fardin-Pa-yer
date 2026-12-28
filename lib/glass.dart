import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'theme.dart';

class FardinWordmark extends StatelessWidget {
  final double scale;
  const FardinWordmark({super.key, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFBE79B), gold, Color(0xFF9C7C2E)],
          ).createShader(bounds),
          child: Text(
            'FARDIN',
            style: GoogleFonts.orbitron(
              fontSize: 44 * scale,
              fontWeight: FontWeight.w900,
              letterSpacing: 7 * scale,
              color: Colors.white,
              height: 1.05,
            ),
          ),
        ),
        Text(
          'PLAYER',
          style: GoogleFonts.orbitron(
            fontSize: 15 * scale,
            letterSpacing: 10 * scale,
            color: Colors.white70,
          ),
        ),
      ],
    );
  }
}

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final Color tint;
  final bool glow;
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.blur = 18,
    this.tint = const Color(0xB315171C),
    this.glow = false,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white.withValues(alpha: .10), tint, Colors.white.withValues(alpha: .04)],
            ),
            border: Border.all(color: glow ? gold.withValues(alpha: .55) : Colors.white.withValues(alpha: .14)),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 24, offset: const Offset(0, 10))],
          ),
          child: child,
        ),
      ),
    );
  }
}
