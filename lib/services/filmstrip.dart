import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../derive/ffmpeg_command.dart';
import '../export/ffmpeg_runner.dart';

/// Extracts and caches evenly spaced JPEG filmstrip thumbnails for a video file.
///
/// Uses [FfmpegRunner.runArguments] with FFmpeg's built-in LGPL MJPEG encoder
/// (never `libx264`). Extracted frames are cached in memory and in a temporary
/// directory under [Directory.systemTemp] keyed by `(videoPath, count)` so
/// repeated timeline rebuilds do not re-run FFmpeg unnecessarily.
class FilmstripExtractor {
  FilmstripExtractor({
    FfmpegRunner? runner,
    this.cacheRoot,
    Future<double?> Function(String videoPath)? probeDuration,
  }) : _runner = runner ?? const ProcessFfmpegRunner(),
       _probeDuration = probeDuration ?? _defaultProbeDuration;

  final FfmpegRunner _runner;
  final Directory? cacheRoot;
  final Future<double?> Function(String videoPath) _probeDuration;

  final Map<String, List<String>> _cache = <String, List<String>>{};
  final Map<String, Future<List<String>>> _inFlight =
      <String, Future<List<String>>>{};

  /// Returns cached thumbnail paths synchronously if already extracted and
  /// still present on disk, or `null` on a cache miss.
  List<String>? peekCache(String videoPath, {int count = 8}) {
    final key = _memoryKey(videoPath, count);
    final cached = _cache[key];
    if (cached == null || cached.isEmpty) return null;
    if (_allFilesExist(cached)) return cached;
    _cache.remove(key);
    return null;
  }

  /// Extracts up to [count] evenly spaced JPEG thumbnails from [videoPath].
  ///
  /// Fails gracefully by returning an empty list if [videoPath] does not exist,
  /// [count] is less than 1, or FFmpeg fails.
  Future<List<String>> extract(
    String videoPath, {
    int count = 8,
    double? durationSeconds,
    int height = 96,
    int quality = 6,
  }) {
    if (videoPath.trim().isEmpty || count <= 0) {
      return Future<List<String>>.value(const <String>[]);
    }

    final memKey = _memoryKey(videoPath, count);
    final hit = peekCache(videoPath, count: count);
    if (hit != null) {
      return Future<List<String>>.value(hit);
    }

    final existing = _inFlight[memKey];
    if (existing != null) return existing;

    final future = _extractUncached(
      videoPath: videoPath,
      count: count,
      durationSeconds: durationSeconds,
      height: height,
      quality: quality,
      memKey: memKey,
    );
    _inFlight[memKey] = future;
    return future.whenComplete(() => _inFlight.remove(memKey));
  }

  /// Clears the in-memory cache. Optionally deletes cached files on disk.
  void clearCache({bool deleteFiles = false}) {
    _cache.clear();
    if (deleteFiles) {
      final root = _resolvedCacheRoot();
      if (root.existsSync()) {
        try {
          root.deleteSync(recursive: true);
        } catch (_) {
          // Best-effort temp cleanup.
        }
      }
    }
  }

  /// Builds the LGPL FFmpeg argument list for extracting JPEG thumbnails.
  static List<String> buildArguments({
    required String videoPath,
    required String outputPattern,
    required int count,
    double? durationSeconds,
    int height = 96,
    int quality = 6,
  }) {
    final safeHeight = height < 16 ? 16 : height;
    final safeQuality = quality.clamp(2, 31);
    final filterParts = <String>[];
    if (durationSeconds != null &&
        durationSeconds.isFinite &&
        durationSeconds > 0) {
      final fps = count / durationSeconds;
      filterParts.add('fps=${fps.toStringAsFixed(4)}');
    }
    filterParts.add('scale=-2:$safeHeight');

    return <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      '-y',
      '-i',
      videoPath,
      '-an',
      '-vf',
      filterParts.join(','),
      '-frames:v',
      '$count',
      '-q:v',
      '$safeQuality',
      outputPattern,
    ];
  }

  Future<List<String>> _extractUncached({
    required String videoPath,
    required int count,
    required double? durationSeconds,
    required int height,
    required int quality,
    required String memKey,
  }) async {
    try {
      final source = File(videoPath);
      if (!source.existsSync()) {
        return const <String>[];
      }

      final stat = source.statSync();
      final cacheDir = _entryDirectory(
        videoPath: videoPath,
        count: count,
        height: height,
        size: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
      );

      final diskCached = _readExistingFrames(cacheDir, count);
      if (diskCached.isNotEmpty) {
        final frozen = List<String>.unmodifiable(diskCached);
        _cache[memKey] = frozen;
        return frozen;
      }

      cacheDir.createSync(recursive: true);

      double? resolvedDuration = durationSeconds;
      if (resolvedDuration == null ||
          !resolvedDuration.isFinite ||
          resolvedDuration <= 0) {
        try {
          resolvedDuration = await _probeDuration(videoPath);
        } catch (_) {
          resolvedDuration = null;
        }
      }

      final outputPattern = joinPath(cacheDir.path, 'frame_%03d.jpg');
      final args = buildArguments(
        videoPath: videoPath,
        outputPattern: outputPattern,
        count: count,
        durationSeconds: resolvedDuration,
        height: height,
        quality: quality,
      );

      final result = await _runner.runArguments(args);
      if (!result.ok) {
        return const <String>[];
      }

      final frames = _readExistingFrames(cacheDir, count);
      if (frames.isEmpty) {
        return const <String>[];
      }

      final frozen = List<String>.unmodifiable(frames);
      _cache[memKey] = frozen;
      return frozen;
    } catch (_) {
      return const <String>[];
    }
  }

  Directory _resolvedCacheRoot() {
    return cacheRoot ??
        Directory(joinPath(Directory.systemTemp.path, 'frameflow_filmstrip'));
  }

  Directory _entryDirectory({
    required String videoPath,
    required int count,
    required int height,
    required int size,
    required int modifiedMs,
  }) {
    final hash = _fnv1aHex('$videoPath|$count|$height|$size|$modifiedMs');
    return Directory(joinPath(_resolvedCacheRoot().path, 'fs_${count}_$hash'));
  }

  static String _memoryKey(String videoPath, int count) => '$videoPath::$count';

  static bool _allFilesExist(List<String> paths) {
    for (final path in paths) {
      if (!File(path).existsSync()) return false;
    }
    return true;
  }

  static List<String> _readExistingFrames(Directory dir, int maxCount) {
    if (!dir.existsSync()) return const <String>[];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) {
          final name = f.uri.pathSegments.isEmpty
              ? f.path
              : f.uri.pathSegments.last;
          return name.startsWith('frame_') &&
              name.endsWith('.jpg') &&
              f.lengthSync() > 0;
        })
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    if (files.isEmpty) return const <String>[];
    final limited = files.length > maxCount ? files.sublist(0, maxCount) : files;
    return limited.map((f) => f.path).toList();
  }

  static String _fnv1aHex(String input) {
    const int offsetBasis = 0x811c9dc5;
    const int prime = 0x01000193;
    var hash = offsetBasis;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * prime) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Future<double?> _defaultProbeDuration(String videoPath) async {
    try {
      final result = await Process.run('ffprobe', <String>[
        '-v',
        'error',
        '-show_entries',
        'format=duration',
        '-of',
        'default=noprint_wrappers=1:nokey=1',
        videoPath,
      ]);
      if (result.exitCode != 0) return null;
      final parsed = double.tryParse('${result.stdout}'.trim());
      if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }
}
