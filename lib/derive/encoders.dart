import 'dart:io';

import 'ffmpeg_command.dart';

/// Where a command will run. Phones use a hardware encoder. Desktop keeps
/// whatever the caller already chose, which is how the CLI demo stays stable.
enum EncodePlatform { ios, android, other }

EncodePlatform currentEncodePlatform() {
  if (Platform.isIOS) return EncodePlatform.ios;
  if (Platform.isAndroid) return EncodePlatform.android;
  return EncodePlatform.other;
}

class PhoneEncoders {
  const PhoneEncoders({
    required this.h264,
    required this.hevc,
    required this.fallback,
  });

  final String h264;
  final String hevc;

  /// Built into FFmpeg's LGPL core. libopenh264 is BSD, so it would be
  /// allowed, but this kit does not bundle it.
  final String fallback;
}

const iosEncoders = PhoneEncoders(
  h264: 'h264_videotoolbox',
  hevc: 'hevc_videotoolbox',
  fallback: 'mpeg4',
);

const androidEncoders = PhoneEncoders(
  h264: 'h264_mediacodec',
  hevc: 'hevc_mediacodec',
  fallback: 'mpeg4',
);

PhoneEncoders encodersFor(EncodePlatform platform) {
  return switch (platform) {
    EncodePlatform.ios => iosEncoders,
    EncodePlatform.android => androidEncoders,
    EncodePlatform.other => iosEncoders,
  };
}

/// GPL codecs that must never be selected. `ffmpeg_kit_flutter_new` (no
/// suffix) ships these. `ffmpeg_kit_flutter_new_full` does not.
bool isGplEncoder(String encoder) {
  final name = encoder.toLowerCase();
  return name == 'libx264' ||
      name == 'libx265' ||
      name == 'libxvid' ||
      name.contains('x264') ||
      name.contains('x265');
}

void rejectGplEncoder(String encoder) {
  if (isGplEncoder(encoder)) {
    throw ArgumentError('$encoder is GPL and FrameFlow does not ship it.');
  }
}

/// Hardware encoders fall back to mpeg4. mpeg4 stays mpeg4.
String fallbackEncoder(String encoder) {
  rejectGplEncoder(encoder);
  return 'mpeg4';
}

/// Swaps in the hardware encoder for [platform]. Desktop commands are unchanged.
FfmpegCommand commandForPlatform(FfmpegCommand command, EncodePlatform platform) {
  if (platform == EncodePlatform.other) return command;
  final encoders = encodersFor(platform);
  rejectGplEncoder(encoders.h264);
  rejectGplEncoder(encoders.hevc);
  return command.copyWith(videoEncoder: encoders.h264, hevcEncoder: encoders.hevc);
}

/// One retry after hardware encoding fails. Drops HDR, because mpeg4 is 8-bit.
FfmpegCommand fallbackCommand(FfmpegCommand command) {
  return command.copyWith(
    videoEncoder: fallbackEncoder(command.videoEncoder),
    hdrHevc: false,
    bitrate: '8M',
  );
}

/// ffmpeg statistics report processed output time in milliseconds.
double progressFromTimeMs(int timeMs, Duration? expected) {
  final total = expected?.inMilliseconds ?? 0;
  if (timeMs <= 0 || total <= 0) return 0;
  final fraction = timeMs / total;
  if (fraction < 0) return 0;
  if (fraction > 0.99) return 0.99;
  return fraction;
}
