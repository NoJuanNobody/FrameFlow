import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';

import '../capture/master_capture.dart';
import '../derive/agent.dart';
import '../derive/edit_graph.dart';
import '../derive/edit_project.dart';
import '../derive/effects.dart';
import '../derive/encoders.dart';
import '../derive/ffmpeg_command.dart';
import '../derive/planner.dart';
import '../derive/sampling.dart';
import '../export/ffmpeg_runner.dart';
import '../export/gallery_saver.dart';
import '../export/kit_ffmpeg_runner.dart';
import '../models/capture_format.dart';
import '../services/checkpoint.dart';
import '../services/clips.dart';
import '../services/dslr_proxy.dart';
import '../services/job_queue.dart';
import '../services/photos.dart';
import '../services/processing_session.dart';
import '../services/secret_store.dart';
import '../services/subject_segmenter.dart';
import 'frameflow_model.dart' show RecordPhase;

final flowProvider = ChangeNotifierProvider<FlowModel>((ref) => FlowModel());

enum AppPage { record, pick, creating, saved, edit, settings, guide, licenses }

enum VersionTileState { queued, running, done, failed, paused }

/// Thin wrapper around on-device/cloud speech recognition.
abstract class VoiceSpeechAdapter {
  Future<bool> initialize();
  Future<void> listen({
    required bool onDevice,
    required void Function(String words, bool isFinal) onResult,
  });
  Future<void> stop();
  Future<void> cancel();
}

class DeviceSpeechAdapter implements VoiceSpeechAdapter {
  SpeechToText? _speech;
  var _ready = false;

  @override
  Future<bool> initialize() async {
    if (_ready) return true;
    try {
      _speech ??= SpeechToText();
      _ready = await _speech!.initialize(
        onError: (error) => debugPrint('Speech error: $error'),
        onStatus: (status) => debugPrint('Speech status: $status'),
      );
      return _ready;
    } catch (error) {
      debugPrint('Speech initialization failed: $error');
      _ready = false;
      return false;
    }
  }

  @override
  Future<void> listen({
    required bool onDevice,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    final speech = _speech;
    if (speech == null) return;
    await speech.listen(
      onResult: (result) {
        onResult(result.recognizedWords, result.finalResult);
      },
      listenOptions: SpeechListenOptions(
        onDevice: onDevice,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Future<void> stop() async => _speech?.stop();

  @override
  Future<void> cancel() async => _speech?.cancel();
}

/// Thin wrapper around device text-to-speech.
abstract class VoiceTtsAdapter {
  Future<void> speak(String text);
  Future<void> stop();
}

class DeviceTtsAdapter implements VoiceTtsAdapter {
  FlutterTts? _tts;

  @override
  Future<void> speak(String text) async {
    try {
      _tts ??= FlutterTts();
      await _tts!.speak(text);
    } catch (error) {
      debugPrint('TTS error: $error');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

class FlowModel extends ChangeNotifier {
  FlowModel({
    List<LibraryClip>? recent,
    SecretStore? secrets,
    TimelineEditor? editor,
    FfmpegRunner? runner,
    GallerySaver? gallery,
    PhotosSource? photos,
    ProcessingSession? session,
    MasterCapture? capture,
    SubjectSegmenter? segmenter,
    VoiceSpeechAdapter? speech,
    VoiceTtsAdapter? tts,
    http.Client? httpClient,
    DateTime Function()? clock,
    DeriveCheckpoint? restored,
    this.persist,
    AppPage initialPage = AppPage.record,
  }) : recent = [...(recent ?? const <LibraryClip>[])],
       secrets = secrets ?? MemorySecretStore(),
       editor = editor ?? TimelineEditor(),
       runner = runner ?? const ProcessFfmpegRunner(),
       gallery = gallery ?? GalGallerySaver(),
       photos = photos ?? const PluginPhotosSource(),
       session = session ?? const NoopProcessingSession(),
       capture = capture ?? defaultMasterCapture(),
       segmenter = segmenter ?? const MethodChannelSubjectSegmenter(),
       _speech = speech ?? DeviceSpeechAdapter(),
       _tts = tts ?? DeviceTtsAdapter(),
       _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _clock = clock ?? DateTime.now,
       page = initialPage {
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
  final MasterCapture capture;
  final SubjectSegmenter segmenter;
  final VoiceSpeechAdapter _speech;
  final VoiceTtsAdapter _tts;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final DateTime Function() _clock;
  final void Function(DeriveCheckpoint checkpoint)? persist;

  DerivePlanner get planner => DerivePlanner(
    smoothSlowMotion: smoothSlowMotion,
    allowLongSmooth: allowLongSmooth,
  );

  AppPage page;
  RecordPhase recordPhase = RecordPhase.idle;
  DateTime? recordingStartedAt;
  CaptureFormat format = defaultCaptureFormat;
  int _takeCounter = 0;

  LibraryClip? selected;
  ClipProbe? probe;
  String? banner;
  String? importError;
  bool photosAllowed = false;
  bool busy = false;
  final JobQueue jobs = JobQueue();
  final Map<DeriveMode, List<EffectSpec>> effects = {};
  final Map<DeriveMode, String> derivedPaths = {};
  final List<EffectPreset> presets = [dreamySlowMo];
  bool hdrOutput = false;
  bool smoothSlowMotion = true;
  bool allowLongSmooth = false;
  String agentModel = '';
  bool cloudStt = false;
  bool spendCap = false;
  double monthlyCapUsd = 10;
  String? transcript;
  String? agentReply;
  String? pendingConfirm;
  PendingAgentAction? pendingAction;
  DeriveMode? effectsMode;
  DeriveMode? activePreviewMode;
  String? previewPath;
  bool previewBusy = false;
  bool exportBusy = false;
  String? lastExportedEditPath;
  int _generation = 0;
  var _cancelRequested = false;
  DateTime? _lastProgressNote;

  static const rampNotice = photosRampNotice;

  /// `● 00:12` while a take is running. Null when idle.
  String? get recordingLabel {
    final started = recordingStartedAt;
    if (started == null || recordPhase == RecordPhase.idle) return null;
    final seconds = _clock().difference(started).inSeconds;
    final safe = seconds < 0 ? 0 : seconds;
    final minutes = (safe ~/ 60).toString().padLeft(2, '0');
    final remainder = (safe % 60).toString().padLeft(2, '0');
    return '● $minutes:$remainder';
  }

  /// Active video file path for Edit preview: the selected derived version,
  /// or the recorded master when no derived version is selected.
  String? get activePreviewPath {
    if (activePreviewMode != null) {
      final derived = derivedPaths[activePreviewMode!];
      if (derived != null && derived.isNotEmpty) return derived;
    }
    if (previewPath != null && previewPath!.isNotEmpty) return previewPath;
    if (selected?.sample == true) return null;
    return selected?.path;
  }

  void selectPreviewMode(DeriveMode? mode) {
    activePreviewMode = mode;
    notifyListeners();
  }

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

  Future<void> setFormat(CaptureFormat next) async {
    if (!next.supported || next.id == format.id) return;
    format = next;
    notifyListeners();
    final cap = capture;
    if (cap is PlatformMasterCapture) {
      try {
        await cap.configure(
          sourceFps: next.fps,
          width: next.width,
          height: next.height,
        );
      } catch (error) {
        banner = 'Could not configure ${next.caption}: $error';
        notifyListeners();
      }
    }
  }

  Future<void> configureCamera() async {
    final cap = capture;
    if (cap is PlatformMasterCapture) {
      try {
        await cap.configure(
          sourceFps: format.fps,
          width: format.width,
          height: format.height,
        );
      } catch (error) {
        banner = 'Camera setup failed: $error';
        notifyListeners();
      }
    }
  }

  Future<void> startRecording() async {
    if (recordPhase != RecordPhase.idle) return;
    recordPhase = RecordPhase.recording;
    banner = null;
    importError = null;
    recordingStartedAt = _clock();
    notifyListeners();
    try {
      await capture.start(
        sourceFps: format.fps,
        width: format.width,
        height: format.height,
      );
    } catch (error) {
      recordPhase = RecordPhase.idle;
      recordingStartedAt = null;
      banner = 'Could not start camera recording: $error';
      notifyListeners();
    }
  }

  Future<void> stopRecording() async {
    if (recordPhase != RecordPhase.recording) return;
    recordPhase = RecordPhase.saving;
    notifyListeners();
    try {
      final master = await capture.finish();
      if (master == null) {
        banner = 'Camera is not connected, so nothing was saved.';
        return;
      }
      ClipProbe probed;
      if (File(master.path).existsSync()) {
        try {
          probed = await probeMediaFile(master.path);
        } catch (_) {
          probed = _probeFromMaster(master);
        }
      } else {
        probed = _probeFromMaster(master);
      }
      _takeCounter += 1;
      final clip = LibraryClip(
        id: 'take-${_clock().millisecondsSinceEpoch}-$_takeCounter',
        duration: probed.duration > Duration.zero
            ? probed.duration
            : master.duration,
        frameRate: probed.frameRate,
        path: master.path,
        width: probed.width ?? master.width,
        height: probed.height ?? master.height,
        sample: false,
        label: 'Take $_takeCounter',
        probe: probed,
      );
      recent.insert(0, clip);
      recordPhase = RecordPhase.idle;
      recordingStartedAt = null;
      await selectClip(clip, probed: probed);
    } catch (error) {
      banner = 'Could not finish recording: $error';
    } finally {
      recordPhase = RecordPhase.idle;
      recordingStartedAt = null;
      notifyListeners();
    }
  }

  Future<void> selectClip(LibraryClip clip, {ClipProbe? probed}) async {
    selected = clip;
    importError = null;
    derivedPaths.clear();
    activePreviewMode = null;
    previewPath = null;
    final rate = probed?.frameRate ?? clip.frameRate ?? 30;
    probe =
        probed ??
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
      page = AppPage.record;
      notifyListeners();
      return;
    }
    final bytes = estimateOutputBytes(probe!);
    final size =
        'About ${(bytes / (1024 * 1024)).round()} MB for these versions.';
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
      job.outputPath = null;
    }
    page = AppPage.creating;
    notifyListeners();
    await _runJobs();
  }

  Future<void> chooseFromPhotos() async {
    try {
      banner = 'Loading…';
      notifyListeners();

      final picked = await photos.pickOriginal();
      if (picked == null) {
        banner = 'No video was selected.';
        notifyListeners();
        return;
      }
      recent.insert(0, picked);
      await selectClip(picked, probed: picked.probe);
    } catch (error) {
      banner =
          'Photos is not available here. Record a video or import from Files.';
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
        jobs.markDone(
          job.mode,
          fx ? frameFlowOutputName(stem, job.mode, effects: true) : plainName,
        );
      } else {
        final savedPath = await _encode(
          sourcePath: sourcePath,
          clip: clip,
          plan: plan,
          plainName: plainName,
          specs: fx ? specs : const [],
        );
        if (generation != _generation || _cancelRequested) break;
        if (savedPath == null) {
          _persist();
          notifyListeners();
          continue;
        }
        derivedPaths[job.mode] = savedPath;
        jobs.markDone(job.mode, savedPath);
      }
      _persist();
      notifyListeners();
    }
    if (sourcePath != null) {
      await session.end();
    }
    if (generation != _generation) return;
    busy = false;
    if (_cancelRequested ||
        jobs.jobs.any((job) => job.status == JobStatus.paused)) {
      page = AppPage.creating;
    } else {
      page = AppPage.saved;
      _loadEdit(reset: true);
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
      jobs.markFailed(
        plan.mode,
        plain.stderr.isEmpty ? 'Encode failed.' : plain.stderr,
      );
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
    if (!fxOn) return plainPath;

    final compiled = compileEffects(specs, command.effectContext);
    final fxName = frameFlowOutputName(
      _stem(selected),
      plan.mode,
      effects: true,
    );
    final fxPath = joinPath(directory.path, fxName);

    String candidatePath = plainPath;
    if (compiled.hasVideo ||
        compiled.audioFilter != null ||
        compiled.muteAudio) {
      final preSegPath = compiled.requiresSubjectSegmentation
          ? joinPath(directory.path, 'pre_seg_$fxName')
          : fxPath;
      final fx = await _runEncode(
        FfmpegCommand(
          inputPath: sourcePath,
          outputPath: preSegPath,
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
        jobs.markFailed(
          plan.mode,
          'The plain version was saved. Effects failed.',
        );
        return null;
      }
      candidatePath = preSegPath;
    }

    if (compiled.requiresSubjectSegmentation) {
      try {
        candidatePath = await segmenter.applyBackgroundBlur(
          inputPath: candidatePath,
          outputPath: fxPath,
        );
      } on SegmentationUnavailableException catch (error) {
        jobs.markFailed(
          plan.mode,
          'Background blur failed: ${error.message}',
        );
        return null;
      } catch (error) {
        jobs.markFailed(plan.mode, 'Background blur failed: $error');
        return null;
      }
    }

    try {
      await gallery.saveVideo(candidatePath);
    } catch (error) {
      jobs.markFailed(
        plan.mode,
        'The plain version was saved. Effects were not.',
      );
      return null;
    }
    return candidatePath;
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
        if (last != null &&
            now.difference(last) < const Duration(milliseconds: 200)) {
          return;
        }
        _lastProgressNote = now;
        final finished = jobs.jobs
            .where((job) => job.status == JobStatus.done)
            .length;
        session.update(
          (finished + fraction) / jobs.jobs.length,
          plan.mode.title,
        );
        notifyListeners();
      },
    );
  }

  Future<void> makePreview() async {
    final path = activePreviewPath;
    if (path == null) {
      banner = 'Record a video first to preview it here.';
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

  /// Exports the current timeline project to an MP4 and saves it to the FrameFlow album.
  Future<bool> exportEdit() async {
    final project = editor.project;
    if (project.clips.isEmpty) {
      noteAgent('Nothing on the timeline to export.');
      return false;
    }
    exportBusy = true;
    notifyListeners();
    try {
      final inputs = <String>[
        for (final clip in project.clips) clip.src,
      ];
      final graph = editFilterGraph(project);
      final directory = Directory.systemTemp.createTempSync('frameflow-edit');
      final stem = _stem(selected);
      final outputPath = joinPath(directory.path, 'FrameFlow_${stem}_edit.mp4');
      final encoder = encodersFor(currentEncodePlatform()).h264;
      final args = <String>[
        '-hide_banner',
        '-y',
        for (final input in inputs) ...['-i', input],
        '-filter_complex',
        graph,
        '-map',
        '[vout]',
        '-an',
        '-c:v',
        encoder,
        '-b:v',
        '20M',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        outputPath,
      ];

      final result = await runner.runArguments(args);
      if (!result.ok) {
        final msg = result.stderr.isEmpty
            ? 'Export failed.'
            : 'Export failed: ${result.stderr}';
        noteAgent(msg);
        return false;
      }

      try {
        await gallery.ensureAccess();
        await gallery.saveVideo(outputPath);
        lastExportedEditPath = outputPath;
        noteAgent('Exported edit to the FrameFlow album.');
        return true;
      } on GalleryAccessDenied {
        noteAgent('Photo library access was denied, so the edit was not saved.');
        return false;
      } catch (error) {
        noteAgent('Could not save exported edit: $error');
        return false;
      }
    } finally {
      exportBusy = false;
      notifyListeners();
    }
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
      if (saved.outputPath != null && saved.outputPath!.isNotEmpty) {
        derivedPaths[saved.mode] = saved.outputPath!;
      }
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
    activePreviewMode = null;
    previewPath = null;
    page = AppPage.record;
    notifyListeners();
  }

  void openEdit() {
    _loadEdit(reset: editor.project.clips.isEmpty);
    activePreviewMode = null;
    page = AppPage.edit;
    notifyListeners();
  }

  void _loadEdit({bool reset = false}) {
    if (!reset && editor.project.clips.isNotEmpty) return;
    final versions = <String, String>{};
    final durations = <String, double>{};
    final stem = _stem(selected);
    final clipProbe = probe;
    for (final mode in allDeriveModes) {
      final realPath = derivedPaths[mode];
      if (realPath != null && realPath.isNotEmpty) {
        versions[mode.wireName] = realPath;
      } else if (selected?.path != null && selected!.sample == false) {
        versions[mode.wireName] = selected!.path!;
      } else {
        versions[mode.wireName] = frameFlowOutputName(stem, mode);
      }
      if (clipProbe != null) {
        final secs = planner.planMode(mode, clipProbe).outputSeconds(clipProbe);
        if (secs != null && secs > 0.2) {
          durations[mode.wireName] = secs;
        }
      }
    }
    editor.loadVersions(versions, durations: durations);
  }

  void setHdr(bool value) {
    hdrOutput = value;
    notifyListeners();
  }

  void setSmoothSlowMotion(bool value) {
    smoothSlowMotion = value;
    notifyListeners();
  }

  void setAllowLongSmooth(bool value) {
    allowLongSmooth = value;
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

  void noteAgent(
    String text, {
    String? confirm,
    PendingAgentAction? action,
  }) {
    agentReply = text;
    pendingConfirm = confirm;
    pendingAction = confirm == null ? null : action;
    notifyListeners();
  }

  Future<void> startListening() async {
    final ready = await _speech.initialize();
    if (!ready) {
      noteTranscript('Speech recognition is not available.');
      return;
    }

    transcript = 'Listening…';
    agentReply = null;
    pendingConfirm = null;
    pendingAction = null;
    notifyListeners();

    await _speech.listen(
      onDevice: !cloudStt,
      onResult: (words, isFinal) {
        if (words.isNotEmpty) {
          transcript = words;
          notifyListeners();
        }
      },
    );
  }

  Future<void> stopListeningAndProcess() async {
    await _speech.stop();

    final userText = transcript ?? '';
    if (userText.isEmpty || userText == 'Listening…') {
      transcript = 'No speech detected.';
      notifyListeners();
      return;
    }

    try {
      final key = await secrets.readKey();
      if (key == null || key.isEmpty) {
        noteAgent(
          'No API key saved. Please set your OpenRouter key in Settings.',
        );
        return;
      }

      final session = AgentSession(
        editor: editor,
        limits: AgentLimits(
          spendCapEnabled: spendCap,
          monthlyCapUsd: monthlyCapUsd,
        ),
        transport: (messages) => _callOpenRouter(messages, key),
      );

      final result = await session.utter(userText);
      noteAgent(
        result.text,
        confirm: result.confirm,
        action: session.lastPendingAction,
      );
      await _speak(result.text);
    } catch (error) {
      noteAgent('Agent error: ${redactSecrets('$error')}');
    }
  }

  /// Executes the pending confirmable action (export, delete, or slow-effect)
  /// after the user explicitly taps the confirm button.
  Future<void> confirmPendingAction() async {
    final confirm = pendingConfirm;
    final action = pendingAction;
    if (confirm == null) return;

    pendingConfirm = null;
    pendingAction = null;
    notifyListeners();

    if (confirm == 'export') {
      final ok = await exportEdit();
      final reply = agentReply ?? (ok ? 'Exported edit.' : 'Export failed.');
      await _speak(reply);
      return;
    }

    if (confirm == 'delete') {
      final args = Map<String, Object?>.from(action?.arguments ?? const {});
      if (args['clip'] == null && editor.project.clips.isNotEmpty) {
        args['clip'] = editor.project.clips.first.id;
      }
      final outcome = runTool(
        name: 'delete',
        arguments: args,
        editor: editor,
        confirmed: true,
      );
      noteAgent(outcome.message);
      await _speak(outcome.message);
      return;
    }

    if (action != null) {
      final outcome = runTool(
        name: action.toolName,
        arguments: action.arguments,
        editor: editor,
        confirmed: true,
      );
      noteAgent(outcome.message);
      await _speak(outcome.message);
    }
  }

  Future<AgentReply> _callOpenRouter(
    List<Map<String, Object?>> messages,
    String apiKey,
  ) async {
    if (!isPinnedOpenRouterUrl(openRouterChatUrl)) {
      return const AgentReply(text: 'Invalid OpenRouter URL.');
    }

    final response = await _httpClient.post(
      Uri.parse(openRouterChatUrl),
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
        'HTTP-Referer': 'https://github.com/NoJuanNobody/FrameFlow',
        'X-Title': 'FrameFlow',
      },
      body: jsonEncode({
        'model': agentModel.isNotEmpty
            ? agentModel
            : 'anthropic/claude-3.5-sonnet',
        'messages': messages,
        'tools': agentToolSchemas,
        'max_tokens': 2000,
      }),
    );

    if (response.statusCode != 200) {
      return AgentReply(
        text: 'OpenRouter error: ${response.statusCode} ${response.body}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, Object?>;
    final choices = data['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      return const AgentReply(text: 'No response from model.');
    }

    final message = (choices.first as Map)['message'] as Map?;
    final content = message?['content'] as String? ?? '';
    final toolCalls = message?['tool_calls'] as List?;

    return AgentReply(
      text: content,
      calls:
          toolCalls?.map((call) {
            final callMap = call as Map;
            final fn = callMap['function'] as Map;
            final rawArgs = fn['arguments'];
            final parsedArgs = rawArgs is String
                ? Map<String, Object?>.from(jsonDecode(rawArgs) as Map)
                : Map<String, Object?>.from(rawArgs as Map? ?? const {});
            return ToolCall(
              id: callMap['id'] as String,
              name: fn['name'] as String,
              arguments: parsedArgs,
            );
          }).toList() ??
          const <ToolCall>[],
    );
  }

  Future<void> _speak(String text) async {
    final cleaned = text.replaceAll(RegExp(r'[*_`#]'), '');
    if (cleaned.trim().isEmpty) return;
    await _tts.speak(cleaned);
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
      (effects[mode] ?? const <EffectSpec>[])
          .where((effect) => effect.enabled)
          .length;

  FpsTierInfo? get tier => probe == null ? null : planner.assess(probe!);

  @override
  void dispose() {
    _speech.cancel();
    _tts.stop();
    if (_ownsHttpClient) _httpClient.close();
    final cap = capture;
    if (cap is PlatformMasterCapture) {
      cap.dispose();
    }
    super.dispose();
  }
}

String _stem(LibraryClip? clip) {
  final label = clip?.label ?? clip?.id ?? 'clip';
  final cleaned = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  return cleaned.isEmpty ? 'clip' : cleaned;
}

ClipProbe _probeFromMaster(CapturedMaster master) {
  return ClipProbe(
    frameRate: master.sourceFps,
    duration: master.duration,
    width: master.width,
    height: master.height,
    frameCount: master.sourceFps <= 0
        ? 0
        : (master.duration.inMilliseconds * master.sourceFps / 1000).round(),
  );
}
