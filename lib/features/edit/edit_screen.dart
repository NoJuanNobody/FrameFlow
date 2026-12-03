import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../derive/edit_graph.dart';
import '../../derive/edit_project.dart';
import '../../derive/sampling.dart';
import '../../state/flow_model.dart';
import '../voice/voice_sheet.dart';
import 'proxy_preview.dart';

enum _EditTool { speed, lens, light, trim }

const _lensEffects = <(String id, String label)>[
  ('vignette', 'Vignette'),
  ('fisheye', 'Fisheye'),
  ('filmGrain', 'Film Grain'),
  ('rgbSplit', 'RGB Split'),
  ('bloom', 'Bloom'),
  ('halation', 'Halation'),
  ('tiltShift', 'Tilt-Shift'),
  ('anamorphic', 'Anamorphic'),
  ('barrelWarp', 'Barrel Warp'),
  ('motionBlur', 'Motion Blur'),
  ('softEdges', 'Soft Edges'),
];

const _speedStops = <double>[0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 4.0];

class EditScreen extends ConsumerStatefulWidget {
  const EditScreen({super.key});

  @override
  ConsumerState<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends ConsumerState<EditScreen> {
  String? _selectedClipId;
  _EditTool? _activeTool;
  double _playhead = 0.0;
  bool _watchingExport = false;

  // Light inspector state
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _warmth = 6500.0;

  EditClip? _resolveSelectedClip(EditProject project) {
    if (project.clips.isEmpty) return null;
    if (_selectedClipId != null) {
      for (final clip in project.clips) {
        if (clip.id == _selectedClipId) return clip;
      }
    }
    return project.clips.first;
  }

  String _friendlyClipName(EditClip clip) {
    final lower = clip.src.toLowerCase();
    if (lower.contains('slowmo') || lower.contains('slow')) return 'Slow-Mo';
    if (lower.contains('timelapse') || lower.contains('lapse')) {
      return 'Time-lapse';
    }
    if (lower.contains('cinematic') || lower.contains('cine')) {
      return 'Cinematic';
    }
    if (lower.contains('normal')) return 'Normal';
    return clip.id;
  }

  DeriveMode? _modeFromClip(EditClip clip) {
    final lower = clip.src.toLowerCase();
    if (lower.contains('slowmo') || lower.contains('slow')) {
      return DeriveMode.slowMotion;
    }
    if (lower.contains('timelapse') || lower.contains('lapse')) {
      return DeriveMode.timeLapse;
    }
    if (lower.contains('cinematic') || lower.contains('cine')) {
      return DeriveMode.cinematic;
    }
    if (lower.contains('normal')) return DeriveMode.normal;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(flowProvider);
    final project = flow.editor.project;
    final totalDuration = project.duration;
    final clampedPlayhead = totalDuration <= 0
        ? 0.0
        : _playhead.clamp(0.0, totalDuration);
    final selectedClip = _resolveSelectedClip(project);
    final selectedIndex = selectedClip == null
        ? -1
        : project.clips.indexWhere((c) => c.id == selectedClip.id);

    final previewFile =
        (_watchingExport && flow.lastExportedEditPath != null)
        ? flow.lastExportedEditPath
        : flow.activePreviewPath;

    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      floatingActionButton: const VoiceMicButton(),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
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
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton(
                    key: const Key('export-edit'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrameFlowTheme.accent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: flow.exportBusy
                        ? null
                        : () async {
                            final ok = await flow.exportEdit();
                            if (ok && mounted) {
                              setState(() => _watchingExport = true);
                            }
                          },
                    child: flow.exportBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Export'),
                  ),
                ],
              ),
            ),

            if (flow.agentReply != null && flow.agentReply!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: FrameFlowTheme.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: FrameFlowTheme.line),
                  ),
                  child: Text(
                    flow.agentReply!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: FrameFlowTheme.muted,
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 10),

            // Video Preview
            Container(
              height: 185,
              margin: const EdgeInsets.symmetric(horizontal: 20),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: FrameFlowTheme.track,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: FrameFlowTheme.line),
              ),
              alignment: Alignment.center,
              child: previewFile != null
                  ? ProxyPreview(key: ValueKey(previewFile), path: previewFile)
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

            // Source switcher strip
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  if (flow.lastExportedEditPath != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: const Key('preview-source-export'),
                        label: const Text('Exported Edit'),
                        selected: _watchingExport,
                        selectedColor: FrameFlowTheme.accent,
                        onSelected: (_) =>
                            setState(() => _watchingExport = true),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: const Key('preview-source-master'),
                      label: const Text('Master'),
                      selected:
                          !_watchingExport && flow.activePreviewMode == null,
                      selectedColor: FrameFlowTheme.accent,
                      onSelected: (_) {
                        setState(() => _watchingExport = false);
                        flow.selectPreviewMode(null);
                      },
                    ),
                  ),
                  for (final mode in allDeriveModes)
                    if (flow.derivedPaths.containsKey(mode))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: Key('preview-source-${mode.wireName}'),
                          label: Text(mode.title),
                          selected:
                              !_watchingExport &&
                              flow.activePreviewMode == mode,
                          selectedColor: FrameFlowTheme.accent,
                          onSelected: (_) {
                            setState(() => _watchingExport = false);
                            flow.selectPreviewMode(mode);
                          },
                        ),
                      ),
                ],
              ),
            ),

            // Interactive playhead scrubber
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Row(
                children: [
                  Text(
                    _clock(clampedPlayhead),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      key: const Key('playhead-slider'),
                      value: clampedPlayhead,
                      min: 0,
                      max: totalDuration > 0 ? totalDuration : 1,
                      activeColor: FrameFlowTheme.accent,
                      onChanged: totalDuration > 0
                          ? (value) => setState(() => _playhead = value)
                          : null,
                    ),
                  ),
                  Text(
                    _clock(totalDuration),
                    style: const TextStyle(
                      fontSize: 12,
                      color: FrameFlowTheme.muted,
                    ),
                  ),
                ],
              ),
            ),

            // Timeline Clips + Selected Clip Controls + Layers
            Expanded(
              child: Container(
                color: const Color(0xFF18181B),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    Row(
                      children: [
                        const Text(
                          'TIMELINE CLIPS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: FrameFlowTheme.muted,
                          ),
                        ),
                        const Spacer(),
                        if (selectedClip != null) ...[
                          IconButton(
                            key: const Key('clip-move-left'),
                            tooltip: 'Move left',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: selectedIndex > 0
                                ? () {
                                    flow.editor.move(
                                      selectedClip.id,
                                      selectedIndex - 1,
                                    );
                                    flow.refresh();
                                  }
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            key: const Key('clip-move-right'),
                            tooltip: 'Move right',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed:
                                selectedIndex >= 0 &&
                                    selectedIndex < project.clips.length - 1
                                ? () {
                                    flow.editor.move(
                                      selectedClip.id,
                                      selectedIndex + 1,
                                    );
                                    flow.refresh();
                                  }
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                          IconButton(
                            key: const Key('clip-duplicate'),
                            tooltip: 'Duplicate clip',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            onPressed: () {
                              flow.editor.duplicate(selectedClip.id);
                              flow.refresh();
                            },
                            icon: const Icon(Icons.copy),
                          ),
                          IconButton(
                            key: const Key('clip-delete'),
                            tooltip: 'Delete clip',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            color: FrameFlowTheme.accent,
                            onPressed: project.clips.length > 1
                                ? () {
                                    flow.editor.deleteClip(selectedClip.id);
                                    setState(() => _selectedClipId = null);
                                    flow.refresh();
                                  }
                                : null,
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 76,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final clip in project.clips)
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _selectedClipId = clip.id;
                                  _watchingExport = false;
                                });
                                final mode = _modeFromClip(clip);
                                if (mode != null &&
                                    flow.derivedPaths.containsKey(mode)) {
                                  flow.selectPreviewMode(mode);
                                }
                              },
                              child: Container(
                                key: Key('clip-${clip.id}'),
                                width: 152,
                                margin: const EdgeInsets.only(right: 8),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: selectedClip?.id == clip.id
                                      ? const Color(0xFF425E8E)
                                      : const Color(0xFF283A59),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selectedClip?.id == clip.id
                                        ? FrameFlowTheme.accent
                                        : Colors.white12,
                                    width: selectedClip?.id == clip.id
                                        ? 2
                                        : 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _friendlyClipName(clip),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          clip.id,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Colors.white60,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            '${clip.timelineLength.toStringAsFixed(1)}s',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        if (clip.speed != 1)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.black38,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '${clip.speed}×',
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        if (clip.reverse)
                                          Container(
                                            margin: const EdgeInsets.only(
                                              left: 4,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: FrameFlowTheme.accent,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'REV',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    if (project.layers.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'EFFECT & LIGHT LAYERS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: FrameFlowTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final layer in project.layers)
                        Container(
                          height: 38,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.only(left: 12, right: 4),
                          decoration: BoxDecoration(
                            color: layer.type == 'lens'
                                ? const Color(0xFF5A3E8A)
                                : const Color(0xFF7B5428),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                layer.type == 'lens'
                                    ? Icons.lens_outlined
                                    : Icons.wb_sunny_outlined,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${layer.effect ?? 'Light grade'} · ${layer.start.toStringAsFixed(1)}s–${layer.end.toStringAsFixed(1)}s',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                key: Key('delete-layer-${layer.id}'),
                                tooltip: 'Remove layer',
                                visualDensity: VisualDensity.compact,
                                iconSize: 18,
                                onPressed: () {
                                  flow.editor.deleteLayer(layer.id);
                                  flow.refresh();
                                },
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),

            // Interactive Tool Inspector Drawer
            if (_activeTool != null)
              _buildInspector(flow, selectedClip, clampedPlayhead),

            // Bottom Tool Bar
            Container(
              color: const Color(0xFF121215),
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _toolButton(
                      label: 'Speed',
                      icon: Icons.speed,
                      active: _activeTool == _EditTool.speed,
                      onTap: selectedClip == null
                          ? null
                          : () => setState(() {
                              _activeTool = _activeTool == _EditTool.speed
                                  ? null
                                  : _EditTool.speed;
                            }),
                    ),
                  ),
                  Expanded(
                    child: _toolButton(
                      label: 'Reverse',
                      icon: Icons.swap_horiz,
                      active: selectedClip?.reverse == true,
                      onTap: selectedClip == null
                          ? null
                          : () {
                              flow.editor.setReverse(
                                selectedClip.id,
                                !selectedClip.reverse,
                              );
                              flow.refresh();
                            },
                    ),
                  ),
                  Expanded(
                    child: _toolButton(
                      label: 'Lens',
                      icon: Icons.lens_outlined,
                      active: _activeTool == _EditTool.lens,
                      onTap: () => setState(() {
                        _activeTool = _activeTool == _EditTool.lens
                            ? null
                            : _EditTool.lens;
                      }),
                    ),
                  ),
                  Expanded(
                    child: _toolButton(
                      label: 'Light',
                      icon: Icons.wb_sunny_outlined,
                      active: _activeTool == _EditTool.light,
                      onTap: () => setState(() {
                        _activeTool = _activeTool == _EditTool.light
                            ? null
                            : _EditTool.light;
                      }),
                    ),
                  ),
                  Expanded(
                    child: _toolButton(
                      label: 'Split',
                      icon: Icons.content_cut,
                      active: false,
                      onTap: totalDuration > 0.2
                          ? () {
                              final target = clampedPlayhead <= 0.05
                                  ? (totalDuration / 2)
                                  : clampedPlayhead;
                              flow.editor.splitAt(target);
                              flow.refresh();
                            }
                          : null,
                    ),
                  ),
                  Expanded(
                    child: _toolButton(
                      label: 'Trim',
                      icon: Icons.crop,
                      active: _activeTool == _EditTool.trim,
                      onTap: selectedClip == null
                          ? null
                          : () => setState(() {
                              _activeTool = _activeTool == _EditTool.trim
                                  ? null
                                  : _EditTool.trim;
                            }),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInspector(
    FlowModel flow,
    EditClip? clip,
    double playhead,
  ) {
    return Container(
      key: const Key('edit-inspector'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: const BoxDecoration(
        color: FrameFlowTheme.card,
        border: Border(top: BorderSide(color: FrameFlowTheme.line)),
      ),
      child: switch (_activeTool!) {
        _EditTool.speed => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Speed · ${clip == null ? '' : _friendlyClipName(clip)} (${clip?.speed ?? 1}×)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final stop in _speedStops)
                  ChoiceChip(
                    key: Key('speed-$stop'),
                    label: Text('$stop×'),
                    selected: clip != null && (clip.speed - stop).abs() < 0.01,
                    selectedColor: FrameFlowTheme.accent,
                    onSelected: clip == null
                        ? null
                        : (_) {
                            flow.editor.setSpeed(clip.id, stop);
                            flow.refresh();
                          },
                  ),
              ],
            ),
          ],
        ),
        _EditTool.lens => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add Lens Layer at ${_clock(playhead)}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (id, label) in _lensEffects)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        key: Key('lens-$id'),
                        label: Text(label),
                        onPressed: () {
                          flow.editor.addLayer(
                            type: 'lens',
                            effect: id,
                            start: playhead,
                            end: playhead + 3,
                          );
                          flow.refresh();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        _EditTool.light => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Light Grade at ${_clock(playhead)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                FilledButton(
                  key: const Key('apply-light-layer'),
                  style: FilledButton.styleFrom(
                    backgroundColor: FrameFlowTheme.accent,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    flow.editor.addLayer(
                      type: 'adjust',
                      params: {
                        'brightness': _brightness,
                        'contrast': _contrast,
                        'saturation': _saturation,
                        'warmth': _warmth,
                      },
                      start: playhead,
                      end: playhead + 3,
                    );
                    flow.refresh();
                  },
                  child: const Text('Apply'),
                ),
              ],
            ),
            _lightSlider(
              'Brightness',
              _brightness,
              -0.5,
              0.5,
              (v) => setState(() => _brightness = v),
            ),
            _lightSlider(
              'Contrast',
              _contrast,
              0.5,
              1.5,
              (v) => setState(() => _contrast = v),
            ),
            _lightSlider(
              'Saturation',
              _saturation,
              0.0,
              2.0,
              (v) => setState(() => _saturation = v),
            ),
            _lightSlider(
              'Warmth',
              _warmth,
              2500,
              9000,
              (v) => setState(() => _warmth = v),
            ),
          ],
        ),
        _EditTool.trim =>
          clip == null
              ? const SizedBox.shrink()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Trim ${_friendlyClipName(clip)} · In ${clip.inPoint.toStringAsFixed(1)}s → Out ${clip.outPoint.toStringAsFixed(1)}s',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          key: const Key('trim-in-minus'),
                          onPressed: () {
                            flow.editor.nudgeTrim(clip.id, inDelta: -0.2);
                            flow.refresh();
                          },
                          child: const Text('In −0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-in-plus'),
                          onPressed: () {
                            flow.editor.nudgeTrim(clip.id, inDelta: 0.2);
                            flow.refresh();
                          },
                          child: const Text('In +0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-out-minus'),
                          onPressed: () {
                            flow.editor.nudgeTrim(clip.id, outDelta: -0.2);
                            flow.refresh();
                          },
                          child: const Text('Out −0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-out-plus'),
                          onPressed: () {
                            flow.editor.nudgeTrim(clip.id, outDelta: 0.2);
                            flow.refresh();
                          },
                          child: const Text('Out +0.2s'),
                        ),
                      ],
                    ),
                  ],
                ),
      },
    );
  }

  Widget _lightSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: FrameFlowTheme.muted),
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: FrameFlowTheme.accent,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 42,
            child: Text(
              max > 100 ? '${value.round()}K' : value.toStringAsFixed(2),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolButton({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        key: Key('tool-$label'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 60,
          decoration: BoxDecoration(
            color: active ? FrameFlowTheme.accent : FrameFlowTheme.raised,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: Colors.white),
              const SizedBox(height: 3),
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
  final safe = seconds < 0 ? 0.0 : seconds;
  final whole = safe.floor();
  final tenths = ((safe - whole) * 10).floor();
  final m = (whole ~/ 60).toString().padLeft(2, '0');
  final s = (whole % 60).toString().padLeft(2, '0');
  return '$m:$s.$tenths';
}

/// Kept so export code can be unit-tested without the widget.
String previewGraphFor(FlowModel flow) => editFilterGraph(flow.editor.project);
