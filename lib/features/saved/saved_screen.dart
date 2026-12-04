import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/marks.dart';
import '../../app/theme.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';
import '../edit/proxy_preview.dart';

class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key});

  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  /// `null` means viewing the original recorded master; non-null selects a derived mode.
  DeriveMode? _viewingMode = DeriveMode.slowMotion;

  String? _resolvedPath(FlowModel flow, DeriveMode? mode) {
    if (mode != null) {
      final path = flow.derivedPaths[mode];
      if (path != null && path.isNotEmpty) return path;
    }
    if (flow.selected?.sample == false && flow.selected?.path != null) {
      return flow.selected!.path;
    }
    return null;
  }

  DeriveMode? _effectiveMode(FlowModel flow) {
    final current = _viewingMode;
    if (current == null) return null;
    if (flow.derivedPaths.containsKey(current)) return current;
    for (final mode in allDeriveModes) {
      if (flow.derivedPaths.containsKey(mode)) return mode;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(flowProvider);
    final done = flow.jobs.jobs
        .where((job) => job.status.name == 'done')
        .length;
    final activeMode = _effectiveMode(flow);
    final activePath = _resolvedPath(flow, activeMode);

    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 393),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CheckBadge(size: 26),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Saved to FrameFlow Album',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$done versions generated from your recording · tap any mode below to watch it',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: FrameFlowTheme.muted,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                // In-app artifact player with mode label & explanation
                Container(
                  key: const Key('artifact-viewer'),
                  decoration: BoxDecoration(
                    color: FrameFlowTheme.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: FrameFlowTheme.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 210,
                        color: FrameFlowTheme.track,
                        alignment: Alignment.center,
                        child: activePath != null
                            ? ProxyPreview(
                                key: ValueKey(activePath),
                                path: activePath,
                              )
                            : const Text(
                                'No playable file for this artifact',
                                style: TextStyle(color: FrameFlowTheme.muted),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: FrameFlowTheme.accent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _modeTitle(activeMode),
                                    key: const Key('viewer-mode-badge'),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _modeSpecSummary(flow, activeMode),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _modeExplanation(activeMode),
                              style: const TextStyle(
                                color: FrameFlowTheme.muted,
                                fontSize: 12,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Quick mode switcher pills (Master + 4 derived modes)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (flow.selected?.sample == false &&
                        flow.selected?.path != null)
                      ChoiceChip(
                        key: const Key('view-mode-master'),
                        label: const Text('Master'),
                        selected: activeMode == null,
                        selectedColor: FrameFlowTheme.accent,
                        onSelected: (_) =>
                            setState(() => _viewingMode = null),
                      ),
                    for (final mode in allDeriveModes)
                      if (flow.derivedPaths.containsKey(mode))
                        ChoiceChip(
                          key: Key('view-mode-${mode.wireName}'),
                          label: Text(_shortLabel(mode)),
                          selected: activeMode == mode,
                          selectedColor: FrameFlowTheme.accent,
                          onSelected: (_) =>
                              setState(() => _viewingMode = mode),
                        ),
                  ],
                ),
                const SizedBox(height: 14),
                for (final mode in allDeriveModes) ...[
                  _Row(
                    mode: mode,
                    selected: activeMode == mode,
                    playable: flow.derivedPaths.containsKey(mode),
                    onTap: flow.derivedPaths.containsKey(mode)
                        ? () => setState(() => _viewingMode = mode)
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 10),
                SizedBox(
                  height: 56,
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
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          key: const Key('view-photos'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(
                              color: Colors.white,
                              width: 1.5,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () =>
                              ref.read(flowProvider).viewInPhotos(),
                          child: const Text(
                            'View in Photos',
                            style: TextStyle(fontSize: 14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          key: const Key('open-edit'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: FrameFlowTheme.line),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            final model = ref.read(flowProvider);
                            model.openEdit();
                            model.selectPreviewMode(activeMode);
                          },
                          child: const Text(
                            'Edit',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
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
  const _Row({
    required this.mode,
    required this.selected,
    required this.playable,
    this.onTap,
  });

  final DeriveMode mode;
  final bool selected;
  final bool playable;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final detail = _modeSpecSummary(flow, mode);
    final job = flow.jobs.jobs.firstWhere((item) => item.mode == mode);
    final failed = flow.tileState(mode) == VersionTileState.failed;
    return Material(
      color: FrameFlowTheme.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: Key('saved-row-${mode.wireName}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? FrameFlowTheme.accent : FrameFlowTheme.line,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.play_circle_filled
                    : (playable
                          ? Icons.play_circle_outline
                          : Icons.error_outline),
                color: selected
                    ? FrameFlowTheme.accent
                    : (failed ? FrameFlowTheme.muted : Colors.white70),
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _modeTitle(mode),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      failed
                          ? (job.message ?? 'Could not save this version')
                          : detail,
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
              if (selected)
                const Text(
                  'Playing',
                  style: TextStyle(
                    color: FrameFlowTheme.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (!failed)
                const CheckBadge(),
            ],
          ),
        ),
      ),
    );
  }
}

String _modeTitle(DeriveMode? mode) => switch (mode) {
  null => 'Original Master',
  DeriveMode.slowMotion => 'Slow Motion',
  DeriveMode.normal => 'Normal Speed',
  DeriveMode.timeLapse => 'Time-lapse',
  DeriveMode.cinematic => 'Cinematic',
};

String _shortLabel(DeriveMode mode) => switch (mode) {
  DeriveMode.slowMotion => 'Slow-Mo',
  DeriveMode.normal => 'Normal',
  DeriveMode.timeLapse => 'Time-lapse',
  DeriveMode.cinematic => 'Cinematic',
};

String _modeSpecSummary(FlowModel flow, DeriveMode? mode) {
  final probe = flow.probe;
  if (mode == null) {
    if (probe == null) return 'Original camera capture';
    final res = probe.height == null ? '' : ' · ${probe.height}p';
    return '${probe.frameRate} fps$res · original recording';
  }
  final plan = probe == null ? null : flow.planner.planMode(mode, probe).plan;
  if (plan == null) return '';
  return switch (mode) {
    DeriveMode.slowMotion => plan.interpolate
        ? '${formatTimes(plan.effectiveSourceFps / plan.outputFps)}× slower · smooth interpolated'
        : '${formatTimes(plan.sourceFps / (plan.stride * plan.outputFps))}× slower · every frame',
    DeriveMode.normal =>
      '${plan.outputFps} fps · every ${ordinal(plan.stride)} frame',
    DeriveMode.timeLapse => '${formatTimes(plan.nominalSpeed)}× faster',
    DeriveMode.cinematic => '${plan.outputFps} fps · 180° motion blur',
  };
}

String _modeExplanation(DeriveMode? mode) => switch (mode) {
  null =>
    'Your raw high-frame-rate capture straight from the camera before any speed or shutter changes.',
  DeriveMode.slowMotion =>
    'Stretches every captured frame into smooth slow motion so fast movement is easy to see.',
  DeriveMode.normal =>
    'Real-time 30 fps playback with audio kept, sampled cleanly from your high-fps master.',
  DeriveMode.timeLapse =>
    'Speeds up the take by keeping evenly spaced frames to condense longer motion.',
  DeriveMode.cinematic =>
    '24 fps film cadence with blended frames for natural 180° shutter motion blur.',
};
