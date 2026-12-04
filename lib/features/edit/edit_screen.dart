import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Pro-grade mobile NLE Edit screen:
/// - Unobstructed video monitor synced to the timeline playhead
/// - Stationary center playhead over a proportional scrolling multi-track timeline
/// - Pinch-to-zoom & button zoom on the time ruler
/// - Direct-manipulation white bracket trim handles with haptic feedback
/// - Color-coded clip blocks + stacked proportional lens/light layer tracks
/// - Contextual bottom toolbar with progressive-disclosure inspectors
class EditScreen extends ConsumerStatefulWidget {
  const EditScreen({super.key});

  @override
  ConsumerState<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends ConsumerState<EditScreen> {
  final ScrollController _timelineScroll = ScrollController();

  String? _selectedClipId;
  String? _selectedLayerId;
  _EditTool? _activeTool;

  double _playhead = 0.0;
  double _pixelsPerSecond = 56.0;
  double _pinchStartPps = 56.0;
  bool _isPlaying = false;
  bool _watchingExport = false;
  bool _programmaticScroll = false;
  String? _lastCrossedClipId;
  Timer? _playTimer;

  // Light inspector state
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _warmth = 6500.0;

  @override
  void initState() {
    super.initState();
    _timelineScroll.addListener(_onTimelineScrolled);
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _timelineScroll.removeListener(_onTimelineScrolled);
    _timelineScroll.dispose();
    super.dispose();
  }

  void _onTimelineScrolled() {
    if (_programmaticScroll || !_timelineScroll.hasClients) return;
    final flow = ref.read(flowProvider);
    final total = flow.editor.project.duration;
    if (total <= 0) return;

    final nextTime = (_timelineScroll.offset / _pixelsPerSecond).clamp(
      0.0,
      total,
    );
    final hit = _clipUnderTime(flow.editor.project, nextTime);
    if (hit != null && hit.clip.id != _lastCrossedClipId) {
      if (_lastCrossedClipId != null) {
        HapticFeedback.selectionClick();
      }
      _lastCrossedClipId = hit.clip.id;
      final mode = _modeFromClip(hit.clip);
      if (mode != null &&
          flow.derivedPaths.containsKey(mode) &&
          !_watchingExport &&
          flow.activePreviewMode != mode) {
        flow.selectPreviewMode(mode);
      }
    }
    setState(() => _playhead = nextTime);
  }

  void _scrollToTime(double seconds) {
    if (!_timelineScroll.hasClients) return;
    final maxScroll = _timelineScroll.position.maxScrollExtent;
    final target = (seconds * _pixelsPerSecond).clamp(0.0, maxScroll);
    _programmaticScroll = true;
    _timelineScroll.jumpTo(target);
    _programmaticScroll = false;
  }

  void _togglePlayback(EditProject project) {
    if (project.duration <= 0) return;
    if (_isPlaying) {
      _stopPlayback();
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _isPlaying = true;
      if (_playhead >= project.duration - 0.05) {
        _playhead = 0.0;
        _scrollToTime(0.0);
      }
    });
    _playTimer?.cancel();
    _playTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted) return;
      final flow = ref.read(flowProvider);
      final total = flow.editor.project.duration;
      if (total <= 0) {
        _stopPlayback();
        return;
      }
      var next = _playhead + 0.033;
      if (next >= total) {
        next = 0.0;
      }
      setState(() => _playhead = next);
      _scrollToTime(next);
    });
  }

  void _stopPlayback() {
    _playTimer?.cancel();
    _playTimer = null;
    if (_isPlaying && mounted) {
      setState(() => _isPlaying = false);
    }
  }

  void _setZoom(double nextPps) {
    final clamped = nextPps.clamp(24.0, 160.0);
    if ((clamped - _pixelsPerSecond).abs() < 0.5) return;
    setState(() => _pixelsPerSecond = clamped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToTime(_playhead);
    });
  }

  ({EditClip clip, double localSeconds})? _clipUnderTime(
    EditProject project,
    double time,
  ) {
    var cursor = 0.0;
    for (final clip in project.clips) {
      final len = clip.timelineLength;
      if (time >= cursor && time <= cursor + len) {
        final local = clip.inPoint + (time - cursor) * clip.speed;
        return (clip: clip, localSeconds: local);
      }
      cursor += len;
    }
    if (project.clips.isNotEmpty) {
      final last = project.clips.last;
      return (clip: last, localSeconds: last.inPoint);
    }
    return null;
  }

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
    if (lower.contains('slowmo') || lower.contains('slow')) return 'Slow-mo';
    if (lower.contains('timelapse') || lower.contains('lapse')) {
      return 'Time-lapse';
    }
    if (lower.contains('cinematic') || lower.contains('cine')) {
      return 'Cinematic';
    }
    if (lower.contains('normal')) return 'Normal';
    return clip.id;
  }

  Color _clipColor(EditClip clip) {
    final lower = clip.src.toLowerCase();
    if (lower.contains('slowmo') || lower.contains('slow')) {
      return const Color(0xFF7A3B36);
    }
    if (lower.contains('timelapse') || lower.contains('lapse')) {
      return const Color(0xFF2E6B47);
    }
    if (lower.contains('cinematic') || lower.contains('cine')) {
      return const Color(0xFF246A73);
    }
    return const Color(0xFF36507A);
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
    final underPlayhead = _clipUnderTime(project, clampedPlayhead);

    final previewFile = (_watchingExport && flow.lastExportedEditPath != null)
        ? flow.lastExportedEditPath
        : flow.activePreviewPath;

    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 70),
        child: const VoiceMicButton(),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // 1. Top Header Bar (matches frameflow-edit-timeline.png)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 16, 4),
              child: Row(
                children: [
                  _RoundNavButton(
                    tooltip: 'Back',
                    icon: Icons.arrow_back,
                    onTap: () {
                      _stopPlayback();
                      flow.open(AppPage.saved);
                    },
                  ),
                  const SizedBox(width: 6),
                  _RoundNavButton(
                    tooltip: 'Undo',
                    icon: Icons.undo,
                    onTap: flow.editor.canUndo
                        ? () {
                            HapticFeedback.selectionClick();
                            flow.editor.undo();
                            flow.refresh();
                          }
                        : null,
                  ),
                  const SizedBox(width: 6),
                  _RoundNavButton(
                    tooltip: 'Redo',
                    icon: Icons.redo,
                    onTap: flow.editor.canRedo
                        ? () {
                            HapticFeedback.selectionClick();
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    onPressed: flow.exportBusy
                        ? null
                        : () async {
                            _stopPlayback();
                            final ok = await flow.exportEdit();
                            if (ok && mounted) {
                              HapticFeedback.mediumImpact();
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
                        : const Text(
                            'Export',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                ],
              ),
            ),

            if (flow.agentReply != null && flow.agentReply!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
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

            // 2. Unobstructed Video Monitor
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: Container(
                height: 205,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2024),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: FrameFlowTheme.line),
                ),
                alignment: Alignment.center,
                child: previewFile != null
                    ? ProxyPreview(
                        key: ValueKey(previewFile),
                        path: previewFile,
                        showControls: false,
                        externalPlaying: _isPlaying,
                        seekSeconds: underPlayhead?.localSeconds,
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
            ),

            // 3. Macro Scrubber + Transport Bar (Timecode · Play/Pause · Zoom)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                  activeTrackColor: FrameFlowTheme.accent,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  key: const Key('playhead-slider'),
                  value: clampedPlayhead,
                  min: 0,
                  max: totalDuration > 0 ? totalDuration : 1,
                  onChanged: totalDuration > 0
                      ? (value) {
                          _stopPlayback();
                          setState(() => _playhead = value);
                          _scrollToTime(value);
                        }
                      : null,
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        style: const TextStyle(
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        children: [
                          TextSpan(
                            text: _clock(clampedPlayhead),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: ' / ${_clock(totalDuration)}',
                            style: const TextStyle(color: FrameFlowTheme.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Prominent circular Play / Pause button
                  GestureDetector(
                    key: const Key('transport-play-pause'),
                    onTap: () => _togglePlayback(project),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isPlaying ? Icons.pause : Icons.play_arrow,
                        color: Colors.black,
                        size: 26,
                      ),
                    ),
                  ),
                  // Single-handed timeline zoom buttons (supplementing pinch-to-zoom)
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _MiniIconButton(
                          key: const Key('timeline-zoom-out'),
                          tooltip: 'Zoom out',
                          icon: Icons.remove,
                          onTap: () => _setZoom(_pixelsPerSecond * 0.75),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${(_pixelsPerSecond / 56.0).toStringAsFixed(1)}×',
                          style: const TextStyle(
                            fontSize: 11,
                            color: FrameFlowTheme.muted,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 4),
                        _MiniIconButton(
                          key: const Key('timeline-zoom-in'),
                          tooltip: 'Zoom in',
                          icon: Icons.add,
                          onTap: () => _setZoom(_pixelsPerSecond * 1.33),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 4. Compact Source Switcher + Selected Clip Contextual Bar
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  if (flow.lastExportedEditPath != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: const Key('preview-source-export'),
                        label: const Text('Exported'),
                        visualDensity: VisualDensity.compact,
                        selected: _watchingExport,
                        selectedColor: FrameFlowTheme.accent,
                        onSelected: (_) =>
                            setState(() => _watchingExport = true),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: const Key('preview-source-master'),
                      label: const Text('Master'),
                      visualDensity: VisualDensity.compact,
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
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('preview-source-${mode.wireName}'),
                          label: Text(mode.title),
                          visualDensity: VisualDensity.compact,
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

            const SizedBox(height: 6),

            // 5. Pro Multi-Track Proportional Timeline with Stationary Center Playhead
            Expanded(
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF141417),
                  border: Border(top: BorderSide(color: FrameFlowTheme.line)),
                ),
                child: Column(
                  children: [
                    // Slim contextual clip-action strip
                    if (selectedClip != null)
                      Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        color: const Color(0xFF1A1A1E),
                        child: Row(
                          children: [
                            Text(
                              '${_friendlyClipName(selectedClip)} · ${selectedClip.timelineLength.toStringAsFixed(1)}s',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.white70,
                              ),
                            ),
                            const Spacer(),
                            _MiniIconButton(
                              key: const Key('clip-move-left'),
                              tooltip: 'Move left',
                              icon: Icons.chevron_left,
                              onTap: selectedIndex > 0
                                  ? () {
                                      HapticFeedback.selectionClick();
                                      flow.editor.move(
                                        selectedClip.id,
                                        selectedIndex - 1,
                                      );
                                      flow.refresh();
                                    }
                                  : null,
                            ),
                            _MiniIconButton(
                              key: const Key('clip-move-right'),
                              tooltip: 'Move right',
                              icon: Icons.chevron_right,
                              onTap:
                                  selectedIndex >= 0 &&
                                      selectedIndex < project.clips.length - 1
                                  ? () {
                                      HapticFeedback.selectionClick();
                                      flow.editor.move(
                                        selectedClip.id,
                                        selectedIndex + 1,
                                      );
                                      flow.refresh();
                                    }
                                  : null,
                            ),
                            _MiniIconButton(
                              key: const Key('clip-duplicate'),
                              tooltip: 'Duplicate clip',
                              icon: Icons.copy,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                flow.editor.duplicate(selectedClip.id);
                                flow.refresh();
                              },
                            ),
                            _MiniIconButton(
                              key: const Key('clip-delete'),
                              tooltip: 'Delete clip',
                              icon: Icons.delete_outline,
                              color: FrameFlowTheme.accent,
                              onTap: project.clips.length > 1
                                  ? () {
                                      HapticFeedback.mediumImpact();
                                      flow.editor.deleteClip(selectedClip.id);
                                      setState(() => _selectedClipId = null);
                                      flow.refresh();
                                    }
                                  : null,
                            ),
                          ],
                        ),
                      ),

                    // Scrolling proportional canvas with fixed center playhead needle
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final viewportW = constraints.maxWidth;
                          final halfW = viewportW / 2;
                          var clipsSumW = 0.0;
                          for (final c in project.clips) {
                            clipsSumW +=
                                math.max(
                                  c.timelineLength * _pixelsPerSecond,
                                  64.0,
                                ) +
                                2.0;
                          }
                          var layersMaxW = 0.0;
                          for (final l in project.layers) {
                            final right =
                                l.start * _pixelsPerSecond +
                                math.max(
                                  (l.end - l.start) * _pixelsPerSecond,
                                  92.0,
                                );
                            if (right > layersMaxW) layersMaxW = right;
                          }
                          final contentW = math.max(
                            math.max(
                              totalDuration * _pixelsPerSecond,
                              math.max(clipsSumW, layersMaxW),
                            ),
                            120.0,
                          );
                          final totalCanvasW = contentW + viewportW;

                          return GestureDetector(
                            onScaleStart: (_) {
                              _pinchStartPps = _pixelsPerSecond;
                            },
                            onScaleUpdate: (details) {
                              if ((details.scale - 1.0).abs() > 0.02) {
                                _setZoom(_pinchStartPps * details.scale);
                              }
                            },
                            child: Stack(
                              children: [
                                SingleChildScrollView(
                                  controller: _timelineScroll,
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  child: SizedBox(
                                    width: totalCanvasW,
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.only(
                                        bottom: 16,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // Time Ruler
                                          SizedBox(
                                            height: 24,
                                            width: totalCanvasW,
                                            child: CustomPaint(
                                              painter: _TimeRulerPainter(
                                                leadingPadding: halfW,
                                                durationSeconds: math.max(
                                                  totalDuration,
                                                  4.0,
                                                ),
                                                pixelsPerSecond:
                                                    _pixelsPerSecond,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 6),

                                          // Main Video Track (V1) — proportional color-coded clips + bracket trim handles
                                          Padding(
                                            padding: EdgeInsets.only(
                                              left: halfW,
                                              right: halfW,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                for (final clip
                                                    in project.clips)
                                                  _ProportionalClipBlock(
                                                    clip: clip,
                                                    label: _friendlyClipName(
                                                      clip,
                                                    ),
                                                    color: _clipColor(clip),
                                                    width: math.max(
                                                      clip.timelineLength *
                                                          _pixelsPerSecond,
                                                      64.0,
                                                    ),
                                                    selected:
                                                        selectedClip?.id ==
                                                        clip.id,
                                                    pixelsPerSecond:
                                                        _pixelsPerSecond,
                                                    onTap: () {
                                                      HapticFeedback.selectionClick();
                                                      setState(() {
                                                        _selectedClipId =
                                                            clip.id;
                                                        _selectedLayerId = null;
                                                        _watchingExport = false;
                                                      });
                                                      final mode =
                                                          _modeFromClip(clip);
                                                      if (mode != null &&
                                                          flow.derivedPaths
                                                              .containsKey(
                                                                mode,
                                                              )) {
                                                        flow.selectPreviewMode(
                                                          mode,
                                                        );
                                                      }
                                                    },
                                                    onTrimInDelta: (deltaSec) {
                                                      flow.editor.nudgeTrim(
                                                        clip.id,
                                                        inDelta: deltaSec,
                                                      );
                                                      flow.refresh();
                                                    },
                                                    onTrimOutDelta: (deltaSec) {
                                                      flow.editor.nudgeTrim(
                                                        clip.id,
                                                        outDelta: deltaSec,
                                                      );
                                                      flow.refresh();
                                                    },
                                                  ),
                                              ],
                                            ),
                                          ),

                                          // Proportional Stacked Effect & Light Layer Tracks
                                          if (project.layers.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            for (final layer in project.layers)
                                              Padding(
                                                padding: EdgeInsets.only(
                                                  left:
                                                      halfW +
                                                      (layer.start *
                                                          _pixelsPerSecond),
                                                  bottom: 6,
                                                ),
                                                child: _LayerBar(
                                                  layer: layer,
                                                  width: math.max(
                                                    (layer.end - layer.start) *
                                                        _pixelsPerSecond,
                                                    92.0,
                                                  ),
                                                  selected:
                                                      _selectedLayerId ==
                                                      layer.id,
                                                  onTap: () {
                                                    setState(
                                                      () => _selectedLayerId =
                                                          layer.id,
                                                    );
                                                  },
                                                  onDelete: () {
                                                    HapticFeedback.lightImpact();
                                                    flow.editor.deleteLayer(
                                                      layer.id,
                                                    );
                                                    flow.refresh();
                                                  },
                                                ),
                                              ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),

                                // Stationary Center Crimson Playhead Needle
                                IgnorePointer(
                                  child: Align(
                                    alignment: Alignment.center,
                                    child: Column(
                                      children: [
                                        Container(
                                          width: 12,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: FrameFlowTheme.accent,
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Container(
                                            width: 2,
                                            color: FrameFlowTheme.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 6. Progressive-Disclosure Tool Inspector Drawer
            if (_activeTool != null)
              _buildInspector(flow, selectedClip, clampedPlayhead),

            // 7. Bottom Tool Bar (6 crisp tactile cards)
            Container(
              color: const Color(0xFF0E0E11),
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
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
                      icon: Icons.fast_rewind,
                      active: selectedClip?.reverse == true,
                      onTap: selectedClip == null
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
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
                      iconColor: const Color(0xFFFACC15),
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
                              HapticFeedback.mediumImpact();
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

  Widget _buildInspector(FlowModel flow, EditClip? clip, double playhead) {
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
                            HapticFeedback.selectionClick();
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
                          HapticFeedback.lightImpact();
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
                    HapticFeedback.lightImpact();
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
                      'Trim ${_friendlyClipName(clip)} · In ${clip.inPoint.toStringAsFixed(1)}s → Out ${clip.outPoint.toStringAsFixed(1)}s (or drag white handles)',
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
                            HapticFeedback.selectionClick();
                            flow.editor.nudgeTrim(clip.id, inDelta: -0.2);
                            flow.refresh();
                          },
                          child: const Text('In −0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-in-plus'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            flow.editor.nudgeTrim(clip.id, inDelta: 0.2);
                            flow.refresh();
                          },
                          child: const Text('In +0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-out-minus'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            flow.editor.nudgeTrim(clip.id, outDelta: -0.2);
                            flow.refresh();
                          },
                          child: const Text('Out −0.2s'),
                        ),
                        OutlinedButton(
                          key: const Key('trim-out-plus'),
                          onPressed: () {
                            HapticFeedback.selectionClick();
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
    Color? iconColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        key: Key('tool-$label'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            color: active ? FrameFlowTheme.accent : const Color(0xFF1E1E22),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: active ? Colors.white : (iconColor ?? Colors.white),
              ),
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
}

/// Proportional timeline clip with direct-manipulation white bracket trim handles.
class _ProportionalClipBlock extends StatelessWidget {
  const _ProportionalClipBlock({
    required this.clip,
    required this.label,
    required this.color,
    required this.width,
    required this.selected,
    required this.pixelsPerSecond,
    required this.onTap,
    required this.onTrimInDelta,
    required this.onTrimOutDelta,
  });

  final EditClip clip;
  final String label;
  final Color color;
  final double width;
  final bool selected;
  final double pixelsPerSecond;
  final VoidCallback onTap;
  final void Function(double deltaSeconds) onTrimInDelta;
  final void Function(double deltaSeconds) onTrimOutDelta;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key('clip-${clip.id}'),
      onTap: onTap,
      child: Container(
        width: width,
        height: 58,
        margin: const EdgeInsets.only(right: 2),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? Colors.white : Colors.white12,
            width: selected ? 2.2 : 1,
          ),
        ),
        child: Stack(
          children: [
            // Clip title + speed/reverse badges
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: selected ? 18 : 8,
                vertical: 6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${clip.timelineLength.toStringAsFixed(1)}s',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      if (clip.speed != 1)
                        Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '${clip.speed}×',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (clip.reverse)
                        Container(
                          margin: const EdgeInsets.only(left: 3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: FrameFlowTheme.accent,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'REV',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // Left white bracket trim handle (In point)
            if (selected)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  key: Key('trim-handle-in-${clip.id}'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    final delta = details.delta.dx / pixelsPerSecond;
                    if (delta.abs() > 0.005) {
                      onTrimInDelta(delta * clip.speed);
                    }
                  },
                  child: const _TrimBracketHandle(isLeft: true),
                ),
              ),

            // Right white bracket trim handle (Out point)
            if (selected)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  key: Key('trim-handle-out-${clip.id}'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    final delta = details.delta.dx / pixelsPerSecond;
                    if (delta.abs() > 0.005) {
                      onTrimOutDelta(delta * clip.speed);
                    }
                  },
                  child: const _TrimBracketHandle(isLeft: false),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrimBracketHandle extends StatelessWidget {
  const _TrimBracketHandle({required this.isLeft});

  final bool isLeft;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.horizontal(
          left: isLeft ? const Radius.circular(8) : Radius.zero,
          right: isLeft ? Radius.zero : const Radius.circular(8),
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 2.5,
        height: 20,
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _LayerBar extends StatelessWidget {
  const _LayerBar({
    required this.layer,
    required this.width,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final EditLayer layer;
  final double width;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final bg = layer.type == 'adjust'
        ? const Color(0xFF9E7D2B)
        : (layer.effect == 'fisheye'
              ? const Color(0xFF2B7A8C)
              : const Color(0xFF6B4FA0));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        height: 30,
        padding: const EdgeInsets.only(left: 10, right: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? Colors.white : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                layer.effect ?? 'Light',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            IconButton(
              key: Key('delete-layer-${layer.id}'),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              iconSize: 14,
              onPressed: onDelete,
              icon: const Icon(Icons.close, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeRulerPainter extends CustomPainter {
  const _TimeRulerPainter({
    required this.leadingPadding,
    required this.durationSeconds,
    required this.pixelsPerSecond,
  });

  final double leadingPadding;
  final double durationSeconds;
  final double pixelsPerSecond;

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    final minorPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;

    final step = pixelsPerSecond >= 90
        ? 1
        : (pixelsPerSecond >= 45 ? 2 : 5);
    final totalSec = durationSeconds.ceil() + step;

    for (var s = 0; s <= totalSec; s++) {
      final x = leadingPadding + s * pixelsPerSecond;
      if (x > size.width) break;
      final isMajor = s % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? 6 : 12),
        Offset(x, size.height - 2),
        isMajor ? majorPaint : minorPaint,
      );
      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${s}s',
            style: const TextStyle(
              color: Color(0xFF9CA3AF),
              fontSize: 10,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 5));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) {
    return oldDelegate.leadingPadding != leadingPadding ||
        oldDelegate.durationSeconds != durationSeconds ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond;
  }
}

class _RoundNavButton extends StatelessWidget {
  const _RoundNavButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: const Color(0xFF27272A),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white10),
          ),
          child: Icon(
            icon,
            size: 18,
            color: onTap == null ? Colors.white24 : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      iconSize: 17,
      color: color ?? Colors.white70,
      onPressed: onTap,
      icon: Icon(icon),
    );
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
