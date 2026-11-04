import 'package:flutter/material.dart';

import 'theme.dart';

class CheckBadge extends StatelessWidget {
  const CheckBadge({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: FrameFlowTheme.accent, shape: BoxShape.circle),
      child: Icon(Icons.check, color: Colors.white, size: size * 0.62),
    );
  }
}
