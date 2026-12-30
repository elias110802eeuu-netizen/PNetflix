import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tv_mode_service.dart';

/// How far the picture is taken up on a television.
enum TvUpscale {
  off(0),
  to2k(1440),
  to4k(2160);

  const TvUpscale(this.height);

  /// The height it is drawn at, where the television lets the app draw it.
  final int height;
}

/// Redraws a film at a higher resolution than it came in, on televisions.
///
/// Three steps, all on the GPU: smooth the grain and the compression blocks,
/// scale with a sharper filter than the usual one, and bring the edges back.
/// Phones never use it: the screen is too small to show it, and it costs
/// battery. It starts off, because a weak television may not keep up.
abstract final class TvUpscaler {
  static const _key = 'player_tv_upscale';

  static final ValueNotifier<TvUpscale> level = ValueNotifier(TvUpscale.off);

  static bool get isAvailable => TvModeService.isTv.value;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    level.value =
        TvUpscale.values.asNameMap()[prefs.getString(_key)] ?? TvUpscale.off;
  }

  static Future<void> set(TvUpscale value) async {
    level.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value.name);
  }

  /// The pixels the television gives the app. Many 4K ones give it 1080p.
  static Size get _screen =>
      PlatformDispatcher.instance.views.firstOrNull?.physicalSize ?? Size.zero;

  /// The levels that change something on a [screen] of that size. One that
  /// draws at 1080p gets a single "on", which cleans and sharpens.
  static List<TvUpscale> levelsFor(Size screen) => [
    TvUpscale.off,
    TvUpscale.to2k,
    if (screen.shortestSide > TvUpscale.to2k.height) TvUpscale.to4k,
  ];

  static List<TvUpscale> get levels => levelsFor(_screen);

  /// The height the picture ends up at: never more than the screen has.
  static int heightFor(TvUpscale value, Size screen) =>
      value.height < screen.shortestSide
      ? value.height
      : screen.shortestSide.toInt();

  static int targetHeight(TvUpscale value) => heightFor(value, _screen);

  /// Puts the current level on [player], before or during a film.
  static Future<void> apply(Player player, VideoController controller) async {
    if (!isAvailable) return;
    try {
      final dynamic platform = player.platform;
      if (platform == null) return;
      final on = level.value != TvUpscale.off;
      final shader = on ? await _shaderPath() : '';
      await platform.setProperty('scale', on ? 'spline36' : 'bilinear');
      await platform.setProperty('glsl-shaders', shader);
      final height = targetHeight(level.value);
      await controller.setSize(
        width: on ? (height * 16 / 9).round() : null,
        height: on ? height : null,
      );
    } catch (e) {
      // The film matters more than the enhancement: it plays on without it.
      debugPrint('[TvUpscaler] $e');
    }
  }

  /// mpv reads shaders from a file.
  static Future<String> _shaderPath() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/tv_upscale.glsl');
    await file.writeAsString(shader, flush: true);
    return file.path;
  }

  /// Skipped for a source above 1080p, which has the detail already.
  @visibleForTesting
  static const shader = '''
//!HOOK LUMA
//!BIND HOOKED
//!WHEN HOOKED.h 1100 <
//!DESC PNetflix: smooth grain and blocks
#define RANGE 0.06
vec4 hook() {
    float c = HOOKED_tex(HOOKED_pos).x, sum = c, total = 1.0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        if (x == 0 && y == 0) continue;
        float v = HOOKED_texOff(vec2(float(x), float(y))).x, d = (v - c) / RANGE;
        float w = exp(-d * d) * ((x == 0 || y == 0) ? 0.7 : 0.45);
        sum += v * w;
        total += w;
    }
    return vec4(sum / total, 0.0, 0.0, 1.0);
}

//!HOOK OUTPUT
//!BIND HOOKED
//!BIND LUMA
//!WHEN LUMA.h 1100 <
//!DESC PNetflix: bring the edges back
#define STRENGTH 1.0
vec4 hook() {
    vec4 c = HOOKED_tex(HOOKED_pos);
    vec3 n = HOOKED_texOff(vec2(0.0, -1.0)).rgb, s = HOOKED_texOff(vec2(0.0, 1.0)).rgb;
    vec3 e = HOOKED_texOff(vec2(1.0, 0.0)).rgb, w = HOOKED_texOff(vec2(-1.0, 0.0)).rgb;
    vec3 lo = min(c.rgb, min(min(n, s), min(e, w)));
    vec3 hi = max(c.rgb, max(max(n, s), max(e, w)));
    vec3 room = sqrt(clamp(min(lo, 1.0 - hi) / max(hi, vec3(0.0001)), 0.0, 1.0));
    vec3 k = -room * mix(0.125, 0.2, STRENGTH);
    return vec4(clamp((c.rgb + (n + s + e + w) * k) / (1.0 + 4.0 * k), 0.0, 1.0), c.a);
}
''';
}
