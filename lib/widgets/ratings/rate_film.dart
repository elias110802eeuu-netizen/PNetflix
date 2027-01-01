import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/ratings/phone_handoff.dart';
import '../../services/theme/app_colors.dart';
import '../../services/tv_mode_service.dart';
import '../common/hover_button.dart';

/// Opens [page] to rate a film: here, or on a television as a code for the
/// phone, where there is a keyboard and an account.
Future<void> openRating(BuildContext context, Uri page) async {
  if (TvModeService.isTv.value) {
    return showDialog<void>(
      context: context,
      builder: (_) => RatingCodeDialog(page: page),
    );
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  final ok = await launchUrl(page, mode: LaunchMode.externalApplication)
      .catchError((_) => false);
  if (!ok) {
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.aboutCouldNotOpen('$page'))),
    );
  }
}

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

/// The code a phone scans to open [page]. It goes away by itself once one did.
class RatingCodeDialog extends StatefulWidget {
  final Uri page;

  /// Replaced in tests, which have no home network.
  final Future<PhoneHandoff> Function(Uri page) start;

  const RatingCodeDialog({
    super.key,
    required this.page,
    this.start = PhoneHandoff.start,
  });

  @override
  State<RatingCodeDialog> createState() => _RatingCodeDialogState();
}

class _RatingCodeDialogState extends State<RatingCodeDialog> {
  PhoneHandoff? _handoff;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final handoff = await widget.start(widget.page);
    if (!mounted) {
      await handoff.close();
      return;
    }
    setState(() => _handoff = handoff);
    await handoff.opened;
    // Closed by hand in the same moment, there is nothing left to close, and
    // a pop would take the film's page with it.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    unawaited(_handoff?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final handoff = _handoff;
    final side = context.rem(13);
    return AlertDialog(
      scrollable: true,
      title: Text(
        context.l10n.rateFilmOnLetterboxd,
        textAlign: TextAlign.center,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Black on white whatever the theme: many phones do not read a code
          // the other way around.
          Container(
            width: side,
            height: side,
            color: Colors.white,
            alignment: Alignment.center,
            child: handoff == null
                ? const CircularProgressIndicator()
                : QrImageView(
                    data: '${handoff.address}',
                    size: side,
                    padding: EdgeInsets.all(context.rem(AppRem.md)),
                    backgroundColor: Colors.white,
                    semanticsLabel: context.l10n.rateFilmScan,
                  ),
          ),
          SizedBox(height: context.rem(AppRem.md)),
          Text(context.l10n.rateFilmScan, textAlign: TextAlign.center),
          if (handoff?.noticesScan ?? false) ...[
            SizedBox(height: context.rem(AppRem.xs)),
            Text(
              context.l10n.rateFilmSameWifi,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.inkAlpha(0.6)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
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
