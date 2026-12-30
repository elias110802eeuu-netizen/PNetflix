import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/hub_controller.dart';
import 'activate_keys.dart';
import 'focus_cue.dart';
import 'tv_focus_bridge.dart';

/// The section switcher: a line of plain words, the current one underlined.
///
/// On a phone it is a row of its own under [TopBar]; on wider screens it sits
/// inside that bar. It scrolls sideways when the width cannot hold it.
///
/// Only the main sections have a tab. A secondary one, opened from the menu,
/// appears at the end while it is the current one, so the row always says
/// where the viewer is.
class SectionTabs extends StatelessWidget {
  const SectionTabs({super.key});

  @override
  Widget build(BuildContext context) {
    // Built const by its parents.
    AppColors.dependOn(context);
    return ListenableBuilder(
      listenable: HubController.instance,
      builder: (context, _) {
        final activeId = HubController.instance.currentSectionId;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: context.rem(AppRem.sm)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final section in HubController.instance.currentSections)
                if (!section.isSecondary || section.id == activeId)
                  _Tab(
                    label: section.localizedLabel(context),
                    isSelected: section.id == activeId,
                    onTap: () =>
                        HubController.instance.setCurrentSection(section.id),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _Tab extends StatefulWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _Tab({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> with FocusCueState<_Tab> {
  bool _focused = false;

  // Handled here rather than left to a button's own shortcuts, which do not
  // cover a remote's select key.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        !kActivateKeysWithSpace.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    widget.onTap();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Semantics(
      button: true,
      selected: widget.isSelected,
      child: Focus(
        debugLabel: TvFocusBridge.chipLabel,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: _handleKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: context.rem(AppRem.sm),
              vertical: context.rem(AppRem.snug),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(context.rem(AppRem.radiusSm)),
              border: Border.all(
                color: isFocusCueShown(_focused)
                    ? AppColors.ink
                    : Colors.transparent,
                width: 2, // px: a focus ring keeps its weight at any text size
              ),
            ),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    // Clamped: the bar it sits in has a fixed height (#69).
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.3),
                    style: TextStyle(
                      color: widget.isSelected
                          ? AppColors.ink
                          : AppColors.inkSubtle,
                      fontSize: AppType.bodyMd,
                      fontWeight:
                          widget.isSelected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: context.rem(AppRem.xs)),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: context.rem(AppRem.xxs),
                    decoration: BoxDecoration(
                      color: widget.isSelected
                          ? AppColors.accent
                          : Colors.transparent,
                      borderRadius:
                          BorderRadius.circular(context.rem(AppRem.xxs)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
