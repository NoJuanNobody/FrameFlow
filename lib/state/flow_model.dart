import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../derive/edit_project.dart';
import '../derive/effects.dart';
import '../derive/ffmpeg_command.dart';
import '../derive/planner.dart';
import '../derive/sampling.dart';
import '../export/ffmpeg_runner.dart';
import '../export/gallery_saver.dart';
import '../services/clips.dart';
import '../services/dslr_proxy.dart';
import '../services/job_queue.dart';
import '../services/photos.dart';
import '../services/secret_store.dart';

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
  }) : recent = [...(recent ?? sampleClips)],
       secrets = secrets ?? MemorySecretStore(),
       editor = editor ?? TimelineEditor(),
       runner = runner ?? const ProcessFfmpegRunner(),
       gallery = gallery ?? GalGallerySaver(),
       photos = photos ?? const PluginPhotosSource() {
    for (final mode in allDeriveModes) {
      effects[mode] = defaultEffectSpecs();
    }
  }

  final List<LibraryClip> recent;
  final SecretStore secrets;
  final TimelineEditor editor;
  final FfmpegRunner runner;
  final GallerySaver gallery;
  final PhotosSource photos;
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
    final plan = planDslrImport(inputPath: path, outputPath: '$path.proxy.mp4');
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
    busy = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final clip = probe;
    if (clip == null) {
      busy = false;
      return;
    }
    final plans = {for (final plan in planner.planClip(clip)) plan.mode: plan};
    final sourcePath = selected?.sample == true ? null : selected?.path;
    for (final job in jobs.jobs) {
      if (job.status != JobStatus.queued && job.status != JobStatus.paused) {
        continue;
      }
      await Future<void>.delayed(Duration.zero);
      final plan = plans[job.mode];
      if (plan == null || !plan.enabled || plan.plan == null) {
        jobs.markFailed(job.mode, plan?.skipReason ?? 'Skipped.');
        notifyListeners();
        continue;
      }
      jobs.markRunning(job.mode);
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
        if (saved == null) {
          notifyListeners();
          continue;
        }
        jobs.markDone(job.mode, saved);
      }
      notifyListeners();
    }
    busy = false;
    if (jobs.jobs.any((job) => job.status == JobStatus.paused)) {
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
    final plain = await runner.run(command);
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
    final fx = await runner.run(
      FfmpegCommand(
        inputPath: sourcePath,
        outputPath: fxPath,
        plan: sampling,
        effects: specs,
        toneMap: toneMap,
        effectContext: command.effectContext,
      ),
    );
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

  void pause() {
    jobs.pauseUnfinished();
    banner = 'Paused — tap to continue';
    notifyListeners();
  }

  void continueJobs() {
    for (final job in jobs.jobs) {
      if (job.status == JobStatus.paused) job.status = JobStatus.queued;
    }
    banner = null;
    page = AppPage.creating;
    notifyListeners();
    _runJobs();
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
