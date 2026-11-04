import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Plays the low-resolution proxy made by FFmpegKit.
class ProxyPreview extends StatefulWidget {
  const ProxyPreview({super.key, required this.path});

  final String path;

  @override
  State<ProxyPreview> createState() => _ProxyPreviewState();
}

class _ProxyPreviewState extends State<ProxyPreview> {
  VideoPlayerController? _controller;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    final controller = VideoPlayerController.file(File(widget.path));
    _controller = controller;
    controller.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      controller.setLooping(true);
      controller.play();
    }).catchError((Object _) {
      if (!mounted) return;
      setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_failed || controller == null || !controller.value.isInitialized) {
      return Text(_failed ? 'Preview is not ready' : 'Loading preview…');
    }
    final ratio = controller.value.aspectRatio;
    return AspectRatio(
      aspectRatio: ratio == 0 ? 16 / 9 : ratio,
      child: VideoPlayer(controller),
    );
  }
}
