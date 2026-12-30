import 'package:flutter/material.dart';

import '../../services/app_units.dart';
import '../../services/streaming/streaming_catalogs.dart';

/// A service's name in its own colors. Text, not its logo file: the app is
/// not affiliated with any of them and bundles none of their artwork.
class ServiceWordmark extends StatelessWidget {
  final StreamingService service;

  const ServiceWordmark({super.key, required this.service});

  static ({String text, Color ink, List<Color> ground}) _brandOf(
    StreamingService service,
  ) =>
      switch (service) {
        StreamingService.netflix => (
            text: 'NETFLIX',
            ink: const Color(0xFFE50914),
            ground: const [Color(0xFF1A0204), Color(0xFF000000)],
          ),
        StreamingService.prime => (
            text: 'prime video',
            ink: const Color(0xFFFFFFFF),
            ground: const [Color(0xFF1399FF), Color(0xFF0B4FA8)],
          ),
        StreamingService.disney => (
            text: 'Disney+',
            ink: const Color(0xFFFFFFFF),
            ground: const [Color(0xFF01696F), Color(0xFF010B2E)],
          ),
        StreamingService.hboMax => (
            text: 'HBO max',
            ink: const Color(0xFFFFFFFF),
            ground: const [Color(0xFF3A3A3F), Color(0xFF000000)],
          ),
        StreamingService.appleTv => (
            text: 'Apple TV+',
            ink: const Color(0xFF111111),
            ground: const [Color(0xFFFFFFFF), Color(0xFFC9CCD2)],
          ),
        StreamingService.hulu => (
            text: 'hulu',
            ink: const Color(0xFF1CE783),
            ground: const [Color(0xFF0B2A1E), Color(0xFF040D09)],
          ),
        StreamingService.paramount => (
            text: 'Paramount+',
            ink: const Color(0xFFFFFFFF),
            ground: const [Color(0xFF0A6CFF), Color(0xFF0033A8)],
          ),
      };

  @override
  Widget build(BuildContext context) {
    final brand = _brandOf(service);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(context.rem(AppRem.radiusXl)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: brand.ground,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(context.rem(AppRem.md)),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              brand.text,
              maxLines: 1,
              style: TextStyle(
                color: brand.ink,
                fontSize: AppType.display,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
