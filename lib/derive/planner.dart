import 'sampling.dart';

/// A probed source. Frame rate is the counted or average rate, not an OEM label.
class ClipProbe {
  const ClipProbe({
    required this.frameRate,
    this.nominalFrameRate,
    this.duration = Duration.zero,
    this.frameCount,
    this.width,
    this.height,
    this.rotation = 0,
    this.pixFmt,
    this.colorTransfer,
    this.colorPrimaries,
    this.colorSpace,
    this.dolbyVision = false,
    this.photosSlowMotion = false,
    this.variableFrameRate = false,
  });

  /// `avg_frame_rate`, rounded. This is what the planner derives from.
  final int frameRate;

  /// `r_frame_rate`, rounded. Differs from [frameRate] on many VFR files.
  final int? nominalFrameRate;
  final Duration duration;
  final int? frameCount;
  final int? width;
  final int? height;
  final int rotation;
  final String? pixFmt;
  final String? colorTransfer;
  final String? colorPrimaries;
  final String? colorSpace;
  final bool dolbyVision;

  /// The Photos asset was flagged slo-mo. The ramp itself is ignored.
  final bool photosSlowMotion;
  final bool variableFrameRate;

  bool get isVariable {
    if (variableFrameRate) return true;
    final nominal = nominalFrameRate;
    if (nominal == null) return false;
    return (nominal - frameRate).abs() > 1;
  }

  bool get isHdr {
    final transfer = (colorTransfer ?? '').toLowerCase();
    return dolbyVision ||
        transfer.contains('arib-std-b67') ||
        transfer.contains('smpte2084') ||
        (pixFmt ?? '').contains('10');
  }

  int get resolvedFrameCount {
    final counted = frameCount;
    if (counted != null && counted > 0) return counted;
    if (duration <= Duration.zero || frameRate <= 0) return 0;
    return (duration.inMicroseconds * frameRate / 1000000).round();
  }

  double get seconds => duration.inMicroseconds / 1000000;
}

enum FpsTier { full, high, standard, low, other }

class FpsTierInfo {
  const FpsTierInfo({
    required this.tier,
    required this.tag,
    required this.slowMotionByDefault,
    required this.smoothAvailable,
    this.note,
    this.warning,
  });

  final FpsTier tier;
  final String tag;
  final bool slowMotionByDefault;
  final bool smoothAvailable;
  final String? note;
  final String? warning;
}

FpsTierInfo assessFrameRate(int frameRate) {
  if (frameRate <= 0) {
    throw ArgumentError.value(frameRate, 'frameRate', 'must be positive');
  }
  if (frameRate >= 200) {
    return FpsTierInfo(
      tier: FpsTier.full,
      tag: '$frameRate fps',
      slowMotionByDefault: true,
      smoothAvailable: false,
    );
  }
  if (frameRate >= 100) {
    return FpsTierInfo(
      tier: FpsTier.high,
      tag: '120 fps',
      note: 'Slow motion is ${formatTimes(frameRate / 30)}×.',
      slowMotionByDefault: true,
      smoothAvailable: false,
    );
  }
  if (frameRate >= 50 && frameRate <= 60) {
    return FpsTierInfo(
      tier: FpsTier.standard,
      tag: '$frameRate fps',
      note: 'Slow motion will be only ${formatTimes(frameRate / 30)}×.',
      warning: 'Slow motion will be only ${formatTimes(frameRate / 30)}×.',
      slowMotionByDefault: true,
      smoothAvailable: true,
    );
  }
  if (frameRate <= 30) {
    return const FpsTierInfo(
      tier: FpsTier.low,
      tag: 'Low fps',
      note: 'Slow motion is off unless smooth mode is on.',
      warning: 'This clip is 30 fps or less. Slow motion stays off unless you turn on smooth mode.',
      slowMotionByDefault: false,
      smoothAvailable: true,
    );
  }
  return FpsTierInfo(
    tier: FpsTier.other,
    tag: '$frameRate fps',
    note: 'Slow motion is ${formatTimes(frameRate / 30)}×.',
    slowMotionByDefault: true,
    smoothAvailable: frameRate < 120,
  );
}

/// Shown on Pick. Photos ramps and trims are never applied.
const photosRampNotice =
    'Photos slo-mo ramps and trims are ignored. FrameFlow uses the original file.';

/// Reject a slo-mo asset whose original file did not keep the high frame rate.
String? slowMotionImportError(ClipProbe probe) {
  if (probe.photosSlowMotion && probe.frameRate < 100) {
    return 'This Photos slo-mo clip probed at ${probe.frameRate} fps, under 100. '
        'The original high-frame-rate frames were not in the file, so nothing was derived.';
  }
  return null;
}

/// About 15×, but never shorter than 2 seconds when the source is longer than that.
double automaticTimeLapseSpeed(Duration duration) {
  if (duration <= Duration.zero) return 15;
  final seconds = duration.inMicroseconds / 1000000;
  if (seconds <= 2) return 2;
  final toFillTwoSeconds = seconds / 2;
  if (toFillTwoSeconds >= 15) return 15;
  return toFillTwoSeconds;
}

class VersionPlan {
  const VersionPlan({
    required this.mode,
    required this.enabled,
    this.plan,
    this.skipReason,
    this.warning,
  });

  final DeriveMode mode;
  final bool enabled;
  final SamplingPlan? plan;
  final String? skipReason;
  final String? warning;

  /// Output length from the probed frame count. Null when the version is off.
  double? outputSeconds(ClipProbe clip) {
    final sampling = plan;
    if (!enabled || sampling == null) return null;
    return sampling.outputDurationSeconds(clip.resolvedFrameCount);
  }
}

class DerivePlanner {
  const DerivePlanner({
    this.smoothSlowMotion = false,
    this.allowLongSmooth = false,
    this.timeLapseFactor,
    this.anamorphicCrop = false,
  });

  final bool smoothSlowMotion;

  /// Smooth mode on a clip longer than 5 seconds needs an explicit allow.
  final bool allowLongSmooth;
  final int? timeLapseFactor;
  final bool anamorphicCrop;

  FpsTierInfo assess(ClipProbe clip) => assessFrameRate(clip.frameRate);

  List<VersionPlan> planClip(ClipProbe clip) {
    return [for (final mode in allDeriveModes) planMode(mode, clip)];
  }

  VersionPlan planMode(DeriveMode mode, ClipProbe clip) {
    final tier = assess(clip);
    if (mode == DeriveMode.slowMotion &&
        !tier.slowMotionByDefault &&
        !smoothSlowMotion) {
      return VersionPlan(
        mode: mode,
        enabled: false,
        skipReason: tier.note ?? 'Slow motion is off for this clip.',
        warning: tier.warning,
      );
    }
    var smooth = mode == DeriveMode.slowMotion &&
        smoothSlowMotion &&
        tier.smoothAvailable &&
        clip.frameRate < 120;
    String? warning = tier.warning;
    if (smooth && clip.seconds > 5 && !allowLongSmooth) {
      smooth = false;
      warning =
          'Smooth slow motion is limited to clips of 5 seconds or less. This one stays at the frame rate it has.';
      if (!tier.slowMotionByDefault) {
        return VersionPlan(
          mode: mode,
          enabled: false,
          skipReason: warning,
          warning: warning,
        );
      }
    }
    if (clip.seconds > 60 && clip.frameRate >= 200) {
      warning = 'This clip is longer than 60 seconds at ${clip.frameRate} fps. Encoding will take a while.';
    }
    final factor =
        timeLapseFactor ?? automaticTimeLapseSpeed(clip.duration).round().clamp(2, 15);
    final outputFps = mode == DeriveMode.slowMotion && !smooth && clip.frameRate < 30
        ? clip.frameRate
        : null;
    final sampling = planDerivation(
      mode: mode,
      sourceFps: clip.frameRate,
      outputFps: outputFps,
      timeLapseFactor: factor,
      interpolate: smooth,
      interpolatedFps: smooth ? 120 : null,
    );
    if (smooth) {
      warning = '${warning ?? ''} Smooth mode will interpolate frames.'.trim();
    }
    return VersionPlan(
      mode: mode,
      enabled: true,
      plan: sampling,
      warning: warning,
    );
  }
}

/// Rough output size. Slow motion dominates because it is much longer.
int estimateOutputBytes(ClipProbe clip, {int bitrateBitsPerSecond = 20000000}) {
  final planner = const DerivePlanner();
  var seconds = 0.0;
  for (final version in planner.planClip(clip)) {
    seconds += version.outputSeconds(clip) ?? 0;
  }
  if (seconds <= 0) {
    seconds = clip.seconds * 4;
  }
  return (bitrateBitsPerSecond / 8 * seconds).ceil();
}

/// Constant-rate conversion prepended when the probe says the file is VFR.
const vfrNormalizeFilter = 'fps=fps=source_fps:round=near';

String vfrNotice(ClipProbe clip) {
  if (!clip.isVariable) return '';
  return 'Variable frame rate (${clip.nominalFrameRate ?? '?'} nominal, '
      '${clip.frameRate} average). Slow motion and time-lapse use frame indexes. '
      'Normal and cinematic use fps=. Output is constant frame rate.';
}
