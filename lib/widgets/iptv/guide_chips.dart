import 'package:flutter/material.dart';

import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../common/focus_fill.dart';

/// Filters in a line that scrolls: what each says, whether it is chosen, and
/// what choosing it does.
class GuideChips extends StatefulWidget {
  final List<(String, bool, VoidCallback)> chips;

  const GuideChips(this.chips, {super.key});

  @override
  State<GuideChips> createState() => _GuideChipsState();
}

class _GuideChipsState extends State<GuideChips> {
  /// On the last chosen chip, to bring it into view: a page opened on
  /// "Cartoons" showed a row where nothing seemed chosen.
  final _chosen = GlobalKey();

  String get _label =>
      widget.chips.where((c) => c.$2).map((c) => c.$1).lastOrNull ?? '';

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(GuideChips old) {
    super.didUpdateWidget(old);
    final before = old.chips.where((c) => c.$2).map((c) => c.$1).lastOrNull;
    if ((before ?? '') != _label) _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _chosen.currentContext;
    if (chip != null && mounted) Scrollable.ensureVisible(chip, alignment: 0.5);
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final radius = context.rem(1.25);
    return SizedBox(
      height: AppSpacing.textScaledHeight(context, 46),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.pageInset(context),
          vertical: context.rem(AppRem.xs),
        ),
        child: Row(
          children: [
            for (final chip in widget.chips) _buildChip(context, chip, radius),
          ],
        ),
      ),
    );
  }

  Widget _buildChip(
    BuildContext context,
    (String, bool, VoidCallback) chip,
    double radius,
  ) {
    final (label, isSelected, onTap) = chip;
    return Padding(
      key: isSelected && label == _label ? _chosen : null,
      padding: EdgeInsetsDirectional.only(end: context.rem(AppRem.sm)),
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? AppColors.accent : AppColors.inkAlpha(0.06),
          borderRadius: BorderRadius.circular(radius),
          child: FocusFill(
            radius: radius,
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.rem(0.875)),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.onAccent
                          : AppColors.inkMuted,
                      fontSize: AppType.captionPlus,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
