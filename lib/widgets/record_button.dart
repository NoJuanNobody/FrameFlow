import 'package:flutter/material.dart';

import '../state/frameflow_model.dart';
import '../theme.dart';

/// White ring, 88px, with a red circle or a red stop square inside.
///
/// Sizes follow the FigCraft frames: ring 88 with a 5px inside stroke,
/// record disc 70, stop square 40 with an 8px corner.
class RecordButton extends StatelessWidget {
  const RecordButton({super.key, required this.phase, required this.onPressed});

  final RecordPhase phase;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final recording = phase != RecordPhase.idle;
    final label = switch (phase) {
      RecordPhase.idle => 'Record',
      RecordPhase.recording => 'Stop recording',
      RecordPhase.saving => 'Saving',
    };

    return Semantics(
      button: true,
      enabled: phase != RecordPhase.saving,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: phase == RecordPhase.saving ? null : onPressed,
        child: SizedBox(
          key: const Key('record-button'),
          width: 88,
          height: 88,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: FrameFlowTheme.ink, width: 5),
            ),
            child: Center(
              child: recording
                  ? const DecoratedBox(
                      decoration: BoxDecoration(
                        color: FrameFlowTheme.record,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: SizedBox(width: 40, height: 40),
                    )
                  : const DecoratedBox(
                      decoration: BoxDecoration(
                        color: FrameFlowTheme.record,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(width: 70, height: 70),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
