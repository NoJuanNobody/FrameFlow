import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Plays a recorded master or selected derived version on disk.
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
    _load(widget.path);
  }

  @override
  void didUpdateWidget(covariant ProxyPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _controller?.dispose();
      _controller = null;
      _failed = false;
      _load(widget.path);
    }
  }

  void _load(String path) {
    final controller = VideoPlayerController.file(File(path));
    _controller = controller;
    controller
        .initialize()
        .then((_) {
          if (!mounted || _controller != controller) return;
          setState(() {});
          controller.setLooping(true);
          controller.play();
        })
        .catchError((Object _) {
          if (!mounted || _controller != controller) return;
          setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_failed || controller == null || !controller.value.isInitialized) {
      return Text(_failed ? 'Preview is not ready' : 'Loading preview…');
    }
    final ratio = controller.value.aspectRatio;
    return GestureDetector(
      key: const Key('preview-toggle'),
      onTap: _togglePlay,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: ratio == 0 ? 16 / 9 : ratio,
            child: VideoPlayer(controller),
          ),
          if (!controller.value.isPlaying)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: Color(0x99000000),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow, color: Colors.white, size: 32),
            ),
        ],
      ),
    );
  }
}
