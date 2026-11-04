/// Reverse runs after the clip is already at the output frame rate.
///
/// ffmpeg's `reverse` filter holds every frame in RAM. Each chunk stays
/// under [maxBytes] using `width * height * 1.5 * frames`.
class ReverseChunkPlan {
  const ReverseChunkPlan({
    required this.chunks,
    required this.framesPerChunk,
    required this.width,
    required this.height,
    required this.fps,
  });

  final int chunks;
  final int framesPerChunk;
  final int width;
  final int height;
  final int fps;

  int get framesPerChunkCap => framesPerChunk;

  /// Forward file, then the reversed chunks played back to front.
  int get boomerangPieces => chunks + 1;
}

ReverseChunkPlan planReverseChunks({
  required int frameCount,
  required int width,
  required int height,
  required int fps,
  int maxBytes = 512 * 1024 * 1024,
  int maxSeconds = 2,
}) {
  if (frameCount < 0 || width <= 0 || height <= 0 || fps <= 0) {
    throw ArgumentError('Reverse chunk inputs must be positive.');
  }
  final bytesPerFrame = width * height * 1.5;
  var byMemory = (maxBytes / bytesPerFrame).floor();
  if (byMemory < 1) byMemory = 1;
  final byTime = fps * maxSeconds;
  var frames = byMemory < byTime ? byMemory : byTime;
  if (frames < 1) frames = 1;
  if (frameCount == 0) {
    return ReverseChunkPlan(
      chunks: 0,
      framesPerChunk: frames,
      width: width,
      height: height,
      fps: fps,
    );
  }
  final chunks = (frameCount + frames - 1) ~/ frames;
  return ReverseChunkPlan(
    chunks: chunks,
    framesPerChunk: frames,
    width: width,
    height: height,
    fps: fps,
  );
}

/// Shell steps: cut, reverse each piece, concat from last to first.
List<String> reverseChunkCommands({
  required String inputPath,
  required String outputPath,
  required ReverseChunkPlan plan,
}) {
  if (plan.chunks == 0) return const [];
  final commands = <String>[];
  for (var i = 0; i < plan.chunks; i++) {
    final start = (i * plan.framesPerChunk) / plan.fps;
    commands.add(
      'ffmpeg -y -ss ${_seconds(start)} -i $inputPath -frames:v ${plan.framesPerChunk} -an $outputPath.part$i.mp4',
    );
    commands.add(
      'ffmpeg -y -i $outputPath.part$i.mp4 -vf reverse -an $outputPath.rev$i.mp4',
    );
  }
  final list = [
    for (var i = plan.chunks - 1; i >= 0; i--) "file '$outputPath.rev$i.mp4'",
  ].join('\\n');
  commands.add(
    'printf "$list" > $outputPath.concat.txt && ffmpeg -y -f concat -safe 0 -i $outputPath.concat.txt -c copy $outputPath',
  );
  return commands;
}

String _seconds(double value) {
  final rounded = (value * 1000).round() / 1000;
  if ((rounded - rounded.round()).abs() < 1e-9) return rounded.round().toString();
  return rounded.toString();
}
