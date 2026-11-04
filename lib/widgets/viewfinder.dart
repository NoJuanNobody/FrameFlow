import 'package:flutter/material.dart';

import '../theme.dart';

/// Placeholder for the camera preview. Matches the FigCraft frame: a flat
/// field with a quiet centered label, no viewfinder chrome.
class Viewfinder extends StatelessWidget {
  const Viewfinder({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: FrameFlowTheme.preview,
      child: Center(
        child: Text(
          'camera preview',
          style: TextStyle(color: FrameFlowTheme.previewLabel, fontSize: 13),
        ),
      ),
    );
  }
}
