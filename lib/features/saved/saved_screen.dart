import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/marks.dart';
import '../../app/theme.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';

class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final done = flow.jobs.jobs
        .where((job) => job.status.name == 'done')
        .length;
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 393),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              children: [
                const Center(child: CheckBadge(size: 64)),
                const SizedBox(height: 18),
                const Text(
                  'Saved to FrameFlow Album',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '$done versions generated from your recording',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: FrameFlowTheme.muted,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 22),
                for (final mode in allDeriveModes) ...[
                  _Row(mode: mode),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  height: 60,
                  child: FilledButton(
                    key: const Key('choose-another'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrameFlowTheme.accent,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => ref.read(flowProvider).chooseAnother(),
                    child: const Text(
                      'Record Another',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: OutlinedButton(
                    key: const Key('view-photos'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white, width: 1.5),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => ref.read(flowProvider).viewInPhotos(),
                    child: const Text(
                      'View in Photos',
                      style: TextStyle(fontSize: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    key: const Key('open-edit'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: FrameFlowTheme.line),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => ref.read(flowProvider).openEdit(),
                    child: const Text(
                      'Edit',
                      style: TextStyle(fontWeight: FontWeight.w700),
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

class _Row extends ConsumerWidget {
  const _Row({required this.mode});

  final DeriveMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final plan = flow.probe == null
        ? null
        : flow.planner.planMode(mode, flow.probe!).plan;
    final title = switch (mode) {
      DeriveMode.slowMotion => 'Slow Motion',
      DeriveMode.normal => 'Normal Speed',
      DeriveMode.timeLapse => 'Time-lapse',
      DeriveMode.cinematic => 'Cinematic',
    };
    final detail = plan == null
        ? ''
        : switch (mode) {
            DeriveMode.slowMotion => plan.interpolate
                ? '${formatTimes(plan.effectiveSourceFps / plan.outputFps)}x · smooth interpolated'
                : '${formatTimes(plan.sourceFps / (plan.stride * plan.outputFps))}x · every frame',
            DeriveMode.normal =>
              '${plan.outputFps} fps · every ${ordinal(plan.stride)} frame',
            DeriveMode.timeLapse => '${formatTimes(plan.nominalSpeed)}× faster',
            DeriveMode.cinematic => '${plan.outputFps} fps · motion blur',
          };
    final job = flow.jobs.jobs.firstWhere((item) => item.mode == mode);
    final failed = flow.tileState(mode) == VersionTileState.failed;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: FrameFlowTheme.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  failed ? (job.message ?? 'Could not save this version') : detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FrameFlowTheme.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (!failed) const CheckBadge(),
        ],
      ),
    );
  }
}
