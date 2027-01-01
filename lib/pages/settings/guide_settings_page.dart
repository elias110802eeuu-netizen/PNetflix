import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/common/open_page.dart';
import '../../widgets/settings/settings_list.dart';
import 'addons_settings_page.dart';
import 'debrid_settings_page.dart';

/// How to get going, for whoever does not know what an addon is. One topic at
/// a time: each opens on its own, and ends in the button that does it.
class GuideSettingsPage extends StatelessWidget {
  const GuideSettingsPage({super.key});

  static final allDebrid = Uri.parse('https://alldebrid.com/');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsListPage(
      title: l10n.guideTitle,
      note: l10n.guideNote,
      children: [
        _Topic(
          icon: Icons.extension_rounded,
          title: l10n.guideAddonsTitle,
          intro: l10n.guideAddons1,
          steps: [
            l10n.guideAddons2,
            l10n.guideAddons3(
              l10n.settingsTitle,
              l10n.settingsCategoryAddons,
              l10n.addonsAdd,
            ),
          ],
          note: l10n.guideAddons4,
          actions: [
            (
              label: l10n.guideAddonsOpen,
              onTap: () => pushPage(context, const AddonsSettingsPage()),
            ),
          ],
        ),
        _Topic(
          icon: Icons.cloud_download_rounded,
          title: l10n.guideDebridTitle,
          intro: l10n.guideDebridBody,
          steps: [
            l10n.guideDebrid1,
            l10n.guideDebrid2,
            l10n.guideDebrid3,
            l10n.guideDebrid4(l10n.debridHintSetUp),
          ],
          note: l10n.guideDebridAddonKey,
          actions: [
            (
              label: l10n.guideDebridVisit,
              onTap: () => openPage(
                    context,
                    allDebrid,
                    title: 'AllDebrid',
                    scan: l10n.guideScan,
                  ),
            ),
            (
              label: l10n.debridHintSetUp,
              onTap: () => pushPage(context, const DebridSettingsPage()),
            ),
          ],
        ),
        _Topic(
          icon: Icons.devices_rounded,
          title: l10n.guideUsesTitle,
          intro: l10n.guideUsesBody,
          numbered: false,
          steps: [
            l10n.guideUsesDownloads,
            l10n.guideUsesBrowser,
            l10n.guideUsesPhone,
            l10n.guideUsesDrive,
          ],
        ),
        _Topic(
          icon: Icons.key_rounded,
          title: l10n.guideKeyTitle,
          numbered: false,
          steps: [l10n.guideKey1, l10n.guideKey2, l10n.guideKey3],
        ),
      ],
    );
  }
}

class _Topic extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? intro;
  final List<String> steps;

  /// Whether the steps go in order, or are just a list.
  final bool numbered;
  final String? note;
  final List<({String label, FutureOr<void> Function() onTap})> actions;

  const _Topic({
    required this.icon,
    required this.title,
    this.intro,
    required this.steps,
    this.numbered = true,
    this.note,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final text = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppType.body,
      height: 1.45, // ratio: a line height, not a size
    );
    final gap = SizedBox(height: context.rem(AppRem.sm));
    return Material(
      color: Colors.transparent,
      child: ExpansionTile(
        shape: const Border(),
        tilePadding: EdgeInsets.symmetric(
          horizontal: context.rem(AppRem.sm),
          vertical: context.rem(AppRem.snug),
        ),
        childrenPadding: EdgeInsets.only(
          left: context.rem(AppRem.sm),
          right: context.rem(AppRem.sm),
          bottom: context.rem(AppRem.md),
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: AppColors.ink,
        collapsedIconColor: AppColors.inkDisabled,
        leading: Icon(
          icon,
          color: AppColors.ink,
          size: context.rem(AppRem.iconLg),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: AppColors.ink,
            fontSize: AppType.bodyLg,
            fontWeight: FontWeight.w600,
          ),
        ),
        children: [
          if (intro != null) ...[Text(intro!, style: text), gap],
          for (final (i, step) in steps.indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: context.rem(AppRem.lg),
                  child: Text(
                    numbered ? '${i + 1}.' : '•',
                    style: text.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(child: Text(step, style: text)),
              ],
            ),
            gap,
          ],
          if (note != null) ...[
            Text(note!, style: text.copyWith(color: AppColors.inkSubtle)),
            gap,
          ],
          if (actions.isNotEmpty)
            Wrap(
              spacing: context.rem(AppRem.sm),
              runSpacing: context.rem(AppRem.sm),
              children: [
                for (final action in actions)
                  FilledButton.tonal(
                    onPressed: () => unawaited(Future.sync(action.onTap)),
                    child: Text(action.label),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
