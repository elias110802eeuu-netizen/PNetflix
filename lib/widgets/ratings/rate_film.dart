import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/theme/app_colors.dart';
import '../common/hover_button.dart';
import '../common/open_page.dart';

/// Opens [page] to rate a film: here, or on a television as a code for the
/// phone, where there is a keyboard and an account.
Future<void> openRating(BuildContext context, Uri page) => openPage(
      context,
      page,
      title: context.l10n.rateFilmOnLetterboxd,
      scan: context.l10n.rateFilmScan,
    );

/// Asks, once a film is over, whether to rate it.
Future<void> offerRating(BuildContext context, Uri page, String title) async {
  final rate = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.rateFilmQuestion),
      content: Text(title),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.l10n.rateFilmNotNow),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.l10n.rateFilmOnLetterboxd),
        ),
      ],
    ),
  );
  if (rate == true && context.mounted) await openRating(context, page);
}

/// The way to [page] from a film's own page.
class RateFilmButton extends StatelessWidget {
  final Uri page;

  const RateFilmButton({super.key, required this.page});

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final radius = context.rem(AppRem.radiusSm);
    return Semantics(
      button: true,
      child: HoverButton(
        focusFillRadius: radius,
        onTap: () => unawaited(openRating(context, page)),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: context.rem(AppRem.controlX),
            vertical: context.rem(0.625),
          ),
          decoration: BoxDecoration(
            color: AppColors.inkAlpha(0.08),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: AppColors.inkAlpha(0.14)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.star_rate_rounded,
                color: AppColors.ink,
                size: context.rem(AppRem.iconMd),
              ),
              SizedBox(width: context.rem(AppRem.snug)),
              Flexible(
                child: Text(
                  context.l10n.rateFilmOnLetterboxd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w600,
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
