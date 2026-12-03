import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../derive/edit_graph.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';
import '../voice/voice_sheet.dart';
import 'proxy_preview.dart';

class EditScreen extends ConsumerWidget {
  const EditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    final project = flow.editor.project;
    final playhead = project.duration <= 0
        ? 0.0
        : (project.duration * 0.2).clamp(0, project.duration);
    final previewFile = flow.activePreviewPath;
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      floatingActionButton: const VoiceMicButton(),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  _CircleButton(
                    tooltip: 'Back',
                    icon: Icons.arrow_back,
                    onTap: () => flow.open(AppPage.saved),
                  ),
                  _CircleButton(
                    tooltip: 'Undo',
                    icon: Icons.undo,
                    onTap: flow.editor.canUndo
                        ? () {
                            flow.editor.undo();
                            flow.refresh();
                          }
                        : null,
                  ),
                  _CircleButton(
                    tooltip: 'Redo',
                    icon: Icons.redo,
                    onTap: flow.editor.canRedo
                        ? () {
                            flow.editor.redo();
                            flow.refresh();
                          }
                        : null,
                  ),
                  const Expanded(
                    child: Text(
                      'Edit',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton(
                    key: const Key('export-edit'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrameFlowTheme.accent,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () async {
                      final ok = await flow.exportEdit();
                      if (ok) flow.open(AppPage.saved);
                    },
                    child: const Text('Export'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              height: 180,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: FrameFlowTheme.track,
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: previewFile != null
                  ? ProxyPreview(
                      key: ValueKey(previewFile),
                      path: previewFile,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Record a take to preview it here.',
                          style: TextStyle(color: FrameFlowTheme.muted),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('go-record'),
                          onPressed: () => flow.open(AppPage.record),
                          child: const Text('Go to camera'),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: const Key('preview-source-master'),
                      label: const Text('Master'),
                      selected: flow.activePreviewMode == null,
                      selectedColor: FrameFlowTheme.accent,
                      onSelected: (_) => flow.selectPreviewMode(null),
                    ),
                  ),
                  for (final mode in allDeriveModes)
                    if (flow.derivedPaths.containsKey(mode))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('preview-source-${mode.wireName}'),
                          label: Text(mode.title),
                          selected: flow.activePreviewMode == mode,
                          selectedColor: FrameFlowTheme.accent,
                          onSelected: (_) => flow.selectPreviewMode(mode),
                        ),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Row(
                children: [
                  Text(
                    _clock(playhead.toDouble()),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    ' / ${_clock(project.duration)}',
                    style: const TextStyle(color: FrameFlowTheme.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                color: const Color(0xFF18181B),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    SizedBox(
                      height: 64,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final clip in project.clips)
                            GestureDetector(
                              onTap: () {
                                try {
                                  final mode = deriveModeFromName(clip.id);
                                  if (flow.derivedPaths.containsKey(mode)) {
                                    flow.selectPreviewMode(mode);
                                  }
                                } catch (_) {}
                              },
                              child: Container(
                                key: Key('clip-${clip.id}'),
                                width: 110,
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF36507A),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  clip.id,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final layer in project.layers)
                      Container(
                        height: 32,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6B4FA0),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.centerLeft,
                        child: Text(layer.effect ?? layer.type),
                      ),
                    if (project.clips.isNotEmpty)
                      Row(
                        children: [
                          TextButton(
                            onPressed: () {
                              flow.editor.nudgeTrim(
                                project.clips.first.id,
                                inDelta: 0.1,
                              );
                              flow.refresh();
                            },
                            child: const Text('In +0.1'),
                          ),
                          TextButton(
                            onPressed: () {
                              flow.editor.nudgeTrim(
                                project.clips.first.id,
                                outDelta: -0.1,
                              );
                              flow.refresh();
                            },
                            child: const Text('Out −0.1'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            Container(
              color: const Color(0xFF18181B),
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Row(
                children: [
                  for (final tool in _tools(flow, playhead.toDouble()))
                    Expanded(child: tool),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<Widget> _tools(FlowModel flow, double playhead) {
  final clipId = flow.editor.project.clips.isEmpty
      ? null
      : flow.editor.project.clips.first.id;
  void refresh(void Function() action) {
    action();
    flow.refresh();
  }

  Widget tool(String label, IconData icon, VoidCallback? onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        key: Key('tool-$label'),
        onTap: onTap,
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: FrameFlowTheme.raised,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  return [
    tool(
      'Speed',
      Icons.speed,
      clipId == null
          ? null
          : () => refresh(() => flow.editor.setSpeed(clipId, 0.5)),
    ),
    tool(
      'Reverse',
      Icons.swap_horiz,
      clipId == null
          ? null
          : () => refresh(() => flow.editor.setReverse(clipId, true)),
    ),
    tool(
      'Lens',
      Icons.lens_outlined,
      () => refresh(
        () => flow.editor.addLayer(
          type: 'lens',
          effect: 'vignette',
          start: playhead,
        ),
      ),
    ),
    tool(
      'Light',
      Icons.wb_sunny_outlined,
      () => refresh(
        () => flow.editor.addLayer(
          type: 'adjust',
          params: {'brightness': 0.1},
          start: playhead,
        ),
      ),
    ),
    tool(
      'Split',
      Icons.content_cut,
      () => refresh(() => flow.editor.splitAt(playhead == 0 ? 1 : playhead)),
    ),
    tool(
      'Trim',
      Icons.crop,
      clipId == null
          ? null
          : () => refresh(() => flow.editor.trim(clipId, inPoint: 0.2)),
    ),
  ];
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(tooltip: tooltip, onPressed: onTap, icon: Icon(icon));
  }
}

String _clock(double seconds) {
  final whole = seconds.floor();
  final m = (whole ~/ 60).toString().padLeft(2, '0');
  final s = (whole % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Kept so export code can be unit-tested without the widget.
String previewGraphFor(FlowModel flow) => editFilterGraph(flow.editor.project);
