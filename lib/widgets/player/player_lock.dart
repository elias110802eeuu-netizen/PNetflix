import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_units.dart';

/// Covers the player so that no touch reaches it.
///
/// A touch only brings up the padlock, and the padlock has to be held: a tap
/// would undo the lock as easily as the accident it is there to prevent.
class PlayerLock extends StatefulWidget {
  final VoidCallback onUnlock;

  const PlayerLock({super.key, required this.onUnlock});

  @override
  State<PlayerLock> createState() => _PlayerLockState();
}

class _PlayerLockState extends State<PlayerLock> {
  bool _isShown = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _hideLater();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hideLater() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _isShown = false);
    });
  }

  void _show() {
    setState(() => _isShown = true);
    _hideLater();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _show,
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: IgnorePointer(
            ignoring: !_isShown,
            child: AnimatedOpacity(
              opacity: _isShown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: GestureDetector(
                onTap: _show,
                onLongPress: widget.onUnlock,
                child: Container(
                  margin: EdgeInsets.only(bottom: context.rem(AppRem.xl)),
                  padding: EdgeInsets.symmetric(
                    horizontal: context.rem(AppRem.lg),
                    vertical: context.rem(AppRem.ms),
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xD90F1117),
                    borderRadius:
                        BorderRadius.circular(context.rem(AppRem.radiusLg)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock_rounded,
                        color: Colors.white,
                        size: context.rem(AppRem.iconMd),
                      ),
                      SizedBox(width: context.rem(AppRem.sm)),
                      Flexible(
                        child: Text(
                          context.l10n.playerHoldToUnlock,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: AppType.bodyMd,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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
