import 'package:flutter/material.dart';

import '../../services/taste/taste_service.dart';
import 'taste_picker_page.dart';

/// Shows the taste picker on the first launch, then the app.
class TasteGate extends StatefulWidget {
  final Widget child;

  const TasteGate({super.key, required this.child});

  @override
  State<TasteGate> createState() => _TasteGateState();
}

class _TasteGateState extends State<TasteGate> {
  late bool _isAsking = !TasteService.asked;

  @override
  Widget build(BuildContext context) => _isAsking
      ? TastePickerPage(onDone: () => setState(() => _isAsking = false))
      : widget.child;
}
