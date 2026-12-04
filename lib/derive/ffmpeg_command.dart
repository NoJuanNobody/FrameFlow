import 'effects.dart';
import 'sampling.dart';

/// ffmpeg arguments that implement a [SamplingPlan].
///
/// The list does not include the `ffmpeg` binary. That is the shape
/// `FFmpegKit.executeWithArguments` expects. The app ships the LGPL
/// `ffmpeg_kit_flutter_new_full` build, so these arguments never select
/// `libx264`. A desktop-only GPL encoder can be passed as [videoEncoder]
/// for the local demo script.
class FfmpegCommand {
  const FfmpegCommand({
    required this.inputPath,
    required this.outputPath,
    required this.plan,
    this.effects = const [],
    this.effectContext = const EffectContext(outputFps: 30),
    this.videoEncoder = 'h264_videotoolbox',
    this.hevcEncoder = 'hevc_videotoolbox',
    this.toneMap = false,
    this.hdrHevc = false,
    this.bitrate = '20M',
  });

  final String inputPath;
  final String outputPath;
  final SamplingPlan plan;

  /// Optional effects for the extra `*_fx` file. Empty keeps the plain version.
  final List<EffectSpec> effects;

  /// Output rate and duration the time effects scale against.
  final EffectContext effectContext;

  /// Hardware encoder. Never `libx264` in the app. Desktop demo may override.
  final String videoEncoder;

  /// HDR encoder. iOS uses VideoToolbox. Android uses MediaCodec.
  final String hevcEncoder;

  /// SDR tone-map (zscale + hable) in front of the version filter.
  final bool toneMap;

  /// iOS HLG 10-bit HEVC path. Ignored when [toneMap] is set or effects are on.
  final bool hdrHevc;

  final String bitrate;

  static const sdrToneMap =
      'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable,zscale=t=bt709:m=bt709:r=tv,format=yuv420p';

  /// Index-based timestamps for slow motion and time-lapse (review fix C2).
  /// Normal and cinematic use `fps=`, which follows presentation time.
  String get versionFilter {
    switch (plan.mode) {
      case DeriveMode.slowMotion:
        if (plan.interpolate && plan.interpolatedFps != null) {
          return 'minterpolate=fps=${plan.interpolatedFps}:mi_mode=mci,setpts=N/(${plan.outputFps}*TB)';
        }
        return 'setpts=N/(${plan.outputFps}*TB)';
      case DeriveMode.normal:
        return 'fps=${plan.outputFps}';
      case DeriveMode.timeLapse:
        return "select='not(mod(n\\,${plan.stride}))',setpts=N/(${plan.outputFps}*TB)";
      case DeriveMode.cinematic:
        final blend = shutterBlendFrames(plan.sourceFps);
        final blur = blend >= 2 ? 'tmix=frames=$blend,' : '';
        return '${blur}fps=${plan.outputFps}';
    }
  }

  bool get _keepSourceAudio =>
      plan.mode == DeriveMode.normal && !compiledEffects.muteAudio;

  CompiledEffects get compiledEffects => compileEffects(effects, effectContext);

  /// Version filter, then time, lens, and light.
  String get videoFilter {
    final body = composeVideoFilter(versionFilter, compiledEffects);
    if (!toneMap) return body;
    if (compiledEffects.graph) {
      return body.replaceFirst('[0:v]', '[0:v]$sdrToneMap[tm];[tm]');
    }
    return '$sdrToneMap,$body';
  }

  bool get _useHdr =>
      hdrHevc && !toneMap && effects.every((effect) => !effect.enabled);

  List<String> get arguments {
    final compiled = compiledEffects;
    final args = <String>[
      '-hide_banner',
      '-y',
      '-i',
      inputPath,
      '-fps_mode',
      'cfr',
    ];
    if (!_keepSourceAudio) {
      args.add('-an');
    }
    if (compiled.graph) {
      args.addAll(['-filter_complex', videoFilter, '-map', '[vout]']);
    } else {
      args.addAll(['-vf', videoFilter]);
    }
    final audio = compiled.audioFilter;
    if (_keepSourceAudio && audio != null) {
      args.addAll(['-af', audio]);
    }
    if (_keepSourceAudio) {
      args.addAll(['-c:a', 'aac', '-ar', '48000', '-b:a', '160k', '-shortest']);
    }
    if (_useHdr) {
      args.addAll([
        '-c:v',
        hevcEncoder,
        '-profile:v',
        'main10',
        '-pix_fmt',
        'p010le',
        '-color_primaries',
        'bt2020',
        '-color_trc',
        'arib-std-b67',
        '-colorspace',
        'bt2020nc',
        '-tag:v',
        'hvc1',
        '-b:v',
        bitrate,
      ]);
    } else {
      args.addAll([
        '-c:v',
        videoEncoder,
        '-b:v',
        bitrate,
        '-pix_fmt',
        'yuv420p',
      ]);
    }
    args.addAll(['-r', '${plan.outputFps}', '-movflags', '+faststart', outputPath]);
    return args;
  }

  String get shellCommand =>
      ['ffmpeg', ...arguments.map(quoteShellArg)].join(' ');

  FfmpegCommand copyWith({
    String? inputPath,
    String? outputPath,
    SamplingPlan? plan,
    List<EffectSpec>? effects,
    EffectContext? effectContext,
    String? videoEncoder,
    String? hevcEncoder,
    bool? toneMap,
    bool? hdrHevc,
    String? bitrate,
  }) {
    return FfmpegCommand(
      inputPath: inputPath ?? this.inputPath,
      outputPath: outputPath ?? this.outputPath,
      plan: plan ?? this.plan,
      effects: effects ?? this.effects,
      effectContext: effectContext ?? this.effectContext,
      videoEncoder: videoEncoder ?? this.videoEncoder,
      hevcEncoder: hevcEncoder ?? this.hevcEncoder,
      toneMap: toneMap ?? this.toneMap,
      hdrHevc: hdrHevc ?? this.hdrHevc,
      bitrate: bitrate ?? this.bitrate,
    );
  }
}

/// Reduced `source/output` for a `setpts=PTS*` expression. 240 and 30 become `8`.
String ptsFactor(int sourceFps, int outputFps) {
  final divisor = gcd(sourceFps, outputFps);
  final numerator = sourceFps ~/ divisor;
  final denominator = outputFps ~/ divisor;
  if (denominator == 1) return '$numerator';
  return '$numerator/$denominator';
}

int gcd(int a, int b) {
  var x = a.abs();
  var y = b.abs();
  while (y != 0) {
    final next = x % y;
    x = y;
    y = next;
  }
  return x == 0 ? 1 : x;
}

String quoteShellArg(String arg) {
  if (arg.isEmpty) return "''";
  if (RegExp(r'^[A-Za-z0-9_./:+\-]+$').hasMatch(arg)) return arg;
  return "'${arg.replaceAll("'", r"'\''")}'";
}

/// How many source frames to blend for a 180° shutter at 24 fps (1/48 s).
int shutterBlendFrames(int sourceFps) {
  if (sourceFps <= 0) return 1;
  final frames = roundedDiv(sourceFps, 48);
  return frames < 1 ? 1 : frames;
}

String derivedFileName(String inputPath, DeriveMode mode) {
  final name = inputPath.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  final stem = dot <= 0 ? '' : name.substring(0, dot);
  return '${stem.isEmpty ? 'master' : stem}.${mode.wireName}.mp4';
}

String joinPath(String directory, String fileName) {
  if (directory.isEmpty || directory == '.') return fileName;
  final separator = directory.contains('\\') && !directory.contains('/')
      ? '\\'
      : '/';
  var dir = directory;
  while (dir.length > 1 && (dir.endsWith('/') || dir.endsWith('\\'))) {
    dir = dir.substring(0, dir.length - 1);
  }
  return '$dir$separator$fileName';
}
