import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../state/flow_model.dart';

class GuideScreen extends ConsumerWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      appBar: AppBar(
        backgroundColor: FrameFlowTheme.background,
        title: const Text('Filming guide'),
        leading: IconButton(
          onPressed: () => ref.read(flowProvider).open(AppPage.pick),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Film in Slo-mo at 1080p and 240 fps, saved in HEVC, in bright daylight.\n\n'
          'Lock focus and exposure, and keep the phone steady.\n\n'
          'Do not trim or edit the clip in Photos first. FrameFlow reads the original file and ignores the slo-mo ramp.',
          style: TextStyle(fontSize: 18, height: 1.4),
        ),
      ),
    );
  }
}

class LicensesScreen extends ConsumerWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      appBar: AppBar(
        backgroundColor: FrameFlowTheme.background,
        title: const Text('Licenses'),
        leading: IconButton(
          onPressed: () => ref.read(flowProvider).open(AppPage.settings),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'FrameFlow’s own source is under the MIT license in LICENSE.\n\n'
          'Video encoding uses ffmpeg_kit_flutter_new_full. That package is LGPL and has no GPL codecs. '
          'The package named ffmpeg_kit_flutter_new is the GPL build and includes libx264, so FrameFlow does not use it. '
          'iOS encodes with VideoToolbox and Android with MediaCodec. If hardware encoding fails, that version retries with the built-in mpeg4 encoder. libopenh264 would be license-compatible, but this kit does not include it.\n\n'
          'LGPL on iOS still expects a way to relink the library. That obligation is not a legal opinion. Decide it before an App Store release.\n\n'
          'Lens flares and light leaks are drawn with ffmpeg geq. No third-party overlay clips are bundled.',
          style: TextStyle(height: 1.4),
        ),
      ),
    );
  }
}
