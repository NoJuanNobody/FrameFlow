/// Frame selection for one high-frame-rate master.
///
/// A master is a real-time file at the capture rate (240 fps plays in real
/// time and simply contains more frames). A derived file keeps every
/// [SamplingPlan.stride] frame and stamps the kept frames at [SamplingPlan.outputFps].
///
/// Speed relative to real time is `stride * outputFps / sourceFps`.
/// Slow motion is stride 1: every frame is kept and retimed. From 240 fps to
/// 30 fps that is 8× slower. Normal speed from 240 fps to 30 fps keeps every
/// 8th frame.
library;

/// One deliverable derived from a master recording.
enum DeriveMode {
  slowMotion('slow', 'Slow motion'),
  normal('normal', 'Normal'),
  timeLapse('timelapse', 'Time-lapse'),
  cinematic('cinematic', 'Cinematic');

  const DeriveMode(this.wireName, this.title);

  /// Filename and CLI token, such as `slow` or `timelapse`.
  final String wireName;

  /// Short label for the mode settings.
  final String title;
}

/// Product order: slow motion, normal, time-lapse, cinematic.
const allDeriveModes = <DeriveMode>[
  DeriveMode.slowMotion,
  DeriveMode.normal,
  DeriveMode.timeLapse,
  DeriveMode.cinematic,
];

/// Parses a CLI or settings token into a mode.
DeriveMode deriveModeFromName(String raw) {
  switch (raw.trim().toLowerCase().replaceAll('_', '-')) {
    case 'normal':
      return DeriveMode.normal;
    case 'slow':
    case 'slowmo':
    case 'slow-mo':
    case 'slow-motion':
    case 'slowmotion':
      return DeriveMode.slowMotion;
    case 'timelapse':
    case 'time-lapse':
    case 'lapse':
      return DeriveMode.timeLapse;
    case 'cinematic':
    case 'cine':
      return DeriveMode.cinematic;
    default:
      throw ArgumentError('Unknown derive mode "$raw".');
  }
}

/// Which source frames survive, and how fast the result plays.
class SamplingPlan {
  const SamplingPlan({
    required this.mode,
    required this.sourceFps,
    required this.outputFps,
    required this.stride,
    this.timeLapseFactor,
    this.interpolate = false,
    this.interpolatedFps,
  });

  final DeriveMode mode;
  final int sourceFps;
  final int outputFps;

  /// Source frames between kept frames. 1 keeps every frame.
  final int stride;

  /// Set only for [DeriveMode.timeLapse].
  final int? timeLapseFactor;

  /// When true on [DeriveMode.slowMotion], ffmpeg synthesizes intermediate
  /// frames with `minterpolate` up to [interpolatedFps] before retiming.
  final bool interpolate;

  /// Target frame rate for `minterpolate` before slowing down to [outputFps].
  final int? interpolatedFps;

  /// Effective frame rate feeding the retimer (interpolated rate when smooth).
  int get effectiveSourceFps =>
      interpolate && interpolatedFps != null ? interpolatedFps! : sourceFps;

  /// Playback speed relative to real time. 1 is real time, 8 is 8× fast.
  double get nominalSpeed => stride * outputFps / effectiveSourceFps;

  /// True when integer stride lands on the speed this mode asked for.
  bool get isExact {
    final produced = stride * outputFps;
    return switch (mode) {
      DeriveMode.slowMotion => stride == 1,
      DeriveMode.timeLapse => produced == timeLapseFactor! * sourceFps,
      DeriveMode.normal || DeriveMode.cinematic => produced == sourceFps,
    };
  }

  String get selectionLabel => stride == 1
      ? 'Keeps every frame'
      : 'Keeps every ${ordinal(stride)} frame';

  String get timingLabel {
    final rate = '$outputFps fps';
    final speed = nominalSpeed;
    if ((speed - 1).abs() < 1e-9) {
      return 'Real time · $rate';
    }
    if (speed < 1) {
      final slower = effectiveSourceFps / (stride * outputFps);
      return '${formatTimes(slower)}× slower · $rate';
    }
    return '${formatTimes(speed)}× faster · $rate';
  }

  int keptFrameCount(int sourceFrameCount) {
    if (sourceFrameCount < 0) {
      throw ArgumentError.value(
        sourceFrameCount,
        'sourceFrameCount',
        'must be >= 0',
      );
    }
    if (stride < 1) {
      throw StateError('stride must be positive');
    }
    if (sourceFrameCount == 0) return 0;
    return 1 + (sourceFrameCount - 1) ~/ stride;
  }

  /// Frame indexes kept from a master of [sourceFrameCount] frames.
  ///
  /// Index 0 is always kept. The next kept index is [stride] later.
  List<int> keptFrameIndices(int sourceFrameCount) {
    final count = keptFrameCount(sourceFrameCount);
    return [for (var i = 0; i < count; i++) i * stride];
  }

  /// Duration of the derived file if each kept frame is shown at [outputFps].
  double outputDurationSeconds(int sourceFrameCount) {
    if (interpolate && interpolatedFps != null && sourceFps > 0) {
      final synthesized = (sourceFrameCount * interpolatedFps! / sourceFps).round();
      return synthesized / outputFps;
    }
    return keptFrameCount(sourceFrameCount) / outputFps;
  }
}

/// Builds the plan for [mode].
///
/// [outputFps] defaults to 30, or 24 for cinematic. [timeLapseFactor] is how
/// many times faster than real time a time-lapse should be. Other modes
/// ignore it.
SamplingPlan planDerivation({
  required DeriveMode mode,
  required int sourceFps,
  int? outputFps,
  int timeLapseFactor = 8,
  bool interpolate = false,
  int? interpolatedFps,
}) {
  if (sourceFps <= 0) {
    throw ArgumentError.value(sourceFps, 'sourceFps', 'must be positive');
  }
  if (mode == DeriveMode.timeLapse && timeLapseFactor < 2) {
    throw ArgumentError.value(
      timeLapseFactor,
      'timeLapseFactor',
      'must be at least 2',
    );
  }

  final resolvedOutput = switch (mode) {
    DeriveMode.cinematic => outputFps ?? 24,
    _ => outputFps ?? 30,
  };
  if (resolvedOutput <= 0) {
    throw ArgumentError.value(resolvedOutput, 'outputFps', 'must be positive');
  }
  final effectiveSource =
      interpolate && mode == DeriveMode.slowMotion
          ? (interpolatedFps ?? 120)
          : sourceFps;
  if (resolvedOutput > effectiveSource &&
      mode != DeriveMode.normal &&
      mode != DeriveMode.cinematic) {
    throw ArgumentError(
      'Output frame rate $resolvedOutput fps is higher than the '
      'source at $sourceFps fps. Slow motion will not invent frames '
      'unless smooth mode interpolates them.',
    );
  }

  final stride = switch (mode) {
    DeriveMode.slowMotion => 1,
    DeriveMode.timeLapse => roundedDiv(
      timeLapseFactor * sourceFps,
      resolvedOutput,
    ),
    DeriveMode.normal ||
    DeriveMode.cinematic => roundedDiv(sourceFps, resolvedOutput),
  };

  return SamplingPlan(
    mode: mode,
    sourceFps: sourceFps,
    outputFps: resolvedOutput,
    stride: stride < 1 ? 1 : stride,
    timeLapseFactor: mode == DeriveMode.timeLapse ? timeLapseFactor : null,
    interpolate: interpolate && mode == DeriveMode.slowMotion,
    interpolatedFps: interpolate && mode == DeriveMode.slowMotion
        ? effectiveSource
        : null,
  );
}

/// `round(numerator / denominator)` for positive integers.
int roundedDiv(int numerator, int denominator) {
  if (denominator <= 0) {
    throw ArgumentError.value(denominator, 'denominator', 'must be positive');
  }
  return (numerator + denominator ~/ 2) ~/ denominator;
}

/// English ordinal: 1st, 2nd, 3rd, 8th, 11th.
String ordinal(int number) {
  if (number <= 0) {
    throw ArgumentError.value(number, 'number', 'must be positive');
  }
  final mod100 = number % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${number}th';
  return switch (number % 10) {
    1 => '${number}st',
    2 => '${number}nd',
    3 => '${number}rd',
    _ => '${number}th',
  };
}

/// 8 stays "8". 1.2 stays "1.2". Other values use two decimals.
String formatTimes(double value) {
  if ((value - value.round()).abs() < 1e-9) return value.round().toString();
  final tenths = (value * 10).round() / 10;
  if ((value - tenths).abs() < 1e-9) {
    final text = tenths.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }
  return value.toStringAsFixed(2);
}
