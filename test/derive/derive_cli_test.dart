import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/derive.dart';

void main() {
  test('parses frame rates from ffprobe', () {
    expect(parseFrameRate('240/1'), 240);
    expect(parseFrameRate('30000/1001'), 30);
    expect(parseFrameRate('29.97'), 30);
    expect(() => parseFrameRate('0/1'), throwsFormatException);
    expect(() => parseFrameRate(''), throwsFormatException);
  });

  test('parses modes, fps, and dry-run', () {
    final config = CliConfig.parse([
      '/tmp/in.mp4',
      '--fps',
      '240',
      '--dry-run',
      '--mode',
      'slow, normal',
      '--lapse',
      '4',
      '--out',
      'out',
    ]);

    expect(config.inputPath, '/tmp/in.mp4');
    expect(config.sourceFps, 240);
    expect(config.dryRun, isTrue);
    expect(config.timeLapseFactor, 4);
    expect(config.outputDirectory, 'out');
    expect(config.modes, [DeriveMode.slowMotion, DeriveMode.normal]);
  });

  test('defaults to every mode', () {
    final config = CliConfig.parse(['clip.mp4', '--fps', '120']);

    expect(config.modes, allDeriveModes);
    expect(config.dryRun, isFalse);
    expect(config.timeLapseFactor, 8);
  });

  test('rejects a missing input and an unknown mode', () {
    expect(
      () => CliConfig.parse(['--fps', '240']),
      throwsA(
        isA<CliException>().having((error) => error.exitCode, 'exit', 64),
      ),
    );
    expect(
      () => CliConfig.parse(['clip.mp4', '--mode', 'hyper']),
      throwsA(isA<CliException>()),
    );
    expect(
      () => CliConfig.parse(['--help']),
      throwsA(isA<CliException>().having((error) => error.exitCode, 'exit', 0)),
    );
  });

  test('dry-run prints the same commands the app would run', () async {
    final logs = <String>[];
    final code = await runDerive(
      CliConfig.parse(['/tmp/in.mp4', '--fps', '240', '--dry-run']),
      log: logs.add,
    );
    final text = logs.join('\n');

    expect(code, 0);
    expect(text, contains('Master frame rate: 240 fps'));
    expect(text, contains('setpts=N/(30*TB)'));
    expect(text, contains('fps=30'));
    expect(text, contains(r'not(mod(n\,64))'));
    expect(text, contains('tmix=frames=5,fps=24'));
    expect(text, isNot(contains('libx264')));
  });

  test('a failing ffmpeg run returns its exit code', () async {
    final directory = Directory.systemTemp.createTempSync('frameflow-cli');
    addTearDown(() => directory.deleteSync(recursive: true));

    final code = await runDerive(
      CliConfig.parse([
        '/tmp/in.mp4',
        '--fps',
        '240',
        '--mode',
        'slow',
        '--out',
        directory.path,
      ]),
      log: (_) {},
      runFfmpeg: (args) async {
        expect(args, contains('setpts=N/(30*TB)'));
        return ProcessResult(0, 9, '', 'encoder failed');
      },
    );

    expect(code, 9);
  });
}
