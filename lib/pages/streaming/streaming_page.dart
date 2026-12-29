import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/streaming/streaming_catalogs.dart';
import '../../services/theme/app_colors.dart';
import '../../utils/navigation/route_transitions.dart';
import '../../widgets/common/interactive_card_shell.dart';
import '../../widgets/common/section_header.dart';
import '../../widgets/streaming/service_wordmark.dart';
import 'streaming_service_page.dart';

/// The Streaming section: one tile per service, each opening its catalog.
class StreamingPage extends StatelessWidget {
  const StreamingPage({super.key});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final inset = AppSpacing.pageInset(context);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: context.rem(AppRem.md)),
            child: SectionHeader(
              title: context.l10n.navStreaming,
              subtitle: context.l10n.streamingSubtitle,
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            context.rem(AppRem.pageTail),
          ),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: MediaQuery.sizeOf(context).width < 600 ? 2 : 3,
              mainAxisSpacing: context.rem(AppRem.md),
              crossAxisSpacing: context.rem(AppRem.md),
              childAspectRatio: 1.1, // ratio: a tile a little wider than tall
            ),
            delegate: SliverChildListDelegate([
              for (final service in StreamingService.values)
                _ServiceTile(service: service),
            ]),
          ),
        ),
      ],
    );
  }
}

class _ServiceTile extends StatelessWidget {
  final StreamingService service;

  const _ServiceTile({required this.service});

  @override
  Widget build(BuildContext context) {
    void open() => pushPage(context, StreamingServicePage(service: service));
    return Semantics(
      label: service.label,
      button: true,
      excludeSemantics: true,
      onTap: open,
      child: InteractiveCardShell(
        onTap: open,
        builder: (context, hovered, _) => ServiceWordmark(service: service),
      ),
    );
  }
}
