import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/capture_format.dart';
import '../../state/flow_model.dart';
import '../../state/frameflow_model.dart' show RecordPhase;
import '../../widgets/record_button.dart';
import '../../widgets/viewfinder.dart';

/// Launch screen: live camera viewfinder, high-frame-rate format selector,
/// record button, and settings/library access.
class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({super.key});

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  Timer? _clockTicker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(flowProvider).configureCamera());
    });
  }

  @override
  void dispose() {
    _clockTicker?.cancel();
    super.dispose();
  }

  void _syncTicker(RecordPhase phase) {
    if (phase == RecordPhase.recording) {
      _clockTicker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _clockTicker?.cancel();
      _clockTicker = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(flowProvider);
    final phase = flow.recordPhase;
    _syncTicker(phase);
    final recording = phase != RecordPhase.idle;
    final formats = captureFormats.where((f) => f.supported).toList();

    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Viewfinder(),
          SafeArea(
            child: Stack(
              children: [
                Positioned(
                  left: 16,
                  top: 8,
                  child: Container(
                    key: const Key('fps-pill'),
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      flow.format.caption,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  top: 2,
                  child: IconButton(
                    key: const Key('open-settings'),
                    tooltip: 'Settings',
                    color: Colors.white,
                    onPressed: recording
                        ? null
                        : () => ref.read(flowProvider).open(AppPage.settings),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ),
                if (recording)
                  Positioned(
                    top: 44,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        key: const Key('recording-timer'),
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: FrameFlowTheme.accent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          flow.recordingLabel ?? '● 00:00',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 20,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!recording)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final fmt in formats)
                                ChoiceChip(
                                  key: Key('format-${fmt.id}'),
                                  label: Text(fmt.caption),
                                  selected: flow.format.id == fmt.id,
                                  selectedColor: FrameFlowTheme.accent,
                                  backgroundColor: const Color(0x99000000),
                                  labelStyle: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: flow.format.id == fmt.id
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                  side: BorderSide(
                                    color: flow.format.id == fmt.id
                                        ? FrameFlowTheme.accent
                                        : FrameFlowTheme.line,
                                  ),
                                  onSelected: (_) => unawaited(
                                    ref.read(flowProvider).setFormat(fmt),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (!recording)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
                          child: Text(
                            flow.banner ??
                                'Auto-saves slow-mo, normal, time-lapse & cinematic to the FrameFlow album',
                            key: Key(
                              flow.banner == null
                                  ? 'auto-save-caption'
                                  : 'status-line',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: FrameFlowTheme.muted,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ),
                      SizedBox(
                        height: 88,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (flow.selected != null)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 28),
                                  child: IconButton(
                                    key: const Key('open-saved'),
                                    tooltip: 'Last take',
                                    color: Colors.white,
                                    onPressed: recording
                                        ? null
                                        : () => ref
                                              .read(flowProvider)
                                              .open(AppPage.saved),
                                    icon: const Icon(
                                      Icons.video_library_outlined,
                                      size: 28,
                                    ),
                                  ),
                                ),
                              ),
                            RecordButton(
                              phase: phase,
                              onPressed: () {
                                final model = ref.read(flowProvider);
                                if (phase == RecordPhase.recording) {
                                  unawaited(model.stopRecording());
                                } else {
                                  unawaited(model.startRecording());
                                }
                              },
                            ),
                            if (flow.selected != null)
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 28),
                                  child: IconButton(
                                    key: const Key('open-edit-from-record'),
                                    tooltip: 'Edit last take',
                                    color: Colors.white,
                                    onPressed: recording
                                        ? null
                                        : () => ref
                                              .read(flowProvider)
                                              .openEdit(),
                                    icon: const Icon(
                                      Icons.tune,
                                      size: 28,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
