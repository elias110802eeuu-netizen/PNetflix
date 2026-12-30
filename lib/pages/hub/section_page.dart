import 'package:flutter/material.dart';

import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/hub_controller.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/common/glass_back_button.dart';
import '../../widgets/common/top_bar.dart' show SearchIconButton;
import '../iptv/live_channels_page.dart';
import '../search/search_page.dart';
import 'media_hub.dart';

/// A secondary section on a page of its own, over the hub. The hub stays as it
/// was underneath, so going back returns to the same tab at the same place.
class SectionPage extends StatelessWidget {
  final HubSection section;

  const SectionPage({super.key, required this.section});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.pageInset(context),
                vertical: context.rem(AppRem.sm),
              ),
              child: Row(
                children: [
                  const GlassBackButton(),
                  SizedBox(width: context.rem(AppRem.ms)),
                  Expanded(
                    child: Text(
                      section.localizedLabel(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.ink,
                        fontSize: AppType.heading,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (section.id != 'collection')
                    SearchIconButton(
                      onTap: () => pushPage(
                        context,
                        // Live TV searches channels, not titles.
                        section.id == 'iptv'
                            ? const LiveChannelsPage(isSearch: true)
                            : const SearchPage(),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: MediaHub.buildSection(section.id)),
          ],
        ),
      ),
    );
  }
}
