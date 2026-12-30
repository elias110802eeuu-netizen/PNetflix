import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, MethodChannel;
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../l10n/l10n.dart';
import '../../services/updater/app_updater_service.dart';
import '../../app_info.dart';
import '../../services/theme/app_colors.dart';
import '../../services/app_units.dart';

class UpdateDialog extends StatefulWidget {
  final UpdateInfo updateInfo;

  const UpdateDialog({super.key, required this.updateInfo});

  @visibleForTesting
  static bool? isAndroidForTest;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  static const _channel = MethodChannel('com.pnetflix.app/update');

  /// The version whose file is downloaded and whole, for as long as the app is
  /// open: the installer can be opened again without fetching it twice.
  static String? _downloaded;

  bool get _isReady =>
      _isAndroid && _downloaded == widget.updateInfo.latestVersion;

  bool get _isAndroid =>
      UpdateDialog.isAndroidForTest ?? (!kIsWeb && Platform.isAndroid);

  String get _fileName =>
      '${AppInfo.name}_${widget.updateInfo.latestVersion}.apk';

  bool _isDownloading = false;
  double _downloadProgress = 0.0;

  // Getters, not variables: a top-level or static variable is initialized
  // lazily, once, on its first read -- which would freeze whichever theme
  // happened to be active when this screen was first opened, and leave it
  // there through every later theme change.
  static Color get _surfaceColor => AppColors.surface;
  static Color get _backgroundColor => AppColors.canvas;
  static Color get _accentColor => AppColors.accent;

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  /// The two versions and what to do about it, nothing else: what changed is
  /// on the release page for whoever wants it.
  @override
  Widget build(BuildContext context) {
    AppColors.dependOn(context);
    final l10n = context.l10n;
    final info = widget.updateInfo;
    final gap = SizedBox(height: context.rem(AppRem.lg));
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(context.rem(AppRem.radiusMd)),
    );
    final padding = EdgeInsets.symmetric(vertical: context.rem(AppRem.ms));
    return PopScope(
      // Going back stops the download; it never holds anyone here.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _isDownloading) _cancelDownload();
      },
      child: Dialog(
        backgroundColor: _surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.rem(1.25)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: context.rem(22)),
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.rem(AppRem.lg)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.updateAvailable,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: context.rem(AppRem.sm)),
                Text(
                  '${info.currentVersion}  →  ${info.latestVersion}',
                  // A version reads the same way in every language.
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.body,
                    color: AppColors.inkMuted,
                  ),
                ),
                gap,
                if (_isDownloading) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      context.rem(AppRem.radiusSm),
                    ),
                    child: LinearProgressIndicator(
                      // Moving on its own until the first figure arrives.
                      value: _downloadProgress > 0 ? _downloadProgress : null,
                      minHeight: context.rem(AppRem.sm),
                      backgroundColor: AppColors.inkAlpha(0.1),
                      color: _accentColor,
                    ),
                  ),
                  SizedBox(height: context.rem(AppRem.sm)),
                  Text(
                    '${l10n.updateDownloading} ${(_downloadProgress * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.inkMuted,
                    ),
                  ),
                  SizedBox(height: context.rem(AppRem.sm)),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.inkMuted,
                      padding: padding,
                      shape: shape,
                    ),
                    child: Text(l10n.downloadCancel),
                  ),
                ] else ...[
                  FilledButton(
                    autofocus: true,
                    onPressed: _handleUpdate,
                    style: FilledButton.styleFrom(
                      backgroundColor: _accentColor,
                      foregroundColor: AppColors.onAccent,
                      padding: padding,
                      shape: shape,
                    ),
                    child: Text(_isReady ? l10n.updateInstall : l10n.updateNow),
                  ),
                  SizedBox(height: context.rem(AppRem.sm)),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.inkMuted,
                      padding: padding,
                      shape: shape,
                    ),
                    child: Text(l10n.updateLater),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleUpdate() async {
    if (kIsWeb) {
      await AppUpdaterService().openDownloadPage(widget.updateInfo.downloadUrl);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    if (_isAndroid) {
      // Already here, and only the installing was put off.
      if (_isReady) {
        final opened = await _channel.invokeMethod<bool>('install', _fileName);
        if (opened ?? false) return;
        _downloaded = null;
      }
      await _downloadAndInstallAndroid();
    } else if (Platform.isWindows || Platform.isLinux) {
      await _downloadAndInstallDesktop();
    } else {
      // macOS / iOS - open browser
      await AppUpdaterService().openDownloadPage(widget.updateInfo.downloadUrl);
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _cancelDownload() async {
    WakelockPlus.disable();
    if (_isAndroid) await OtaUpdate().cancel();
  }

  Future<void> _downloadAndInstallAndroid() async {
    WakelockPlus.enable();
    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });

    try {
      OtaUpdate()
          .execute(
            widget.updateInfo.downloadUrl,
            headers: widget.updateInfo.downloadHeaders,
            destinationFilename: _fileName,
          )
          .listen(
            (OtaEvent event) {
              if (mounted) {
                setState(() {
                  switch (event.status) {
                    case OtaStatus.DOWNLOADING:
                      final value = event.value;
                      if (value != null) {
                        final numVal = num.tryParse(value.toString()) ?? 0;
                        _downloadProgress = (numVal / 100.0).clamp(0.0, 1.0);
                      }
                      break;
                    case OtaStatus.INSTALLING:
                      // The installer is over the app now. Whoever turns it
                      // down comes back to a window that still works.
                      _downloaded = widget.updateInfo.latestVersion;
                      _isDownloading = false;
                      WakelockPlus.disable();
                      break;
                    case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                      _isDownloading = false;
                      WakelockPlus.disable();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            context.l10n.updatePermission(AppInfo.name),
                          ),
                          duration: const Duration(seconds: 5),
                          backgroundColor: Colors.orange,
                        ),
                      );
                      Navigator.of(context).pop();
                      break;
                    case OtaStatus.ALREADY_RUNNING_ERROR:
                    case OtaStatus.INTERNAL_ERROR:
                    case OtaStatus.DOWNLOAD_ERROR:
                    case OtaStatus.CHECKSUM_ERROR:
                      _isDownloading = false;
                      WakelockPlus.disable();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.l10n.updateFailed('${event.status}')),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                      Navigator.of(context).pop();
                      break;
                    default:
                      break;
                  }
                });
              }
            },
            onError: (error) {
              WakelockPlus.disable();
              if (mounted) {
                setState(() => _isDownloading = false);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.l10n.updateDownloadFailed('$error')),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
          );
    } catch (e) {
      WakelockPlus.disable();
      if (mounted) {
        setState(() => _isDownloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.updateFailed('$e')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _downloadAndInstallDesktop() async {
    WakelockPlus.enable();
    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });

    try {
      Directory? downloadsDir;
      try {
        downloadsDir = await getDownloadsDirectory();
      } catch (_) {
        downloadsDir = null;
      }
      final dir = downloadsDir ?? await getTemporaryDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final extension = Platform.isWindows
          ? '.exe'
          : (widget.updateInfo.isFlatpak ? '.flatpak' : '.AppImage');
      final fileName =
          '${AppInfo.name}-${widget.updateInfo.latestVersion}$extension';
      final filePath = path.join(dir.path, fileName);
      final file = File(filePath);

      final request = http.Request(
        'GET',
        Uri.parse(widget.updateInfo.downloadUrl),
      );
      request.headers.addAll(widget.updateInfo.downloadHeaders);
      final response = await request.send();

      final contentLength = response.contentLength ?? 0;
      int downloadedBytes = 0;
      int lastUpdateTime = DateTime.now().millisecondsSinceEpoch;

      final sink = file.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        downloadedBytes += chunk.length;

        final now = DateTime.now().millisecondsSinceEpoch;
        if (contentLength > 0 &&
            mounted &&
            (now - lastUpdateTime > 100 || downloadedBytes == contentLength)) {
          lastUpdateTime = now;
          final progress = downloadedBytes / contentLength;
          setState(() {
            _downloadProgress = progress;
          });
        }
      }

      await sink.close();

      if (mounted) {
        WakelockPlus.disable();
        setState(() => _isDownloading = false);

        await showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: _surfaceColor,
            title: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green, size: context.rem(2)),
                SizedBox(width: context.rem(AppRem.ms)),
                Text(
                  context.l10n.updateDownloadComplete,
                  style: TextStyle(color: AppColors.ink),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.updateDownloadedTo,
                  style: TextStyle(color: AppColors.inkMuted),
                ),
                SizedBox(height: context.rem(AppRem.sm)),
                Container(
                  padding: EdgeInsets.all(context.rem(AppRem.ms)),
                  decoration: BoxDecoration(
                    color: _backgroundColor.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(context.rem(AppRem.radiusSm)),
                  ),
                  child: SelectableText(
                    filePath,
                    style: TextStyle(
                      color: _accentColor,
                      fontSize: AppType.caption,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                SizedBox(height: context.rem(AppRem.md)),
                if (widget.updateInfo.isFlatpak) ...[
                  Text(
                    context.l10n.updateReinstallBundle,
                    style: TextStyle(color: AppColors.inkMuted),
                  ),
                  SizedBox(height: context.rem(AppRem.sm)),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(context.rem(AppRem.ms)),
                    decoration: BoxDecoration(
                      color: _backgroundColor.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(context.rem(AppRem.radiusSm)),
                    ),
                    child: SelectableText(
                      'flatpak install --user --reinstall "$filePath"',
                      style: TextStyle(
                        color: _accentColor,
                        fontSize: AppType.caption,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ] else
                  Text(
                    Platform.isWindows
                        ? context.l10n.updateCloseAndRun(AppInfo.name)
                        : context.l10n.updateMakeExecutable(fileName),
                    style: TextStyle(color: AppColors.inkMuted),
                  ),
              ],
            ),
            actions: [
              if (widget.updateInfo.isFlatpak)
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: 'flatpak install --user --reinstall "$filePath"',
                      ),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.l10n.updateCommandCopied),
                        ),
                      );
                    }
                  },
                  child: Text(
                    context.l10n.updateCopyCommand,
                    style: TextStyle(color: AppColors.inkMuted),
                  ),
                ),
              TextButton(
                onPressed: () async {
                  if (Platform.isWindows) {
                    await Process.run('explorer', ['/select,', filePath]);
                  } else if (Platform.isLinux) {
                    await Process.run('xdg-open', [dir.path]);
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: Text(
                  context.l10n.updateOpenFolder,
                  style: TextStyle(color: AppColors.inkMuted),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accentColor,
                  foregroundColor: AppColors.onAccent,
                ),
                child: Text(context.l10n.commonOk),
              ),
            ],
          ),
        );

        if (mounted) {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      WakelockPlus.disable();
      if (mounted) {
        setState(() => _isDownloading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.updateDownloadFailed('$e'))));
      }
    }
  }
}
