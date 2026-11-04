import 'dart:io';

import 'ffmpeg_command.dart';
import 'sampling.dart';

/// Usage error, or help text with [exitCode] 0.
class CliException implements Exception {
  CliException(this.message, {required this.exitCode});

  final String message;
  final int exitCode;

  @override
  String toString() => message;
}

/// Options for [runDerive].
class CliConfig {
  const CliConfig({
    required this.inputPath,
    required this.modes,
    required this.outputDirectory,
    required this.dryRun,
    required this.timeLapseFactor,
    this.sourceFps,
  });

  static const usage = '''
Derive slow motion, normal speed, time-lapse, and cinematic cuts from one high-frame-rate master.

Usage:
  tools/derive.sh <input> [options]
  dart run bin/derive.dart <input> [options]

Options:
  --fps <n>       Master frame rate. Probed with ffprobe when omitted.
  --mode <list>   all (default), or a comma-separated list:
                  slow, normal, timelapse, cinematic
  --lapse <n>     Time-lapse factor. Default 8. Must be at least 2.
  --out <dir>     Output directory. Default build/derived.
  --dry-run       Print the ffmpeg commands and do not encode.
  -h, --help      Show this help.
''';

  final String inputPath;
  final List<DeriveMode> modes;
  final String outputDirectory;
  final bool dryRun;
  final int timeLapseFactor;
  final int? sourceFps;

  static CliConfig parse(List<String> args) {
    String? input;
    int? fps;
    var outDir = 'build/derived';
    var dryRun = false;
    var lapse = 8;
    var useAll = false;
    final selected = <DeriveMode>[];

    for (var i = 0; i < args.length; i++) {
      final arg = args[i];

      String readValue() {
        if (i + 1 >= args.length) {
          throw CliException('Missing value for $arg.\n\n$usage', exitCode: 64);
        }
        return args[++i];
      }

      if (arg == '-h' || arg == '--help') {
        throw CliException(usage, exitCode: 0);
      } else if (arg == '--dry-run') {
        dryRun = true;
      } else if (arg == '--fps') {
        final raw = readValue();
        final value = int.tryParse(raw);
        if (value == null) {
          throw CliException(
            'Expected an integer after --fps.\n\n$usage',
            exitCode: 64,
          );
        }
        fps = value;
      } else if (arg == '--out') {
        outDir = readValue();
      } else if (arg == '--lapse' || arg == '--factor') {
        final raw = readValue();
        final value = int.tryParse(raw);
        if (value == null) {
          throw CliException(
            'Expected an integer after $arg.\n\n$usage',
            exitCode: 64,
          );
        }
        lapse = value;
      } else if (arg == '--mode') {
        for (final part in readValue().split(',')) {
          final token = part.trim();
          if (token.isEmpty) continue;
          if (token.toLowerCase() == 'all') {
            useAll = true;
            continue;
          }
          try {
            final mode = deriveModeFromName(token);
            if (!selected.contains(mode)) selected.add(mode);
          } on ArgumentError {
            throw CliException(
              'Unknown mode "$token".\n\n$usage',
              exitCode: 64,
            );
          }
        }
      } else if (arg.startsWith('-')) {
        throw CliException('Unknown option $arg.\n\n$usage', exitCode: 64);
      } else if (input != null) {
        throw CliException(
          'Unexpected argument "$arg".\n\n$usage',
          exitCode: 64,
        );
      } else {
        input = arg;
      }
    }

    if (input == null) {
      throw CliException('Missing input file.\n\n$usage', exitCode: 64);
    }
    if (fps != null && fps <= 0) {
      throw CliException('--fps must be positive.', exitCode: 64);
    }
    if (lapse < 2) {
      throw CliException('--lapse must be at least 2.', exitCode: 64);
    }

    return CliConfig(
      inputPath: input,
      modes: useAll || selected.isEmpty ? [...allDeriveModes] : selected,
      outputDirectory: outDir,
      dryRun: dryRun,
      timeLapseFactor: lapse,
      sourceFps: fps,
    );
  }
}

/// Reads ffprobe's `avg_frame_rate`, either `240/1` or a decimal.
int parseFrameRate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Empty frame rate.');
  }
  if (trimmed.contains('/')) {
    final parts = trimmed.split('/');
    if (parts.length != 2) {
      throw FormatException('Expected num/den frame rate, got "$raw".');
    }
    final numerator = int.parse(parts[0].trim());
    final denominator = int.parse(parts[1].trim());
    if (denominator <= 0 || numerator <= 0) {
      throw FormatException('Frame rate must be positive, got "$raw".');
    }
    final rounded = (numerator + denominator ~/ 2) ~/ denominator;
    if (rounded <= 0) {
      throw FormatException('Frame rate rounded to zero, got "$raw".');
    }
    return rounded;
  }
  final asDouble = double.parse(trimmed);
  if (asDouble <= 0 || asDouble.isNaN) {
    throw FormatException('Frame rate must be positive, got "$raw".');
  }
  final rounded = asDouble.round();
  if (rounded <= 0) {
    throw FormatException('Frame rate rounded to zero, got "$raw".');
  }
  return rounded;
}

/// Encodes [config] with desktop ffmpeg, or prints the commands when dry-run.
Future<int> runDerive(
  CliConfig config, {
  Future<int> Function(String inputPath)? probeFps,
  Future<ProcessResult> Function(List<String> args)? runFfmpeg,
  void Function(String line)? log,
}) async {
  final write = log ?? stdout.writeln;
  final sourceFps =
      config.sourceFps ?? await (probeFps ?? probeSourceFps)(config.inputPath);
  write('Master frame rate: $sourceFps fps');

  if (!config.dryRun) {
    Directory(config.outputDirectory).createSync(recursive: true);
  }

  for (final mode in config.modes) {
    final plan = planDerivation(
      mode: mode,
      sourceFps: sourceFps,
      timeLapseFactor: config.timeLapseFactor,
    );
    final output = joinPath(
      config.outputDirectory,
      derivedFileName(config.inputPath, mode),
    );
    final command = FfmpegCommand(
      inputPath: config.inputPath,
      outputPath: output,
      plan: plan,
    );
    write('${plan.mode.title}: ${plan.selectionLabel}; ${plan.timingLabel}');
    write(command.shellCommand);
    if (config.dryRun) continue;

    final result = await (runFfmpeg ?? _runFfmpeg)(command.arguments);
    final stderrText = '${result.stderr}';
    if (stderrText.isNotEmpty) stderr.write(stderrText);
    if (result.exitCode != 0) return result.exitCode;
  }
  return 0;
}

Future<int> probeSourceFps(String inputPath) async {
  final result = await Process.run('ffprobe', [
    '-v',
    'error',
    '-select_streams',
    'v:0',
    '-show_entries',
    'stream=avg_frame_rate',
    '-of',
    'default=noprint_wrappers=1:nokey=1',
    inputPath,
  ]);
  if (result.exitCode != 0) {
    throw CliException(
      'ffprobe failed (${result.exitCode}). Pass --fps.\n${result.stderr}',
      exitCode: 1,
    );
  }
  final text = '${result.stdout}'.trim();
  try {
    return parseFrameRate(text.split('\n').first);
  } on FormatException catch (error) {
    throw CliException(
      'Could not read a frame rate from ffprobe ("$text"). Pass --fps. $error',
      exitCode: 1,
    );
  }
}

Future<ProcessResult> _runFfmpeg(List<String> args) {
  return Process.run('ffmpeg', args);
}
