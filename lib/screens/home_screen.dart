import 'dart:async';

import 'package:flutter/material.dart';

import '../state/frameflow_model.dart';
import '../theme.dart';
import '../widgets/record_button.dart';
import '../widgets/viewfinder.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.model});

  final FrameFlowModel model;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final phase = model.phase;
        final recording = phase != RecordPhase.idle;
        final note = model.status;
        return Scaffold(
          backgroundColor: FrameFlowTheme.preview,
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Viewfinder(),
              SafeArea(
                child: Stack(
                  children: [
                    Positioned(
                      left: 16,
                      top: 6,
                      child: _FpsPill(label: '${model.format.fps} fps'),
                    ),
                    Positioned(
                      right: 4,
                      top: 0,
                      child: IconButton(
                        key: const Key('open-settings'),
                        tooltip: 'Settings',
                        color: FrameFlowTheme.ink,
                        iconSize: 24,
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (context) =>
                                  SettingsScreen(model: model),
                            ),
                          );
                        },
                        icon: const Icon(Icons.settings),
                      ),
                    ),
                    if (recording)
                      Positioned(
                        top: 40,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _RecordingClock(
                            label: model.recordingLabel ?? '● 00:00',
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
                              padding: const EdgeInsets.fromLTRB(40, 0, 40, 18),
                              child: Text(
                                note ??
                                    'Auto-saves slow-mo, normal, time-lapse & cinematic to Camera Roll',
                                key: Key(
                                  note == null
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
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 28),
                                    child: _LibraryThumb(
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (context) =>
                                                LibraryScreen(model: model),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                RecordButton(
                                  phase: phase,
                                  onPressed: () {
                                    if (phase == RecordPhase.recording) {
                                      unawaited(model.stopRecording());
                                    } else {
                                      unawaited(model.startRecording());
                                    }
                                  },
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
      },
    );
  }
}

class _FpsPill extends StatelessWidget {
  const _FpsPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('fps-pill'),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0x8C000000),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: FrameFlowTheme.ink,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

class _LibraryThumb extends StatelessWidget {
  const _LibraryThumb({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Library',
      child: Semantics(
        button: true,
        label: 'Library',
        child: GestureDetector(
          key: const Key('open-library'),
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: FrameFlowTheme.libraryThumb,
              borderRadius: BorderRadius.all(Radius.circular(10)),
              border: Border.fromBorderSide(
                BorderSide(color: FrameFlowTheme.ink, width: 2),
              ),
            ),
            child: SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );
  }
}

class _RecordingClock extends StatefulWidget {
  const _RecordingClock({required this.label});

  final String label;

  @override
  State<_RecordingClock> createState() => _RecordingClockState();
}

class _RecordingClockState extends State<_RecordingClock> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('recording-timer'),
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: FrameFlowTheme.record,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        widget.label,
        style: const TextStyle(
          color: FrameFlowTheme.ink,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}
