import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/taste/famous_title.dart';
import '../../services/app_spacing.dart';
import '../../services/app_units.dart';
import '../../services/taste/famous_titles.dart';
import '../../services/taste/taste_service.dart';
import '../../services/theme/app_colors.dart';
import '../../services/theme/app_theme_service.dart';
import '../../widgets/common/clamped_text_scale.dart';
import '../../widgets/common/interactive_card_shell.dart';
import '../../widgets/common/poster_skeleton.dart';

/// Fewer picks than this say too little to order a whole home page by.
const int kMinTastePicks = 3;

/// A wall of famous posters to choose from: shown once before the app opens,
/// and again from Settings to change the answer.
class TastePickerPage extends StatefulWidget {
  /// Called once the answer is stored, or the screen is skipped.
  final VoidCallback onDone;

  /// Whether this is the first launch. Settings shows Cancel, not Skip.
  final bool isFirstRun;

  const TastePickerPage({
    super.key,
    required this.onDone,
    this.isFirstRun = true,
  });

  @override
  State<TastePickerPage> createState() => _TastePickerPageState();
}

class _TastePickerPageState extends State<TastePickerPage> {
  late final Set<String> _picked = {...TasteService.picks.value};

  bool get _canContinue => _picked.length >= kMinTastePicks;

  void _toggle(FamousTitle title) => setState(() {
        if (!_picked.remove(title.id)) _picked.add(title.id);
      });

  Future<void> _save() async {
    await TasteService.save(_picked);
    if (mounted) widget.onDone();
  }

  Future<void> _skip() async {
    if (widget.isFirstRun) await TasteService.skip();
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _buildIntro(context)),
            ..._buildGroup(context, context.l10n.navMovies, 'movie'),
            ..._buildGroup(context, context.l10n.navSeries, 'series'),
            SliverToBoxAdapter(
              child: SizedBox(height: context.rem(AppRem.lg)),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildActions(context),
    );
  }

  Widget _buildIntro(BuildContext context) => Padding(
        padding: EdgeInsets.all(AppSpacing.pageInset(context)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.tasteTitle,
              style: TextStyle(
                color: AppColors.ink,
                fontSize: AppType.displaySm,
                fontWeight: FontWeight.w900,
                height: 1.1, // ratio: a line height, not a size
              ),
            ),
            SizedBox(height: context.rem(AppRem.sm)),
            Text(
              context.l10n.tasteSubtitle(kMinTastePicks),
              style: TextStyle(
                color: AppColors.inkMuted,
                fontSize: AppType.bodyLg,
              ),
            ),
          ],
        ),
      );

  List<Widget> _buildGroup(BuildContext context, String heading, String type) {
    final titles = famousTitles.where((t) => t.type == type).toList();
    final inset = AppSpacing.pageInset(context);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            context.rem(AppRem.md),
            inset,
            context.rem(AppRem.ms),
          ),
          child: Text(
            heading,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: AppType.title,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: context.rem(AppRem.cardMax),
            mainAxisSpacing: context.rem(AppRem.ms),
            crossAxisSpacing: context.rem(AppRem.ms),
            childAspectRatio: 2 / 3, // ratio: a film poster
          ),
          itemCount: titles.length,
          itemBuilder: (context, i) => _TastePoster(
            title: titles[i],
            isPicked: _picked.contains(titles[i].id),
            onTap: () => _toggle(titles[i]),
          ),
        ),
      ),
    ];
  }

  Widget _buildActions(BuildContext context) {
    final color = AppThemeService.currentPalette.value.primaryColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.inkAlpha(0.08))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.pageInset(context),
            vertical: context.rem(AppRem.ms),
          ),
          child: Row(
            children: [
              TextButton(
                onPressed: _skip,
                child: Text(
                  widget.isFirstRun
                      ? context.l10n.tasteSkip
                      : context.l10n.addonsCancel,
                ),
              ),
              SizedBox(width: context.rem(AppRem.ms)),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: AppColors.onAccent,
                    minimumSize: Size.fromHeight(context.rem(AppRem.target)),
                  ),
                  onPressed: _canContinue ? _save : null,
                  child: Text(
                    _canContinue
                        ? context.l10n.tasteContinue(_picked.length)
                        : context.l10n.tasteMissing(
                            kMinTastePicks - _picked.length,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TastePoster extends StatelessWidget {
  final FamousTitle title;
  final bool isPicked;
  final VoidCallback onTap;

  const _TastePoster({
    required this.title,
    required this.isPicked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final color = AppThemeService.currentPalette.value.primaryColor;
    final radius = BorderRadius.circular(context.rem(AppRem.radiusMd));
    final name = title.nameIn(Localizations.localeOf(context).languageCode);
    return Semantics(
      label: '$name, ${title.year}',
      button: true,
      selected: isPicked,
      excludeSemantics: true,
      onTap: onTap,
      child: InteractiveCardShell(
        onTap: onTap,
        builder: (context, hovered, _) => ClampedTextScale(
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CachedNetworkImage(
                  imageUrl: title.posterUrl,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => const PosterSkeleton(),
                  errorWidget: (_, __, ___) => const MissingPoster(),
                ),
                // The name in the viewer's language: the poster art carries
                // the original one. Over a scrim, fixed dark in either theme.
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.fromLTRB(
                      context.rem(AppRem.sm),
                      context.rem(AppRem.lg),
                      context.rem(AppRem.sm),
                      context.rem(AppRem.sm),
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00080A0F), Color(0xE6080A0F)],
                      ),
                    ),
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.onAccent,
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (isPicked)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.35),
                      borderRadius: radius,
                      border: Border.all(
                        color: color,
                        width: context.rem(AppRem.xs),
                      ),
                    ),
                    child: Center(
                      child: CircleAvatar(
                        radius: context.rem(AppRem.icon),
                        backgroundColor: color,
                        child: Icon(
                          Icons.check_rounded,
                          color: AppColors.onAccent,
                          size: context.rem(AppRem.iconLg),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
