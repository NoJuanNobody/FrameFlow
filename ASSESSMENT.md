# FrameFlow Project Assessment
**Date:** December 3, 2026  
**Reviewer:** Cloud Agent a8d4

> **Update (`feat/camera-capture-and-stubs`):** This assessment was originally written against the pre-camera Photos-import-only snapshot. The following capabilities have since been implemented and supersede the earlier stub findings below:
> - **Record-first in-app camera (`RecordScreen`):** Launches on `RecordScreen` with high-frame-rate capture (`720p@240`, `1080p@120/240`, `4K@60`) feeding directly into automatic 4-format derivation (Slow Motion, Normal, Time-lapse, Cinematic) to the `FrameFlow` album, while keeping Photos/Files import available.
> - **In-app artifact viewer (`SavedScreen`):** Mode switcher and descriptions for inspecting derived clips directly in-app.
> - **Pro mobile NLE (`EditScreen`):** Stationary playhead, zoomable time ruler, bracket trim handles, and full interactive timeline editing.
> - **Resolved stubs & test fixtures:** Live voice agent (`speech_to_text`, `flutter_tts`, OpenRouter HTTP with tap-to-confirm `export`/`delete`), smooth slow motion (`minterpolate` Settings toggles), Apple Vision / ML Kit Subject Segmentation background blur (fails clearly when unavailable; center mask removed), and golden binary fixtures (`test/fixtures/golden_hlg_10bit.mp4`, `golden_vfr.mp4`, `golden_30fps_low.mp4`) verified end-to-end with `ffprobe` in `test/export/golden_media_test.dart`. iCloud download progress (AI-278) was dropped and removed per the record-first re-scope.

## Part 1: Plain-Language Walkthrough — Where FrameFlow Stands

### What is Built and Works

**Core Derivation Engine (Complete ✓)**
- The derive planner calculates all four versions (slow motion, normal, time-lapse, cinematic) from a probed video file
- Frame rate tier detection works: 240+ fps = full 8× slow-mo, 120 fps = 4×, 60 fps = 2× with warning, 30 fps and below = slow-mo off
- Index-based timestamps for slow motion (`setpts=N/(30*TB)`) and time-lapse avoid VFR drift
- Automatic time-lapse speed (~15×, min 2 seconds output) is calculated correctly
- HDR detection from probe data (HLG, Dolby Vision, 10-bit pixel formats)
- VFR detection compares nominal vs average frame rate
- Photos slo-mo originals under 100 fps are rejected with a clear message
- All derivation math is unit tested (67+ passing tests)

**FFmpeg Integration (Complete ✓)**
- Hardware encoder selection: `h264_videotoolbox`/`hevc_videotoolbox` on iOS, `h264_mediacodec`/`hevc_mediacodec` on Android
- LGPL `ffmpeg_kit_flutter_new_full` package is correctly used (no GPL libx264)
- Fallback to mpeg4 when hardware encoding fails
- Two-path HDR handling: HLG 10-bit HEVC for iOS with no effects, tone mapping to SDR otherwise
- Progress reporting from FFmpegKit statistics
- Cancellation support
- Desktop shell-out runner for CLI testing

**Effects System (Complete ✓)**
- All 14 lens effects implemented with filters:
  - Fisheye (`v360`), vignette, film grain, RGB split (`chromashift`)
  - Bloom, halation, tilt-shift (all via split/blur/blend graphs)
  - Anamorphic 2.39:1 crop/bars, barrel warp (`lenscorrection`)
  - Light leaks, lens flare (both procedural `geq`, no licensed assets)
  - Motion blur (`tmix`), soft edges, background blur (Apple Vision / ML Kit Subject Segmentation; fails clearly when unavailable)
- All time effects: slow down, speed up, time stretch, reverse, boomerang
- Full light editor with 10 adjustment controls (brightness, contrast, saturation, exposure, highlights, shadows, warmth, tint, vibrance, sharpness)
- Effect chain ordering: time → lens → light
- Timeline windowing: `enable='between(t,a,b)'` for compatible filters, split/overlay for v360/minterpolate/reverse
- Audio handling: `atempo` chaining, muting rules for reverse and <0.5× speeds
- Effects compile to filter_complex graphs correctly
- Effect presets ("Dreamy slow-mo" example)
- All effect filters unit tested

**Chunked Reverse (Complete ✓)**
- Memory-safe reverse planner breaks clips into <512 MB, <2 second chunks
- Processes after retiming to output frame rate
- Boomerang mode (forward + reversed chunks)
- Unit tested

**Edit Timeline (Complete ✓)**
- JSON edit decision list with clips and layers
- Undo/redo stack (unlimited for session)
- Timeline operations: split, trim, nudge, move, speed, reverse
- Layer system for effects with start/end times
- Filter graph generation from EDL
- `TimelineEditor` as single mutation point (UI and agent both use it)
- Unit tested with golden graph outputs

**UI Screens (Complete ✓)**
- **Pick:** Choose from Photos button, 2×3 recent grid with fps tags and duration
- **Creating:** Source card + 4 version tiles with progress/status, Effects button on each tile
- **Saved:** Four rows, "Choose Another Video" button, Edit button
- **Edit:** Preview area, clip track, layer timeline, tool bar (Speed, Reverse, Lens, Light, Split, Trim), Undo/Redo buttons, Export button
- **Effects Sheet:** Three sections (Lens, Time, Light) with toggles and controls
- **Voice Sheet:** Push-to-talk mic button, transcript and reply chips, tap-to-confirm UI
- **Settings:** API key entry, model name, HDR switch, cloud STT toggle, spend cap controls
- **Guide:** Filming tips
- Dark theme with #E5302A red accent, 56px minimum tap targets

**Photos Integration (Complete ✓)**
- Always uses `loadFile(isOrigin: true)` to get the unprocessed original file
- Re-probes the file and rejects slo-mo assets under 100 fps
- Ramp notice displayed: "Photos slo-mo ramps and trims are ignored"
- Sample clips shown when library is empty or access denied

**Gallery Saving (Complete ✓)**
- Saves each version as it finishes (incremental)
- File naming: `FrameFlow_<clip>_<version>.mp4`, `_fx` suffix for effects
- Uses `gal` package to save to a "FrameFlow" album
- Handles permission denial gracefully

**Job Queue & Persistence (Complete ✓)**
- Each version is a separate job that can fail independently
- Queue persists to app support directory
- Resumes after kill: unfinished versions show "Paused — tap to continue"
- Checkpoint system tested

**Background Processing (Complete ✓)**
- iOS: `beginBackgroundTask` for short grace period, `BGContinuedProcessingTask` on iOS 26+
- Android: foreground service with notification (`dataSync`, `mediaProcessing` on API 35)
- Platform channels: `MethodChannelProcessingSession`

**Voice Agent Architecture (Complete ✓)**
- OpenRouter chat completions with tool calling
- 12 tools: `get_project`, `undo`, `redo`, `trim`, `split`, `move`, `reverse`, `speed`, `add_layer`, `set_effect`, `export`, `delete`
- Schema validation of tool arguments
- Confirm-first for `export` and `delete` (voice "yes" is not enough)
- Max 8 tool-call rounds per utterance
- Secret redaction in logs (`redactSecrets`)
- OpenRouter URL pinning
- Key storage with `flutter_secure_storage` (iOS keychain, Android RSA-OAEP + AES-GCM)
- Monthly spend cap (off by default)
- `get_project` returns ids and params only, never file paths
- All agent tool checks unit tested

**CLI Tool (Complete ✓)**
- `tools/derive.sh` and `bin/derive.dart`
- Accepts `--fps`, `--mode`, `--lapse`, `--dry-run`, `--out`
- Defaults: `--lapse 8` for CLI (phone uses automatic ~15×)
- Probe → plan → ffmpeg command generation
- Tested on desktop

**Testing (Complete ✓)**
- 69 unit tests, all passing
- Coverage: planner, sampling, effects, ffmpeg commands, edit graph, reverse chunks, job queue, agent tools, probe parsing, gallery saver, encoder selection
- Widget tests for pick/creating/saved/edit flow
- End-to-end golden media tests (`test/export/golden_media_test.dart`) with `ffprobe` over `test/fixtures/golden_hlg_10bit.mp4`, `golden_vfr.mp4`, and `golden_30fps_low.mp4`

### What Was Previously Stubbed (Now Resolved vs. Remaining)

**1. iCloud Download Progress (AI-278) — Dropped per Record-First Re-Scope**
- Dropped and removed as part of the record-first re-scope. Photos import still uses `loadFile(isOrigin: true)` without an iCloud progress bar.

**2. Edit Preview: Sample Clips Have Nothing to Play — Intentional Limitation**
- **Status:** Complete for real files; sample clips remain UI-only plans with no media file to proxy-render.

**3. Live Voice Agent (STT, TTS, OpenRouter HTTP) — Resolved ✓**
- Live `speech_to_text` push-to-talk recognition, `flutter_tts` spoken responses, and OpenRouter HTTP chat-completions tool execution are now connected, with tap-to-confirm enforced for `export` and `delete`.

**4. Smooth Slow Motion (`minterpolate`) — Resolved ✓**
- Settings toggles for `"Smooth mode (frame interpolation)"` and `"Allow smooth mode on longer clips"` wire into `DerivePlanner` so 30 fps clips can derive smooth slow motion via `minterpolate`.

**5. Subject-Segmented Background Blur — Resolved ✓**
- Uses on-device subject segmentation (Apple Vision on iOS, ML Kit Subject Segmentation on Android) and fails clearly when segmentation is unavailable (the center mask was removed).

**6. Golden HLG, VFR, and 30 fps Media Fixtures — Resolved ✓**
- Binary fixtures (`test/fixtures/golden_hlg_10bit.mp4`, `golden_vfr.mp4`, `golden_30fps_low.mp4`) are now in the repo and verified end-to-end with `ffprobe` in `test/export/golden_media_test.dart`.

### What is Not Built (Out of Scope per Plan)

- **DSLR footage support** (ProRes, 4K+, 10-bit 4:2:2): stretch goal, needs spike (§11 in plan)
- **Cloud transcription**: STT/TTS are on-device only by default; cloud transcription is a settings toggle but not wired up
- **Keyframes and speed ramps**: edit timeline works, but keyframe animation is a later phase (plan §4c)
- **Licensed overlay assets**: light leaks and lens flare use procedural `geq`, no bundled clips
- **Device farm integration tests**: no device farm tests yet (golden binary media tests now run in `test/export/golden_media_test.dart`)
- **iOS 26 `BGContinuedProcessingTask`**: code exists but can't be tested without iOS 26 device

### Technical Health

**Passes:**
- ✓ All 69 unit tests pass
- ✓ Flutter analyze clean except for 20 deprecation warnings (`package:flutter/material.dart` → `package:material_ui/material_ui.dart` in Flutter 3.50)
- ✓ No GPL code (LGPL ffmpeg_kit_flutter_new_full)
- ✓ Correct license files (LICENSE is MIT)

**Architecture:**
- ✓ Clean separation: pure Dart `DerivePlanner` / `EffectSpec` / `EditProject`, UI in features/, runner abstraction
- ✓ Single mutation point (`TimelineEditor`) shared by UI and agent
- ✓ Undo/redo stack
- ✓ Testable agent tool validation

**Performance Considerations (Not Measured):**
- Reverse memory cap (512 MB per chunk) is conservative
- HDR tone mapping with `zscale` is expensive
- `minterpolate` is very slow (single-threaded)
- No thermal throttling checks (plan mentions `ProcessInfo.thermalState` for iOS)

---

## Part 2: Plan vs Code Review — Matches, Divergences, Gaps

### Critical Plan Fixes Applied ✓

**C1. Licensing (FIXED ✓)**
- ✅ **Plan required:** `ffmpeg_kit_flutter_new_full` (LGPL, no libx264)
- ✅ **Code uses:** `pubspec.yaml` has `ffmpeg_kit_flutter_new_full: ^2.5.3`
- ✅ **No GPL fallback:** `encoders.dart` uses `h264_videotoolbox` / `h264_mediacodec`, fallback is `mpeg4`, never `libx264`
- ✅ **Licenses screen exists:** `AppPage.licenses` in `flow_model.dart`, `LicensesScreen` in features/

**C2. Time-Lapse and Slow-Motion Timestamps (FIXED ✓)**
- ✅ **Plan required:** Index-based `setpts=N/(30*TB)` for slow motion and time-lapse
- ✅ **Code uses:** `sampling.dart` has `setpts=N/(30*TB)` formula
- ✅ **Unit tested:** `planner_test.dart` verifies `outputDurationSeconds` matches expected slow/fast factors
- ✅ **Normal/cinematic use `fps=`:** `ffmpeg_command.dart` uses `fps=30` for normal, `fps=24` for cinematic

### High-Severity Plan Fixes Applied ✓

**H1. iOS Import (FIXED ✓)**
- ✅ **Plan required:** Always use `originFile` / `loadFile(isOrigin: true)`
- ✅ **Code uses:** `photos.dart` line 37: `final file = await asset.loadFile(isOrigin: true);`
- ✅ **Re-probes and rejects:** `photos.dart` line 40: `probeMediaFile()`, then `slowMotionImportError()` check in `flow_model.dart`
- ✅ **Ramp notice:** `planner.dart` line 138: `const photosRampNotice`, displayed in `pick_screen.dart`

**H2. VFR Handling (FIXED ✓)**
- ✅ **Plan required:** Probe records `r_frame_rate`, `avg_frame_rate`, frame count
- ✅ **Code parses both:** `photos.dart` lines 79-91 parse `avg_frame_rate` and `r_frame_rate`
- ✅ **Index-based PTS:** `sampling.dart` and `ffmpeg_command.dart` use frame-index formulas for slow/timelapse
- ✅ **CFR output:** `ffmpeg_command.dart` line 46: `'-fps_mode', 'cfr'`
- ✅ **VFR test fixture verified:** `test/fixtures/golden_vfr.mp4` verified end-to-end with `ffprobe` in `test/export/golden_media_test.dart`

**H3. HDR / Dolby Vision (FIXED ✓)**
- ✅ **Probe records HDR tags:** `photos.dart` lines 100-108 detect Dolby Vision, `ClipProbe` has `pixFmt`, `colorTransfer`, `colorPrimaries`
- ✅ **Two paths exist:**
  - HDR path: `ffmpeg_command.dart` lines 101-109: `hevc_videotoolbox`, `main10`, `p010le`, `arib-std-b67`, `hvc1` tag
  - SDR path: `ffmpeg_command.dart` lines 92-99: `zscale`, `tonemap=hable`, `format=yuv420p`
- ✅ **Effects force SDR:** `ffmpeg_command.dart` line 86: `enabledEffects.isNotEmpty` triggers tone mapping
- ✅ **Golden HLG tests verified:** `test/fixtures/golden_hlg_10bit.mp4` verified end-to-end with `ffprobe` in `test/export/golden_media_test.dart`

**H4. Background Processing (FIXED ✓)**
- ✅ **Queue persistence:** `checkpoint.dart` saves `DeriveCheckpoint` to app support, `FlowModel` restores on init
- ✅ **iOS background task:** `processing_session.dart` lines 51-74: `beginBackgroundTask` + `BGContinuedProcessingTask` on iOS 26
- ✅ **Android foreground service:** `processing_session.dart` lines 36-49: `startForegroundService`, notification with `dataSync` / `mediaProcessing`
- ✅ **Resumable jobs:** `job_queue.dart` tracks per-version status, `JobStatus.paused` shown in UI

**H5. Timeline Windowing (FIXED ✓)**
- ✅ **`supportsTimeline` check:** `effects.dart` line 780: `effectSupportsTimeline()` returns false for fisheye, reverse, smooth slow-down
- ✅ **Split/overlay fallback:** `effects.dart` lines 793-805: `windowedEffect()` uses `split→filter→overlay=enable=` for non-timeline effects
- ✅ **Unit tested:** `effects_test.dart` line 62: "v360, minterpolate, and reverse do not use enable="

**H6. Reverse Memory Safety (FIXED ✓)**
- ✅ **Chunk planner exists:** `reverse_chunks.dart` calculates chunk size from `width × height × 1.5 × frames < 512 MB` and <2 seconds
- ✅ **Processes after retiming:** Plan mentions this, code in `reverse_chunks.dart` works on output frame rate
- ✅ **Unit tested:** `reverse_chunks_test.dart` lines 5-24 verify chunk boundaries and concat order

**H7. Agent Safety (FIXED ✓)**
- ✅ **Storage:** `secret_store.dart` uses `flutter_secure_storage` with default Android ciphers (RSA-OAEP + AES-GCM), iOS `first_unlock_this_device`
- ✅ **Secret redaction:** `agent.dart` line 54: `redactSecrets()` strips Bearer tokens and Authorization headers
- ✅ **URL pinning:** `agent.dart` line 7: `const openRouterChatUrl`, line 64: `isPinnedOpenRouterUrl()`
- ✅ **Max rounds:** `agent.dart` line 9: `const maxToolRounds = 8`
- ✅ **Confirm-first:** `agent.dart` lines 219, 230: `export` and `delete` require `confirmed: true`, UI shows "Tap to confirm"
- ✅ **`get_project` sanitized:** `edit_project.dart` line 180: `toAgentView()` returns ids and params, no file paths
- ✅ **Spend cap:** `flow_model.dart` lines 78-80: `spendCap`, `monthlyCapUsd` toggles (off by default)

**H8. Android Permissions (FIXED ✓)**
- ✅ **Declared:** Android manifest has `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED`, `READ_EXTERNAL_STORAGE maxSdkVersion=32`, `WRITE_EXTERNAL_STORAGE maxSdkVersion=29`, `requestLegacyExternalStorage`
- ✅ **Probe trusted:** `photos.dart` line 40: `probeMediaFile()` reads actual fps from file, doesn't trust OEM labels

### Matches: Plan Sections Fully Implemented ✓

| Plan Section | Status | Evidence |
|--------------|--------|----------|
| §2 Architecture | ✅ Complete | All services exist: `PhotosSource`, `ClipProbe`, `DerivePlanner`, `FfmpegRunner`, `GallerySaver`, `ProcessController` (as `FlowModel`), `EditProject`, `TimelineEditor`, `UndoStack`, `SecretStore`, `VoiceService` skeleton, agent tools |
| §3 Importing from Photos | ✅ Complete | `photos.dart` uses `loadFile(isOrigin: true)`, re-probes file, rejects slo-mo <100 fps |
| §4 Version Derivation Math | ✅ Complete | `sampling.dart` and `planner.dart` implement all four modes with correct formulas |
| §4b Effects Framework | ✅ Complete | All 14 lens, 4 time, 10 light effects implemented and tested |
| §4c Edit Timeline | ✅ Complete | JSON EDL, undo/redo, timeline ops, filter graph generation |
| §4d Agent Architecture | ✅ Complete | Tool set, schema validation, confirm-first, secret redaction, spend cap (needs wiring) |
| §5 Encoding | ✅ Complete | Hardware encoders, LGPL kit, HDR paths, fallback to mpeg4 |
| §6 Gallery Saving | ✅ Complete | Incremental saves, file naming, `gal` integration, album creation |
| §7 UI Screens | ✅ Complete | Pick, Creating, Saved, Edit, Effects sheet, Voice sheet, Settings, Guide all exist |
| §8 FPS Tiers | ✅ Complete | 240+, 120, 60, 30 fps tiers with correct warnings and slow-mo factors |
| §9 Build Order | ✅ Followed | Repo → UI → Photos → Probe → Planner → Runner → Gallery → Effects → Edit → Agent (agent needs wiring) |

### Divergences: Code Differs from Plan

None. The implementation follows the plan and applies all review fixes.

### Gaps: Plan Requirements Status (Updated)

| Plan Requirement | Status | Notes |
|------------------|--------|-------|
| Record-first HFR camera (`RecordScreen`) | ✅ Complete | `720p@240`, `1080p@120/240`, `4K@60` capture → 4-format derivation |
| §3 iCloud download progress (AI-278) | ➖ Dropped | Dropped and removed per record-first re-scope |
| §4b Smooth slow-motion (`minterpolate`) | ✅ Complete | Settings toggles wire into `DerivePlanner` |
| §4b Background blur segmentation | ✅ Complete | Apple Vision (iOS) / ML Kit Subject Segmentation (Android); fails clearly when unavailable |
| §4c Pro mobile NLE `EditScreen` | ✅ Complete | Stationary playhead, zoomable ruler, bracket trim handles |
| §4d Voice STT/TTS & OpenRouter HTTP | ✅ Complete | Live `speech_to_text`, `flutter_tts`, OpenRouter HTTP, tap-to-confirm `export`/`delete` |
| `SavedScreen` artifact viewer | ✅ Complete | In-app viewer with mode switcher and descriptions |
| Golden HLG / VFR / 30 fps tests | ✅ Complete | `test/fixtures/golden_hlg_10bit.mp4`, `golden_vfr.mp4`, `golden_30fps_low.mp4` verified with `ffprobe` in `test/export/golden_media_test.dart` |

---

## Part 3: Historical Stub Audit (Resolved on `feat/camera-capture-and-stubs`)

The earlier stub audit captured the pre-camera snapshot. Live voice STT/TTS/OpenRouter HTTP, smooth slow motion toggles, Apple Vision / ML Kit Subject Segmentation (with the center mask removed), and golden HLG/VFR/30 fps binary media tests have since been implemented; iCloud download progress (AI-278) was dropped and removed per the record-first re-scope. Remaining intentional limitations are:

- **Edit preview on sample clips:** Sample clips have no underlying media file to proxy-render.
- **Cloud transcription:** Remains off by default in Settings.

---

## Summary: Implementation Status

| Category | Status | Notes |
|----------|--------|-------|
| In-App HFR Camera (`RecordScreen`) | ✅ Complete | `720p@240`, `1080p@120/240`, `4K@60` record-first launch |
| Core Derivation | ✅ Complete | 4-format derivation (Slow Motion, Normal, Time-lapse, Cinematic) |
| Effects System | ✅ Complete | All 14 lens effects including Apple Vision / ML Kit Subject Segmentation background blur |
| Smooth Slow-Mo | ✅ Complete | `minterpolate` with Settings toggles |
| Pro Mobile NLE (`EditScreen`) | ✅ Complete | Stationary playhead, zoomable ruler, bracket trim handles (keyframes future) |
| Saved Artifact Viewer (`SavedScreen`) | ✅ Complete | In-app playback with mode switcher and descriptions |
| Live Voice Agent | ✅ Complete | `speech_to_text`, `flutter_tts`, OpenRouter HTTP, tap-to-confirm `export`/`delete` |
| Photos Import | ✅ Complete | `loadFile(isOrigin: true)` (iCloud progress UI dropped per record-first re-scope) |
| Gallery Save | ✅ Complete | Incremental saves to `FrameFlow` album |
| Background Processing | ✅ Complete | iOS background tasks + Android FGS + persisted queue |
| Testing | ✅ Complete | Unit, widget, and end-to-end `ffprobe` golden media tests (`test/export/golden_media_test.dart`) |

**Remaining optional future-phase features:** Keyframes, DSLR ProRes spike, cloud transcription, and device farm integration tests.
