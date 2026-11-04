import 'dart:io';

import 'package:flutter/foundation.dart';

import '../capture/master_capture.dart';
import '../data/sample_library.dart';
import '../derive/sampling.dart';
import '../export/auto_derive.dart';
import '../export/ffmpeg_runner.dart';
import '../export/gallery_saver.dart';
import '../models/capture_format.dart';
import '../models/master_recording.dart';

enum RecordPhase { idle, recording, saving }

/// Home-screen state: the current take, which modes will be saved, and the library.
class FrameFlowModel extends ChangeNotifier {
  FrameFlowModel({
    MasterCapture? capture,
    DeriveSaver? pipeline,
    List<MasterRecording>? masters,
    this.workDirectory,
    DateTime Function()? clock,
  }) : capture = capture ?? const PlaceholderCapture(),
       clock = clock ?? DateTime.now,
       pipeline =
           pipeline ??
           AutoDerivePipeline(
             runner: const ProcessFfmpegRunner(),
             gallery: GalGallerySaver(),
           ),
       masters = [...(masters ?? sampleMasters)];

  final MasterCapture capture;
  final DeriveSaver pipeline;

  /// Intermediate encodes go here before they are copied to the photo library.
  /// Defaults to a directory under the system temp dir.
  final String? workDirectory;
  final DateTime Function() clock;

  final List<MasterRecording> masters;

  RecordPhase phase = RecordPhase.idle;
  DateTime? recordingStartedAt;
  CaptureFormat format = defaultCaptureFormat;
  int timeLapseFactor = 8;
  String? status;
  String? modeWarning;

  final Set<DeriveMode> _enabled = {...allDeriveModes};

  Set<DeriveMode> get enabledModes => Set.unmodifiable(_enabled);

  bool isEnabled(DeriveMode mode) => _enabled.contains(mode);

  void setFormat(CaptureFormat next) {
    if (!next.supported || next.id == format.id) return;
    format = next;
    notifyListeners();
  }

  void setTimeLapseFactor(int factor) {
    if (factor < 2 || factor == timeLapseFactor) return;
    timeLapseFactor = factor;
    notifyListeners();
  }

  /// Turns a mode on or off. The last remaining mode stays on.
  void setModeEnabled(DeriveMode mode, bool enabled) {
    if (enabled) {
      _enabled.add(mode);
      modeWarning = null;
      notifyListeners();
      return;
    }
    if (_enabled.length == 1 && _enabled.contains(mode)) {
      modeWarning = 'Keep one mode on. A finished recording always saves at least one video.';
      notifyListeners();
      return;
    }
    _enabled.remove(mode);
    modeWarning = null;
    notifyListeners();
  }

  /// `● 00:12` while a take is running. Null when the record button is idle.
  String? get recordingLabel {
    final started = recordingStartedAt;
    if (started == null || phase == RecordPhase.idle) return null;
    final seconds = clock().difference(started).inSeconds;
    final safe = seconds < 0 ? 0 : seconds;
    final minutes = (safe ~/ 60).toString().padLeft(2, '0');
    final remainder = (safe % 60).toString().padLeft(2, '0');
    return '● $minutes:$remainder';
  }

  SamplingPlan planFor(DeriveMode mode) {
    return planDerivation(
      mode: mode,
      sourceFps: format.fps,
      timeLapseFactor: timeLapseFactor,
    );
  }

  Future<void> startRecording() async {
    if (phase != RecordPhase.idle) return;
    phase = RecordPhase.recording;
    status = null;
    recordingStartedAt = clock();
    notifyListeners();
    try {
      await capture.start(
        sourceFps: format.fps,
        width: format.width,
        height: format.height,
      );
    } catch (error) {
      phase = RecordPhase.idle;
      recordingStartedAt = null;
      status = 'Camera is not connected, so nothing was saved.';
      notifyListeners();
    }
  }

  Future<void> stopRecording() async {
    if (phase != RecordPhase.recording) return;
    phase = RecordPhase.saving;
    notifyListeners();
    final modes = Set<DeriveMode>.of(_enabled);
    final lapse = timeLapseFactor;
    try {
      final master = await capture.finish();
      if (master == null) {
        status = 'Camera is not connected, so nothing was saved.';
        return;
      }
      final batch = await pipeline.deriveAndSave(
        master: master,
        modes: modes,
        workDirectory: workDirectory ?? _defaultWorkDirectory,
        timeLapseFactor: lapse,
      );
      masters.insert(
        0,
        MasterRecording.fromCapture(
          master,
          savedModes: batch.savedModes,
          recordedOn: DateTime.now(),
        ),
      );
      status = batch.message;
    } catch (error) {
      status = 'Could not save the derived videos.';
    } finally {
      phase = RecordPhase.idle;
      recordingStartedAt = null;
      notifyListeners();
    }
  }

  static String get _defaultWorkDirectory =>
      '${Directory.systemTemp.path}/frameflow';
}
