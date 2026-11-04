import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/reverse_chunks.dart';

void main() {
  test('chunks stay under the memory cap and two seconds', () {
    final plan = planReverseChunks(
      frameCount: 240,
      width: 1920,
      height: 1080,
      fps: 30,
    );
    final bytes = plan.width * plan.height * 1.5 * plan.framesPerChunk;
    expect(bytes, lessThan(512 * 1024 * 1024));
    expect(plan.framesPerChunk, lessThanOrEqualTo(60));
    expect(plan.chunks, greaterThan(1));
  });

  test('commands reverse each chunk and concat from last to first', () {
    final plan = planReverseChunks(
      frameCount: 90,
      width: 640,
      height: 360,
      fps: 30,
      maxSeconds: 1,
    );
    final commands = reverseChunkCommands(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      plan: plan,
    );
    expect(commands.where((line) => line.contains('-vf reverse')), hasLength(plan.chunks));
    final concat = commands.last;
    final first = concat.indexOf('rev0');
    final last = concat.indexOf('rev${plan.chunks - 1}');
    expect(last, lessThan(first));
  });
}
