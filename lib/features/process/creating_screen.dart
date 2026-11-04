import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/marks.dart';
import '../../app/theme.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';
import '../voice/voice_sheet.dart';
import 'effects_sheet.dart';

class CreatingScreen extends ConsumerWidget {
  const CreatingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final probe = flow.probe;
    final frames = probe?.resolvedFrameCount ?? 0;
    final res = probe?.height == null ? '' : ' · ${probe!.height}p';
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      floatingActionButton: const VoiceMicButton(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 393),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 96),
              children: [
                const Text(
                  'Creating versions',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: FrameFlowTheme.card,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: FrameFlowTheme.track,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Source · ${probe?.frameRate ?? '—'} fps · ${flow.selected?.sourceClock ?? '00:00'}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_comma(frames)} frames$res',
                              style: const TextStyle(color: FrameFlowTheme.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (flow.banner != null) ...[
                  const SizedBox(height: 10),
                  Text(flow.banner!, style: const TextStyle(color: FrameFlowTheme.muted)),
                ],
                if (flow.jobs.paused) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 56,
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('continue-jobs'),
                      style: FilledButton.styleFrom(
                        backgroundColor: FrameFlowTheme.accent,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () => ref.read(flowProvider).continueJobs(),
                      child: const Text(
                        'Paused — tap to continue',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
                if (flow.tier?.warning != null) ...[
                  const SizedBox(height: 10),
                  Text(flow.tier!.warning!, style: const TextStyle(color: FrameFlowTheme.muted)),
                ],
                const SizedBox(height: 12),
                for (final mode in allDeriveModes) ...[
                  _VersionTile(mode: mode),
                  const SizedBox(height: 12),
                ],
                TextButton(
                  onPressed: () => ref.read(flowProvider).pause(),
                  child: const Text('Cancel'),
                ),
                const Text(
                  'Extracting frames from your video…',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: FrameFlowTheme.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VersionTile extends ConsumerWidget {
  const _VersionTile({required this.mode});

  final DeriveMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final state = flow.tileState(mode);
    final plan = flow.probe == null
        ? null
        : flow.planner.planMode(mode, flow.probe!).plan;
    final detail = plan == null ? '' : _detail(plan);
    final running = state == VersionTileState.running;
    final queued = state == VersionTileState.queued || state == VersionTileState.paused;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
      decoration: BoxDecoration(
        color: FrameFlowTheme.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: running ? FrameFlowTheme.accent : FrameFlowTheme.line,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title(mode),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: queued ? Colors.white.withValues(alpha: 0.6) : Colors.white,
                  ),
                ),
              ),
              if (state == VersionTileState.done) const CheckBadge(),
              if (running)
                Text(
                  '${(flow.progressOf(mode) * 100).round()}%',
                  style: const TextStyle(
                    color: FrameFlowTheme.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              if (queued)
                Text(
                  state == VersionTileState.paused ? 'Paused' : 'Queued',
                  style: const TextStyle(color: FrameFlowTheme.dim, fontSize: 13),
                ),
              if (state == VersionTileState.failed)
                TextButton(
                  onPressed: () => ref.read(flowProvider).retry(mode),
                  child: const Text('Retry'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(detail, style: const TextStyle(color: FrameFlowTheme.muted, fontSize: 13)),
          if (running) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: flow.progressOf(mode),
                minHeight: 6,
                backgroundColor: FrameFlowTheme.line,
                color: FrameFlowTheme.accent,
              ),
            ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            width: double.infinity,
            child: OutlinedButton(
              key: Key('effects-${mode.wireName}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: FrameFlowTheme.line),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: const Color(0xFF18181B),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  builder: (context) => EffectsSheet(mode: mode),
                );
              },
              child: Text(
                flow.enabledEffectCount(mode) == 0
                    ? 'Effects'
                    : 'Effects · ${flow.enabledEffectCount(mode)} on',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _title(DeriveMode mode) => switch (mode) {
    DeriveMode.slowMotion => 'Slow Motion',
    DeriveMode.normal => 'Normal Speed',
    DeriveMode.timeLapse => 'Time-lapse',
    DeriveMode.cinematic => 'Cinematic',
  };

  String _detail(SamplingPlan plan) {
    switch (plan.mode) {
      case DeriveMode.slowMotion:
        final slower = plan.sourceFps / (plan.stride * plan.outputFps);
        return '${formatTimes(slower)}x · every frame';
      case DeriveMode.normal:
        if (plan.stride <= 1) return '${plan.outputFps} fps · every frame';
        return '${plan.outputFps} fps · every ${ordinal(plan.stride)} frame';
      case DeriveMode.timeLapse:
        if (plan.stride == plan.sourceFps) return '1 frame/sec';
        return '${formatTimes(plan.nominalSpeed)}× faster';
      case DeriveMode.cinematic:
        return '${plan.outputFps} fps · motion blur';
    }
  }
}

String _comma(int value) {
  final text = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buf.write(',');
    buf.write(text[i]);
  }
  return buf.toString();
}
