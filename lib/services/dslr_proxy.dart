/// Proxy transcode for a file imported from Files.
///
/// Keeps the source frame rate, scales to 1080p, and uses a hardware HEVC
/// encoder. libx264 is not offered. RAW formats are refused.
class DslrImportPlan {
  const DslrImportPlan({
    required this.accepted,
    required this.message,
    this.arguments = const [],
  });

  final bool accepted;
  final String message;
  final List<String> arguments;
}

const _rawExtensions = {'.braw', '.dng', '.ari'};

DslrImportPlan planDslrImport({
  required String inputPath,
  required String outputPath,
  String encoder = 'hevc_videotoolbox',
  int targetHeight = 1080,
}) {
  final lower = inputPath.toLowerCase();
  for (final ext in _rawExtensions) {
    if (lower.endsWith(ext)) {
      return const DslrImportPlan(
        accepted: false,
        message:
            'ProRes RAW, BRAW, and CinemaDNG are out of scope. They need debayering this app does not do.',
      );
    }
  }
  return DslrImportPlan(
    accepted: true,
    message:
        'This file will be converted to a ${targetHeight}p 4:2:0 HEVC proxy that keeps its frame rate. '
        'Decode speed should be measured with tools/benchmark_decode.sh before relying on it.',
    arguments: [
      '-y',
      '-i',
      inputPath,
      '-vf',
      'scale=-2:$targetHeight',
      '-c:v',
      encoder,
      '-pix_fmt',
      'yuv420p',
      '-tag:v',
      'hvc1',
      '-fps_mode',
      'passthrough',
      outputPath,
    ],
  );
}
