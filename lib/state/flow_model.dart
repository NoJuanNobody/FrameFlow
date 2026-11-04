import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../derive/encoders.dart';
import '../derive/edit_project.dart';
import '../derive/effects.dart';
import '../derive/ffmpeg_command.dart';
import '../derive/planner.dart';
import '../derive/sampling.dart';
import '../export/ffmpeg_runner.dart';
import '../export/kit_ffmpeg_runner.dart';
import '../services/checkpoint.dart';
import '../services/clips.dart';
import '../services/dslr_proxy.dart';
import '../services/job_queue.dart';
import '../services/photos.dart';
import '../services/processing_session.dart';
import '../services/secret_store.dart';
import '../export/gallery_saver.dart';

final flowProvider = ChangeNotifierProvider<FlowModel>((ref) => FlowModel());

enum AppPage { pick, creating, saved, edit, settings, guide, licenses }

enum VersionTileState { queued, running, done, failed, paused }

class FlowModel extends ChangeNotifier {
  FlowModel({
    List<LibraryClip>? recent,
    SecretStore? secrets,
    TimelineEditor? editor,
    FfmpegRunner? runner,
    GallerySaver? gallery,
    PhotosSource? photos,
    ProcessingSession? session,
    DeriveCheckpoint? restored,
    this.persist,
  }) : recent = [...(recent ?? sampleClips)],
       secrets = secrets ?? MemorySecretStore(),
       editor = editor ?? TimelineEditor(),
       runner = runner ?? const ProcessFfmpegRunner(),
       gallery = gallery ?? GalGallerySaver(),
       photos = photos ?? const PluginPhotosSource(),
       session = session ?? const NoopProcessingSession() {
    for (final mode in allDeriveModes) {
      effects[mode] = defaultEffectSpecs();
    }
    if (restored != null) {
      _applyCheckpoint(restored.interrupted());
    }
  }

  final List<LibraryClip> recent;
  final SecretStore secrets;
  final TimelineEditor editor;
  final FfmpegRunner runner;
  final GallerySaver gallery;
  final PhotosSource photos;
  final ProcessingSession session;
  final void Function(DeriveCheckpoint checkpoint)? persist;
  final DerivePlanner planner = const DerivePlanner();

  AppPage page = AppPage.pick;
  LibraryClip? selected;
  ClipProbe? probe;
  String? banner;
  String? importError;
  bool photosAllowed = false;
  bool busy = false;
  final JobQueue jobs = JobQueue();
  final Map<DeriveMode, List<EffectSpec>> effects = {};
  final List<EffectPreset> presets = [dreamySlowMo];
  bool hdrOutput = false;
  String agentModel = '';
  bool cloudStt = false;
  bool spendCap = false;
  double monthlyCapUsd = 10;
  String? transcript;
  String? agentReply;
  String? pendingConfirm;
  DeriveMode? effectsMode;
  String? previewPath;
  bool previewBusy = false;
  int _generation = 0;
  var _cancelRequested = false;
  DateTime? _lastProgressNote;

  static const rampNotice = photosRampNotice;

  void open(AppPage next) {
    page = next;
    notifyListeners();
  }

  /// Rebuilds listeners after a timeline edit made outside this model.
  void refresh() => notifyListeners();

  void setBanner(String? text) {
    banner = text;
    notifyListeners();
  }

  Future<void> selectClip(LibraryClip clip, {ClipProbe? probed}) async {
    selected = clip;
    importError = null;
    final rate = probed?.frameRate ?? clip.frameRate ?? 30;
    probe = probed ??
        ClipProbe(
          frameRate: rate,
          duration: clip.duration,
          width: clip.width,
          height: clip.height,
          photosSlowMotion: clip.photosSlowMotion,
          frameCount: rate <= 0
              ? 0
              : (clip.duration.inMilliseconds * rate / 1000).round(),
        );
    importError = slowMotionImportError(probe!);
    if (importError != null) {
      page = AppPage.pick;
      notifyListeners();
      return;
    }
    final bytes = estimateOutputBytes(probe!);
    final size = 'About ${(bytes / (1024 * 1024)).round()} MB for these versions.';
    if (probe!.seconds > 60 && probe!.frameRate >= 200) {
      banner =
          'This clip is over 60 seconds at ${probe!.frameRate} fps. Encoding will take a while. $size';
    } else {
      banner = size;
    }
    for (final job in jobs.jobs) {
      job.status = JobStatus.queued;
      job.progress = 0;
      job.message = null;
    }
    page = AppPage.creating;
    notifyListeners();
    await _runJobs();
  }

  Future<void> chooseFromPhotos() async {
    try {
      final picked = await photos.pickOriginal();
      if (picked == null) {
        banner = 'No video was selected.';
        notifyListeners();
        return;
      }
      recent.insert(0, picked);
      await selectClip(picked, probed: picked.probe);
    } catch (error) {
      banner = 'Photos is not available here. Pick a recent video below, or import from Files.';
      notifyListeners();
    }
  }

  Future<void> importFromFiles(String path) async {
    final encoders = encodersFor(currentEncodePlatform());
    final plan = planDslrImport(
      inputPath: path,
      outputPath: '$path.proxy.mp4',
      encoder: encoders.hevc,
    );
    if (!plan.accepted) {
      importError = plan.message;
      notifyListeners();
      return;
    }
    banner = plan.message;
    notifyListeners();
  }

  Future<void> viewInPhotos() async {
    try {
      await openPhotoAlbum();
    } catch (error) {
      banner = 'Open the FrameFlow album in Photos.';
      notifyListeners();
    }
  }

  Future<void> _runJobs() async {
    final generation = ++_generation;
    _cancelRequested = false;
    busy = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (generation != _generation) return;
    final clip = probe;
    if (clip == null) {
      busy = false;
      return;
    }
    final plans = {for (final plan in planner.planClip(clip)) plan.mode: plan};
    final sourcePath = selected?.sample == true ? null : selected?.path;
    if (sourcePath != null) {
      await session.begin();
    }
    for (final job in jobs.jobs) {
      if (generation != _generation || _cancelRequested) break;
      if (job.status != JobStatus.queued && job.status != JobStatus.paused) {
        continue;
      }
      await Future<void>.delayed(Duration.zero);
      if (generation != _generation || _cancelRequested) break;
      final plan = plans[job.mode];
      if (plan == null || !plan.enabled || plan.plan == null) {
        jobs.markFailed(job.mode, plan?.skipReason ?? 'Skipped.');
        notifyListeners();
        continue;
      }
      jobs.markRunning(job.mode);
      _persist();
      notifyListeners();
      final specs = effects[job.mode] ?? const <EffectSpec>[];
      final fx = specs.any((effect) => effect.enabled);
      final stem = _stem(selected);
      final plainName = frameFlowOutputName(stem, job.mode);
      if (sourcePath == null) {
        jobs.markDone(job.mode, fx ? frameFlowOutputName(stem, job.mode, effects: true) : plainName);
      } else {
        final saved = await _encode(
          sourcePath: sourcePath,
          clip: clip,
          plan: plan,
          plainName: plainName,
          specs: fx ? specs : const [],
        );
        if (generation != _generation || _cancelRequested) break;
        if (saved == null) {
          _persist();
          notifyListeners();
          continue;
        }
        jobs.markDone(job.mode, saved);
      }
      _persist();
      notifyListeners();
    }
    if (sourcePath != null) {
      await session.end();
    }
    if (generation != _generation) return;
    busy = false;
    if (_cancelRequested || jobs.jobs.any((job) => job.status == JobStatus.paused)) {
      page = AppPage.creating;
    } else {
      page = AppPage.saved;
      _loadEdit();
    }
    notifyListeners();
  }

  Future<String?> _encode({
    required String sourcePath,
    required ClipProbe clip,
    required VersionPlan plan,
    required String plainName,
    required List<EffectSpec> specs,
  }) async {
    final sampling = plan.plan!;
    final directory = Directory.systemTemp.createTempSync('frameflow-out');
    final plainPath = joinPath(directory.path, plainName);
    final fxOn = specs.any((effect) => effect.enabled);
    final toneMap = clip.isHdr && (!hdrOutput || fxOn);
    final command = FfmpegCommand(
      inputPath: sourcePath,
      outputPath: plainPath,
      plan: sampling,
      toneMap: clip.isHdr && !hdrOutput,
      hdrHevc: hdrOutput && clip.isHdr && !fxOn,
      effectContext: EffectContext(
        outputFps: sampling.outputFps,
        versionDuration: Duration(
          microseconds: ((plan.outputSeconds(clip) ?? 0) * 1000000).round(),
        ),
      ),
    );
    final plain = await _runEncode(command, plan, clip);
    if (plain.cancelled) {
      _cancelRequested = true;
      jobs.pauseUnfinished();
      banner = 'Paused — tap to continue';
      return null;
    }
    if (!plain.ok) {
      jobs.markFailed(plan.mode, plain.stderr.isEmpty ? 'Encode failed.' : plain.stderr);
      return null;
    }
    try {
      await gallery.ensureAccess();
      await gallery.saveVideo(plainPath);
    } on GalleryAccessDenied {
      jobs.markFailed(plan.mode, 'Photo library access was denied.');
      return null;
    } catch (error) {
      jobs.markFailed(plan.mode, error.toString());
      return null;
    }
    if (!fxOn) return plainName;
    final fxName = frameFlowOutputName(_stem(selected), plan.mode, effects: true);
    final fxPath = joinPath(directory.path, fxName);
    final fx = await _runEncode(
      FfmpegCommand(
        inputPath: sourcePath,
        outputPath: fxPath,
        plan: sampling,
        effects: specs,
        toneMap: toneMap,
        effectContext: command.effectContext,
      ),
      plan,
      clip,
    );
    if (fx.cancelled) {
      _cancelRequested = true;
      jobs.pauseUnfinished();
      banner = 'Paused — tap to continue';
      return null;
    }
    if (!fx.ok) {
      jobs.markFailed(plan.mode, 'The plain version was saved. Effects failed.');
      return null;
    }
    try {
      await gallery.saveVideo(fxPath);
    } catch (error) {
      jobs.markFailed(plan.mode, 'The plain version was saved. Effects were not.');
      return null;
    }
    return fxName;
  }

  void retry(DeriveMode mode) {
    final job = jobs.jobs.firstWhere((item) => item.mode == mode);
    job.status = JobStatus.queued;
    job.message = null;
    page = AppPage.creating;
    notifyListeners();
    _runJobs();
  }

  Future<void> pause() async {
    _cancelRequested = true;
    _generation += 1;
    await runner.cancel();
    jobs.pauseUnfinished();
    banner = 'Paused — tap to continue';
    _persist();
    await session.end();
    notifyListeners();
  }

  Future<void> continueJobs() {
    _cancelRequested = false;
    for (final job in jobs.jobs) {
      if (job.status == JobStatus.paused) {
        job.status = JobStatus.queued;
        job.message = null;
      }
    }
    banner = null;
    page = AppPage.creating;
    notifyListeners();
    return _runJobs();
  }

  Future<FfmpegRunResult> _runEncode(
    FfmpegCommand command,
    VersionPlan plan,
    ClipProbe clip,
  ) {
    final expectedMs = ((plan.outputSeconds(clip) ?? 0) * 1000).round();
    return runner.run(
      commandForPlatform(command, currentEncodePlatform()),
      expectedDuration: Duration(milliseconds: expectedMs),
      onProgress: (fraction) {
        jobs.setProgress(plan.mode, fraction);
        final now = DateTime.now();
        final last = _lastProgressNote;
        if (last != null && now.difference(last) < const Duration(milliseconds: 200)) {
          return;
        }
        _lastProgressNote = now;
        final finished = jobs.jobs.where((job) => job.status == JobStatus.done).length;
        session.update((finished + fraction) / jobs.jobs.length, plan.mode.title);
        notifyListeners();
      },
    );
  }

  Future<void> makePreview() async {
    final path = selected?.sample == true ? null : selected?.path;
    if (path == null) {
      banner = 'Preview needs a video from Photos or Files.';
      notifyListeners();
      return;
    }
    previewBusy = true;
    notifyListeners();
    final directory = Directory.systemTemp.createTempSync('frameflow-preview');
    final output = joinPath(directory.path, 'preview.mp4');
    final encoder = encodersFor(currentEncodePlatform()).h264;
    final result = await runner.runArguments(
      proxyArguments(inputPath: path, outputPath: output, videoEncoder: encoder),
    );
    previewBusy = false;
    if (result.ok) {
      previewPath = output;
    } else {
      banner = 'Preview could not be made.';
    }
    notifyListeners();
  }

  void _persist() {
    final clip = selected;
    final probed = probe;
    final save = persist;
    if (clip == null || probed == null || save == null) return;
    try {
      save(
        DeriveCheckpoint(
          jobs: jobs,
          clipId: clip.id,
          sourcePath: clip.path,
          frameRate: probed.frameRate,
          duration: clip.duration,
          width: probed.width,
          height: probed.height,
          photosSlowMotion: probed.photosSlowMotion,
          label: clip.label,
          sample: clip.sample,
        ),
      );
    } catch (_) {}
  }

  void _applyCheckpoint(DeriveCheckpoint checkpoint) {
    final clip = checkpoint.toClip();
    selected = clip;
    probe = checkpoint.toProbe();
    if (!recent.any((item) => item.id == clip.id)) recent.insert(0, clip);
    for (final saved in checkpoint.jobs.jobs) {
      final matches = jobs.jobs.where((job) => job.mode == saved.mode);
      if (matches.isEmpty) continue;
      final target = matches.first;
      target.status = saved.status;
      target.progress = saved.progress;
      target.message = saved.message;
      target.outputPath = saved.outputPath;
    }
    if (checkpoint.hasUnfinished) {
      page = AppPage.creating;
      banner = 'Paused — tap to continue';
    }
  }

  void setEffect(DeriveMode mode, EffectSpec spec) {
    final list = [...(effects[mode] ?? defaultEffectSpecs())];
    final index = list.indexWhere((item) => item.id == spec.id);
    if (index >= 0) list[index] = spec;
    effects[mode] = list;
    notifyListeners();
  }

  void replaceEffects(DeriveMode mode, List<EffectSpec> next) {
    effects[mode] = next;
    notifyListeners();
  }

  void savePreset(String name, DeriveMode mode) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    presets.removeWhere((preset) => preset.name == trimmed);
    presets.add(
      EffectPreset(
        name: trimmed,
        effects: [
          for (final spec in effects[mode] ?? const <EffectSpec>[])
            if (spec.enabled) spec,
        ],
      ),
    );
    notifyListeners();
  }

  void usePreset(DeriveMode mode, EffectPreset preset) {
    effects[mode] = applyPreset(effects[mode] ?? defaultEffectSpecs(), preset);
    notifyListeners();
  }

  void chooseAnother() {
    selected = null;
    probe = null;
    importError = null;
    page = AppPage.pick;
    notifyListeners();
  }

  void openEdit() {
    _loadEdit();
    page = AppPage.edit;
    notifyListeners();
  }

  void _loadEdit() {
    if (editor.project.clips.isNotEmpty) return;
    final stem = _stem(selected);
    editor.loadVersions({
      for (final mode in allDeriveModes)
        mode.wireName: frameFlowOutputName(stem, mode),
    });
  }

  void setHdr(bool value) {
    hdrOutput = value;
    notifyListeners();
  }

  void setCloudStt(bool value) {
    cloudStt = value;
    notifyListeners();
  }

  void setSpendCap(bool value) {
    spendCap = value;
    notifyListeners();
  }

  void setModelName(String value) {
    agentModel = value;
    notifyListeners();
  }

  Future<void> saveKey(String value) async {
    await secrets.writeKey(value.trim());
    notifyListeners();
  }

  Future<void> deleteKey() async {
    await secrets.deleteKey();
    notifyListeners();
  }

  Future<bool> hasKey() async {
    final key = await secrets.readKey();
    return key != null && key.isNotEmpty;
  }

  void noteTranscript(String text) {
    transcript = text;
    notifyListeners();
  }

  void noteAgent(String text, {String? confirm}) {
    agentReply = text;
    pendingConfirm = confirm;
    notifyListeners();
  }

  VersionTileState tileState(DeriveMode mode) {
    final job = jobs.jobs.firstWhere((item) => item.mode == mode);
    return switch (job.status) {
      JobStatus.queued => VersionTileState.queued,
      JobStatus.running => VersionTileState.running,
      JobStatus.done => VersionTileState.done,
      JobStatus.failed => VersionTileState.failed,
      JobStatus.paused => VersionTileState.paused,
    };
  }

  double progressOf(DeriveMode mode) =>
      jobs.jobs.firstWhere((item) => item.mode == mode).progress;

  int enabledEffectCount(DeriveMode mode) =>
      (effects[mode] ?? const <EffectSpec>[]).where((effect) => effect.enabled).length;

  FpsTierInfo? get tier => probe == null ? null : planner.assess(probe!);
}

String _stem(LibraryClip? clip) {
  final label = clip?.label ?? clip?.id ?? 'clip';
  final cleaned = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  return cleaned.isEmpty ? 'clip' : cleaned;
}
