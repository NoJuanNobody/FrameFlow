import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Plays a recorded master or selected derived version on disk, with tap-to-pause
/// and a compact playback progress bar + timecode so durations are clear.
class ProxyPreview extends StatefulWidget {
  const ProxyPreview({super.key, required this.path, this.showControls = true});

  final String path;
  final bool showControls;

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
      _disposeController();
      _failed = false;
      _load(widget.path);
    }
  }

  void _disposeController() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _controller = null;
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _load(String path) {
    final controller = VideoPlayerController.file(File(path));
    _controller = controller;
    controller.addListener(_onTick);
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
    _disposeController();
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
    final value = controller.value;
    final ratio = value.aspectRatio;
    final totalMs = value.duration.inMilliseconds;
    final posMs = value.position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 1);
    final progress = totalMs > 0 ? posMs / totalMs : 0.0;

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
          if (!value.isPlaying)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: Color(0x99000000),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow,
                color: Colors.white,
                size: 32,
              ),
            ),
          if (widget.showControls)
            Positioned(
              left: 10,
              right: 10,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xAA000000),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      value.isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor: Colors.white24,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_fmt(value.position)} / ${_fmt(value.duration)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _fmt(Duration d) {
  final total = d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
