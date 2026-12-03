import 'dart:convert';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:photo_manager/photo_manager.dart';

import '../derive/derive_cli.dart';
import '../derive/planner.dart';
import '../export/kit_ffmpeg_runner.dart';
import 'clips.dart';

/// What the pick screen asks the photo library for.
abstract class PhotosSource {
  const PhotosSource();

  /// Original file only. Never the Photos-transcoded playback file.
  Future<LibraryClip?> pickOriginal({void Function(double)? onProgress});
}

class PluginPhotosSource implements PhotosSource {
  const PluginPhotosSource();

  @override
  Future<LibraryClip?> pickOriginal({void Function(double)? onProgress}) async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.hasAccess) {
      throw StateError('Photo library access was denied.');
    }
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      hasAll: true,
    );
    if (albums.isEmpty) return null;
    final assets = await albums.first.getAssetListPaged(page: 0, size: 30);
    if (assets.isEmpty) return null;
    final asset = assets.first;
    
    // Report iCloud download progress when a callback is provided
    PMProgressHandler? progressHandler;
    if (onProgress != null) {
      progressHandler = PMProgressHandler();
      progressHandler.stream.listen((state) {
        onProgress(state.progress);
      });
    }
    
    final file = await asset.loadFile(
      isOrigin: true,
      progressHandler: progressHandler,
    );
    if (file == null) return null;
    final slow = _looksSlowMotion(asset);
    final probe = await probeMediaFile(file.path, photosSlowMotion: slow);
    return LibraryClip(
      id: asset.id,
      duration: asset.videoDuration,
      frameRate: probe.frameRate,
      path: file.path,
      width: probe.width ?? asset.width,
      height: probe.height ?? asset.height,
      photosSlowMotion: slow,
      label: asset.title ?? '',
      probe: probe,
    );
  }
}

bool _looksSlowMotion(AssetEntity asset) {
  final title = (asset.title ?? '').toLowerCase();
  return title.contains('slow') || asset.subtype != 0;
}

/// Opens the system photo library. The FrameFlow album is where saves land.
Future<void> openPhotoAlbum() => Gal.open();

/// ffprobe JSON → [ClipProbe].
ClipProbe clipProbeFromFfprobe(
  Map<String, Object?> json, {
  bool photosSlowMotion = false,
}) {
  final streams = json['streams'];
  Map<String, Object?>? video;
  if (streams is List) {
    for (final item in streams) {
      if (item is Map && item['codec_type'] == 'video') {
        video = Map<String, Object?>.from(item);
        break;
      }
    }
  }
  video ??= const {};
  final avgRaw = _rate(video['avg_frame_rate']);
  final avg = avgRaw == null || avgRaw == '0/0'
      ? parseFrameRate(_rate(video['r_frame_rate']) ?? '30/1')
      : parseFrameRate(avgRaw);
  int? nominal;
  final rawNominal = _rate(video['r_frame_rate']);
  if (rawNominal != null && rawNominal != '0/0') {
    try {
      nominal = parseFrameRate(rawNominal);
    } on FormatException {
      nominal = null;
    }
  }
  final counted = int.tryParse('${video['nb_frames'] ?? video['nb_read_frames'] ?? ''}');
  final format = json['format'] is Map
      ? Map<String, Object?>.from(json['format'] as Map)
      : const <String, Object?>{};
  final seconds = double.tryParse('${format['duration'] ?? ''}') ?? 0;
  final tags = video['tags'] is Map
      ? Map<String, Object?>.from(video['tags'] as Map)
      : const <String, Object?>{};
  final side = video['side_data_list'];
  var dolby = false;
  if (side is List) {
    for (final item in side) {
      if ('$item'.toLowerCase().contains('dolby') || '$item'.toLowerCase().contains('dovi')) {
        dolby = true;
      }
    }
  }
  return ClipProbe(
    frameRate: avg,
    nominalFrameRate: nominal,
    duration: Duration(microseconds: (seconds * 1000000).round()),
    frameCount: counted != null && counted > 0 ? counted : null,
    width: _int(video['width']),
    height: _int(video['height']),
    rotation: int.tryParse('${tags['rotate'] ?? 0}') ?? 0,
    pixFmt: video['pix_fmt'] as String?,
    colorTransfer: video['color_transfer'] as String?,
    colorPrimaries: video['color_primaries'] as String?,
    colorSpace: video['color_space'] as String?,
    dolbyVision: dolby,
    photosSlowMotion: photosSlowMotion,
    variableFrameRate: nominal != null && (nominal - avg).abs() > 1,
  );
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse('$value');
}

String? _rate(Object? value) {
  final text = '$value'.trim();
  if (text.isEmpty || text == 'null') return null;
  return text;
}

/// Runs ffprobe when it is installed.
Future<ClipProbe> probeMediaFile(String path, {bool photosSlowMotion = false}) async {
  if (Platform.isIOS || Platform.isAndroid) {
    final raw = await probeWithKit(path);
    final decoded = jsonDecode(raw);
    return clipProbeFromFfprobe(
      Map<String, Object?>.from(decoded as Map),
      photosSlowMotion: photosSlowMotion,
    );
  }
  final result = await Process.run('ffprobe', [
    '-v',
    'error',
    '-count_frames',
    '-select_streams',
    'v:0',
    '-show_entries',
    'stream=avg_frame_rate,r_frame_rate,nb_read_frames,width,height,pix_fmt,color_transfer,color_primaries,color_space:format=duration',
    '-of',
    'json',
    path,
  ]);
  if (result.exitCode != 0) {
    throw ProcessException('ffprobe', [path], '${result.stderr}'.trim(), result.exitCode);
  }
  final decoded = jsonDecode('${result.stdout}');
  return clipProbeFromFfprobe(
    Map<String, Object?>.from(decoded as Map),
    photosSlowMotion: photosSlowMotion,
  );
}
