import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';
import '../../services/ratings/phone_handoff.dart';
import '../../services/theme/app_colors.dart';
import '../../services/tv_mode_service.dart';

/// Opens the web [page]: here, or on a television as a code for the phone,
/// under [title] and with what to [scan] it for.
Future<void> openPage(
  BuildContext context,
  Uri page, {
  required String title,
  required String scan,
}) async {
  if (TvModeService.isTv.value) {
    return showDialog<void>(
      context: context,
      builder: (_) => PhoneCodeDialog(page: page, title: title, scan: scan),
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

/// The code a phone scans to open [page]. It goes away by itself once one did.
class PhoneCodeDialog extends StatefulWidget {
  final Uri page;

  final String title;

  /// What scanning it is for.
  final String scan;

  /// Replaced in tests, which have no home network.
  final Future<PhoneHandoff> Function(Uri page) start;

  const PhoneCodeDialog({
    super.key,
    required this.page,
    required this.title,
    required this.scan,
    this.start = PhoneHandoff.start,
  });

  @override
  State<PhoneCodeDialog> createState() => _PhoneCodeDialogState();
}

class _PhoneCodeDialogState extends State<PhoneCodeDialog> {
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
    // a pop would take the page under it.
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
        widget.title,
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
                    semanticsLabel: widget.scan,
                  ),
          ),
          SizedBox(height: context.rem(AppRem.md)),
          Text(widget.scan, textAlign: TextAlign.center),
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
