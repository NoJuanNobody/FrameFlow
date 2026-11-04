import 'dart:io';

import 'package:flutter/material.dart';

import 'app/frameflow_app.dart';
import 'derive/encoders.dart';
import 'export/ffmpeg_runner.dart';
import 'export/kit_ffmpeg_runner.dart';
import 'services/checkpoint.dart';
import 'services/processing_session.dart';
import 'state/flow_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final restored = await loadDeriveCheckpoint();
  runApp(
    FrameFlowApp(
      model: FlowModel(
        restored: restored != null && restored.hasUnfinished ? restored : null,
        runner: _runner(),
        session: MethodChannelProcessingSession(),
        persist: saveDeriveCheckpoint,
      ),
    ),
  );
}

FfmpegRunner _runner() {
  if (Platform.isIOS || Platform.isAndroid) {
    return KitFfmpegRunner(platform: currentEncodePlatform());
  }
  return const ProcessFfmpegRunner();
}
