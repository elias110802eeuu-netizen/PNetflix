/// Turns a vertical drag into a level that can go past its normal maximum.
///
/// 1 is the normal maximum. A drag that reaches it from below stops there for
/// a moment, so going beyond is a decision and not an accident.
class SwipeLevel {
  final double start;
  final double max;

  const SwipeLevel({required this.start, required this.max});

  /// How much a drag over the whole height changes.
  static const _span = 1.5;

  /// How far past 1 the finger goes before the level follows.
  static const _hold = 0.12;

  /// The level after dragging [up] pixels, down being negative, on a surface
  /// [height] tall.
  double after(double up, double height) {
    if (height <= 0) return start;
    var level = start + up / height * _span;
    if (start <= 1 && level > 1) {
      level = level < 1 + _hold ? 1 : level - _hold;
    }
    return level.clamp(0, max);
  }
}
