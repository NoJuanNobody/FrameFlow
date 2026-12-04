import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../capture/master_capture.dart';
import '../theme.dart';

/// Live native camera preview on iOS (AVCaptureVideoPreviewLayer) and Android
/// (Camera2 TextureView), with a clean dark viewfinder surface in tests/desktop.
class Viewfinder extends StatelessWidget {
  const Viewfinder({super.key, this.useNativePreview = true});

  final bool useNativePreview;

  @override
  Widget build(BuildContext context) {
    if (useNativePreview && !kIsWeb && !_isTestEnvironment) {
      if (Platform.isIOS) {
        return const UiKitView(
          viewType: PlatformMasterCapture.previewViewType,
          creationParamsCodec: StandardMessageCodec(),
        );
      }
      if (Platform.isAndroid) {
        return const AndroidView(
          viewType: PlatformMasterCapture.previewViewType,
          creationParamsCodec: StandardMessageCodec(),
        );
      }
    }
    return const ColoredBox(
      color: FrameFlowTheme.preview,
      child: Center(
        child: Icon(
          Icons.videocam_outlined,
          color: FrameFlowTheme.previewLabel,
          size: 40,
        ),
      ),
    );
  }

  bool get _isTestEnvironment =>
      Platform.environment.containsKey('FLUTTER_TEST');
}
