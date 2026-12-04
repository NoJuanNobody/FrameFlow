# FrameFlow implementation plan — soundness and thoroughness review

> **Scope note:** This review evaluated the original Nov 4, 2026 Photos-import-only plan. FrameFlow has since been re-scoped to a **record-first** app launching on `RecordScreen` with in-app high-frame-rate camera recording (`720p@240`, `1080p@120/240`, `4K@60`), automatic 4-format derivation to the `FrameFlow` album, an in-app artifact viewer on `SavedScreen`, a pro mobile NLE `EditScreen`, smooth slow motion (`minterpolate`), Apple Vision / ML Kit Subject Segmentation background blur (failing clearly when unavailable), golden HLG/VFR/30 fps binary fixtures verified end-to-end with `ffprobe` (`test/export/golden_media_test.dart`), and a live voice agent with tap-to-confirm `export`/`delete`. Photos/Files import remains supported alongside camera capture (iCloud download progress was dropped in the record-first re-scope). See [README.md](../README.md) for current behavior.

Reviewed: /workspace/frameflow-plan.md (Nov 4, 2026). Package versions and ffmpeg filter capabilities were checked against pub.dev, the ffmpeg-filters docs and a local `ffmpeg -filters` (7.1.5) on Nov 4, 2026. Points marked **[verify]** are educated expectations. They weren't confirmed from a primary source and should be checked in the spike.

## Verdict
**Sound concept with a good architecture, but not ready to build as written.** The layering (a pure-Dart DerivePlanner/EDL, one TimelineController shared by the UI and the agent, and an undo stack) is right. Two issues would break the product or its release:
1. **Licensing contradiction.** The plan names `ffmpeg_kit_flutter_new` but says "use an LGPL build". That package *is* the Full-GPL variant, and its libx264 fallback is GPL too.
2. **Time-lapse math bug.** `setpts=N/8*PTS` slows the clip down instead of speeding it up.

There are also high-severity gaps in HDR/Dolby Vision handling, VFR normalization, iOS/Android background execution, and the original-file import on iOS. All are fixable, and the critical and high fixes have been applied to the plan.

## Strengths
- The core idea is correct. A 240 fps original contains every frame needed for 8× slow motion, 30 fps normal and time-lapse. Cinematic `tmix=frames=5` at 240 fps equals a 1/48 s (180° at 24 fps) shutter, because 5/240 = 1/48.
- DerivePlanner and EffectSpec are pure, unit-testable Dart. The EDL is JSON, and a single mutation point is shared by the UI and the agent, which also makes agent actions undoable.
- Effects save as extra `_fx` / `_edit` files, so the plain versions always survive.
- Each version can fail on its own. Saving is incremental. There are fps tiers with clear warnings.
- The agent design is good: schema-validated tool calls, confirm-first for destructive or slow actions, no hard-coded model, and on-device STT by default.
- The OpenRouter tool-calling format and endpoint are cited correctly.

## Gaps and fixes, ranked

### Critical
**C1. The ffmpeg package is GPL, which contradicts the "LGPL build" line and risks the App Store release.** pub.dev says `ffmpeg_kit_flutter_new` is "the Full GPL variant… an application that uses it is distributed under GPL 3.0". The LGPL option is `ffmpeg_kit_flutter_new_full` ("every library except the GPL codecs"). The planned `libx264` fallback (§5) is GPL and only ships in `-gpl` packages. (Source: https://pub.dev/packages/ffmpeg_kit_flutter_new, v4.6.8.)
*Fix:* depend on `ffmpeg_kit_flutter_new_full` (or `_min` plus the needed parts, after checking it includes zimg). Drop the libx264 fallback, and fall back to `h264_videotoolbox` / `h264_mediacodec`, or retry with lower settings, or fail that version cleanly. Add a license/NOTICE screen. Note that LGPL on iOS still requires users to be able to relink. Get a licensing decision before release (see open questions). Alternatively, open-source FrameFlow under GPL-3.0, since the repo is public anyway. Apple's terms are widely considered incompatible with GPL **[verify with counsel]**.

**C2. The time-lapse formula is inverted.** After `select=not(mod(n\,N))`, the frames keep their original timestamps. `setpts=N/8*PTS` with N≈120 (15× at 240→30) multiplies the duration by 15 instead of dividing it.
*Fix:* compute the output timestamps from the frame index: `select='not(mod(n\,N))',setpts=N/(30*TB)` where N = speed × src_fps / 30. Or use `setpts=(PTS-STARTPTS)/S,fps=30`. Add a unit test asserting output duration ≈ input/S. Use the same index-based PTS for slow motion (`setpts=N/(30*TB)` with no select). That is robust to VFR (see H2), unlike `setpts=8*PTS`.

### High
**H1. iOS import: "photo_manager provides the original file" is true only via `originFile`. Other getters export a composition and lose the 240 fps.** photo_manager's maintainers confirm that Slo-mo assets are `AVComposition` and that `.file` triggers an export. The original carries real-time playback with the high-fps frames (photo_manager issue #704). Exports of the "current" slo-mo version come out at about 30 fps (StackOverflow 53259203). Also, `originFile` of an *edited* video returns the unedited version (issue #1180).
*Fix:* always use `originFile` (or `loadFile(isOriginal: true)`). Probe the result and reject it with a clear message if it's under 100 fps when the asset's subtype says slow-mo. Note that the user's Slo-mo ramp and in-Photos trims are ignored, and tell the user. Use `PMProgressHandler` for iCloud downloads.

**H2. VFR is mentioned but not handled in the math.** iPhone Slo-mo originals can have non-constant frame timing **[verify on sample]**. `fps=30` drops and duplicates by timestamp, while `select/mod(n)` works by index, so the versions drift if the timing is uneven.
*Fix:* the probe should record `r_frame_rate`, `avg_frame_rate` and the frame count (`-count_frames`). The planner should use index-based PTS (C2) for slow motion and time-lapse, and `fps=` only for normal and cinematic. Add a `-fps_mode cfr` (or `-vsync cfr`) output. Add a VFR fixture to the tests.

**H3. HDR / Dolby Vision is under-specified.** iPhone HDR video is 10-bit HEVC HLG with Dolby Vision metadata **[verify with ffprobe on sample]**.
- ffmpeg re-encoding drops the DV RPU, so "keep HDR on iOS" really means HLG at best.
- `h264_videotoolbox` can't carry 10-bit, so H.264 output requires tone mapping.
- Many filters convert to 8-bit internally.
- `tonemap` needs float input and `zscale` for conversion (ffmpeg docs: "This filter expects data in single precision floating point… Another filter, such as zscale, is needed"). zimg is included only in the `_full` / `video` packages (pub.dev table).

*Fix:* the probe records `pix_fmt`, `color_primaries`, `color_transfer`, `color_space` and DV side data. Two paths:
- **HDR path:** iOS, HEVC, `-c:v hevc_videotoolbox -profile:v main10 -pix_fmt p010le`, explicit `-color_primaries bt2020 -color_trc arib-std-b67 -colorspace bt2020nc`, and the `hvc1` tag.
- **SDR path:** `zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable,zscale=t=bt709:m=bt709:r=tv,format=yuv420p`.

Default to the SDR path whenever lens or light effects are on, until the HDR effects have been tested. Add golden-frame tests for an HLG sample.

**H4. Background processing won't work as described on either OS.** iOS `beginBackgroundTask` gives only a short grace period, and `BGProcessingTask` runs at the system's discretion, so neither covers "keep encoding when I switch apps". On iOS 26+, `BGContinuedProcessingTask` exists for user-initiated long work **[verify: developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask]**. Android needs a foreground service. Android 15 added the `mediaProcessing` FGS type, which is time-limited **[verify: developer.android.com/develop/background-work/services/fgs/service-types]**.
*Fix:* make every job resumable per version. The planner output is deterministic, so a version can restart from scratch. Persist the queue. Use a short background task on iOS ≤18 and `BGContinuedProcessingTask` on 26+. Use a foreground service (dataSync/mediaProcessing) with a notification on Android. On return, show "Paused, tap to continue" for any version that didn't finish.

**H5. Filtergraph `enable=` windows: several planned filters don't support timeline editing.** From the local `ffmpeg -filters` (T flag): `v360`, `minterpolate`, `reverse`, `zscale` and `tonemap` lack timeline support. `vignette`, `eq`, `gblur`, `noise`, `rgbashift`, `chromashift`, `lenscorrection`, `vibrance`, `colortemperature`, `exposure`, `curves`, `colorbalance`, `unsharp`, `tmix`, `blend`, `maskedmerge` and `overlay` have it.
*Fix:* EffectSpec gets a `supportsTimeline` flag and a unit test per effect. Non-timeline effects (fisheye via v360, plus anything multi-branch) use `split → filter → overlay=enable='between(t,a,b)'` as the plan already says. Fisheye shouldn't use `enable` directly. Time ops (speed, reverse, minterpolate) must be per-clip only, never layer-windowed.

**H6. `reverse` buffers the entire clip in RAM.** The ffmpeg docs: "This filter requires memory to buffer the entire clip, so trimming is suggested." For example, a 10 s 1080p 240 fps clip is 2,400 frames × ~3.1 MB (yuv420p) ≈ 7.5 GB, which is impossible on a phone. "Chunks" is mentioned but not designed.
*Fix:* always reverse *after* retiming/downsampling to the output frame rate. Split into chunks of at most ~1–2 s at output resolution (segment encode → reverse each segment → concat in reverse order with `-f concat -c copy`). Put a hard cap on frames per chunk based on `width*height*1.5*frames < 512 MB`. Boomerang = forward + reversed chunks. Unit-test the chunk planner.

**H7. Agent tool-call safety and key handling need hardening.**
- `flutter_secure_storage` v10+ no longer uses EncryptedSharedPreferences, so the plan's text is out of date. It's now RSA-OAEP + AES-GCM ciphers, with an optional biometric mode (pub.dev, v11.2.0).
- There's no budget or loop limit. A model can loop on tool calls.
- `get_project` could leak file paths or names.
- Prompt injection isn't possible from video content today, but would be once titles or metadata are sent.

*Fix:*
- Use `AndroidOptions()` defaults, and on iOS set `KeychainAccessibility.first_unlock_this_device` (not synced).
- Set max tool-call rounds per utterance (e.g. 8) and max tokens per request, plus an optional monthly cost cap shown in Settings.
- `get_project` returns ids and params only.
- Every mutating tool runs through the same validators as the UI (ranges clamped by EffectSpec). `export` and `delete` always need a tap, never just a voice "yes".
- Send `HTTP-Referer`/`X-Title` headers only if desired. Never send the key anywhere but openrouter.ai, and pin the base URL in code.
- Redact `Authorization` in any HTTP logging interceptor.

**H8. Android source reality isn't covered.** Android has no Photos "Slo-mo original" concept. OEMs differ: some store true high-fps files, others store an already-retimed 30 fps playback file or keep high-fps data in proprietary form **[verify on Pixel/Samsung samples]**. Also, `READ_MEDIA_VISUAL_USER_SELECTED` (Android 14 partial access) must be declared (photo_manager README).
*Fix:* add an Android spike in build step 3 with Pixel and Samsung slow-motion files. Trust the probe's real fps, not the OEM label. Declare `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED` and `READ_EXTERNAL_STORAGE maxSdkVersion=32`. For gal, add `WRITE_EXTERNAL_STORAGE maxSdkVersion=29` and `requestLegacyExternalStorage` (gal README says it's required for API ≤29). The plan's "no extra permission on Android 10+" is wrong for API 29 with gal.

### Medium
- **M1. Audio.** Slo-mo originals' audio plays in real time, so the normal version keeps it unchanged. Specify:
  - AAC 48 kHz re-encode.
  - `atempo` limits: newer ffmpeg accepts 0.5–100, so chain for factors below 0.5.
  - Muting rules for slow motion, time-lapse and reverse.
  - Use `-shortest` and `apad` to avoid A/V length mismatch.
  - Concat in the timeline needs matching audio streams, so insert `anullsrc` for muted clips.
- **M2. Storage check.** "~10× source" isn't derived. Estimate from bitrate × output duration per version: slow motion is 8× longer at ~20 Mbps, so a 10 s clip gives 80 s ≈ 200 MB. Use `getFreeDiskSpace` via a platform channel. Clean up the temp copy and outputs on cancel or crash at next launch.
- **M3. Thermal and performance.** Encoding 240 fps 1080p decode plus filters will throttle. On iOS, listen to `ProcessInfo.thermalState` (platform channel) and pause the next version at `.serious`. Run one ffmpeg session at a time (already in the plan). Use `-threads` tuned per device. Run `tmix`/blur filters at output resolution after downscaling where possible.
- **M4. Hardware decode.** The plan sets hardware *encode* but not decode. Add `-hwaccel videotoolbox` on iOS. Note that frames then need `hwdownload` or software filtering, which costs memory bandwidth, so benchmark both. On Android, ffmpeg's `hevc_mediacodec` decoder exists, but 10-bit support varies by device **[verify]**.
- **M5. `minterpolate` is very slow** (single-threaded and computationally heavy; no T/S flags locally). Treat smooth mode as a ≤5 s clip with a warning, or cap the output.
- **M6. Lens filter notes.**
  - `lenscorrection` (k1/k2) is correct for barrel/pincushion. It's not a true fisheye.
  - `v360=input=flat:output=fisheye` is valid (both formats are in the docs). It needs `ih_fov/iv_fov` set to the source FOV (~70° iPhone main, **[verify]**) and `d_fov` for strength.
  - `chromashift` shifts chroma planes in YUV. `rgbashift` needs RGB, so it costs a format conversion. Prefer `chromashift`.
  - `vignette` lacks slice threading (T.. flag), so it's slower.
  - Lens flare and light-leak assets need licensing.
- **M7. Preview.** Flutter fragment shaders can't sample a `video_player` texture directly in a standard way **[verify for current Flutter]**. Plan instead to grab frames to an `ui.Image`, or to use the proxy render path as the default for effects.
- **M8. Testing.** Add golden-video tests with `tools/derive.sh` on CI (Linux ffmpeg): duration, frame count, fps and color tags checked with ffprobe for each version, on fixtures (240 fps SDR, 240 fps HLG, 120 fps, 30 fps, VFR, rotated, iCloud-only mocked). Add integration tests with `integration_test` on a device farm or local devices. Add agent tests that replay recorded tool-call JSON against TimelineController.

### Low
- **L1. CI.** Add `dart format --set-exit-if-changed`, a build of the iOS app (`flutter build ios --no-codesign` on macos-latest) and an Android APK, plus dependency license checks. Cache pub.
- **L2. Repo layout.** Add `test/fixtures/` (small clips, Git LFS), `tools/`, `docs/` (filming guide, licenses) and `design/`.
- **L3. Accessibility.** Add Semantics labels on all big buttons and the progress announcements (live region). Respect Dynamic Type/fontScale and reduced motion. Keep the red accent `#E5302A` with text on dark at at least 4.5:1 contrast **[check]**. Give captions/transcript chips for agent speech, offer haptics on completion, and support VoiceOver/TalkBack ordering on the timeline. Provide a non-drag alternative for trimming (numeric nudge buttons).
- **L4. speech_to_text.** Android recognition may be network-based and rate-limited (README). iOS on-device recognition isn't guaranteed for all locales. Show the fallback state, and set `listenFor`/`pauseFor`.
- **L5. iOS keys.** Add `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`, `NSPhotoLibraryUsageDescription` and `NSPhotoLibraryAddUsageDescription` (gal requires Add, and Usage for albums). Add `PHPhotoLibraryPreventAutomaticLimitedAccessAlert` if you handle limited access yourself.
- **L6.** Rotation: keep the `rotate`/displaymatrix and test portrait clips. Add file naming collision handling (timestamp suffix).

## Stretch goal: DSLR footage support
**Scope:** ProRes 422/4444 (.mov), ProRes RAW, BRAW, CinemaDNG, 4K–8K, and 10-bit 4:2:2 H.264/H.265 from mirrorless/DSLR cameras.

- **The main risk is mobile decode performance, not the frame-sampling logic.** DerivePlanner works from the frame index and frame rate, so it is format-agnostic. All the work is in the decoder, proxy and performance layer.
- **ProRes:** hardware ProRes decode exists only on some recent Apple silicon. iPhones that can record ProRes (13 Pro and later) have media engines with ProRes support **[verify per model]**. On Android, ffmpeg decodes ProRes in software only (`prores` decoder), so expect far below real time at 4K.
- **10-bit 4:2:2 H.264/HEVC** (common on Sony/Canon/Panasonic) is often *not* hardware-decodable on phones, which mostly decode 4:2:0 **[verify per SoC]**. It falls back to software decode, which is slow and hot.
- **RAW (ProRes RAW, BRAW, CinemaDNG):** these need debayering and vendor SDKs. ffmpeg has no ProRes RAW or BRAW decoder in the standard builds **[verify against current ffmpeg 8.x]**. CinemaDNG is image sequences. **Treat RAW as out of scope.**
- **Resolution:** 8K frames are 16× the pixels of 1080p. Memory per frame for 10-bit 4:2:2 at 8K is ~200 MB, so `tmix` / `reverse` buffers explode.
- **Recommended approach:**
  1. **Early spike before committing:** take one real sample of each target (ProRes 422 HQ 4K, 10-bit 4:2:2 HEVC 4K, H.264 4:2:2 4K, plus one high-fps 4K/120). On an iPhone 15 Pro, an older iPhone, a Pixel and a Samsung, measure decode fps, peak memory, temperature and battery drain with `ffmpeg -benchmark -i sample -f null -`. Use clear go/no-go thresholds (e.g. at least 0.5× real time decode and no thermal shutdown within 2 min).
  2. **Proxy/transcode on import:** downscale to 1080p (or 4K on capable devices), convert to 8-bit or 10-bit 4:2:0 HEVC, and keep the high frame rate. Run the existing pipeline on the proxy. Optionally re-render the final at full resolution only on capable devices.
  3. **Import from Files**, not just Photos. DSLR clips usually arrive via the Files app, USB-C or SD readers. Use `file_picker` / a document picker (iOS UIDocumentPicker, Android SAF; ffmpeg_kit supports SAF URIs per pub.dev).
  4. **Probe guards:** add a codec/profile/chroma whitelist and a size/duration cap, and a "this file needs converting first (≈N min)" warning.
  5. Color: DSLR log profiles (S-Log3, C-Log, V-Log) need a LUT (`lut3d`) to look normal. Make it an optional "Log → Rec.709" toggle.

**Recommendation:** don't promise DSLR support until the spike passes. If it passes, ship non-RAW DSLR as "Import from Files (beta)" using the proxy path.

## Open questions
1. Licensing: go LGPL (`_full`, no x264) and accept the relink obligations, or open-source FrameFlow under GPL and skip the App Store? Does Alejandro want a legal review?
2. Should the user's Slo-mo ramp and trim from Photos be respected? (`originFile` ignores them.) Or always start from the raw 240 fps original?
3. HDR output: keep HLG on iOS when there are no effects, or always output SDR for simplicity and compatibility?
4. Which Android devices are target references, and what do their slow-motion files actually contain (spike)?
5. Should the agent's default STT be on-device only, or allow cloud? Should there be a monthly spend cap?
6. What's the minimum iOS version (`BGContinuedProcessingTask` needs iOS 26) and minimum Android API (ffmpeg_kit needs API 24, iOS 14)?
7. Lens flare and light-leak assets: make our own or license them?
8. DSLR: which cameras and codecs does Alejandro actually shoot? Can he supply sample files for the spike?

## Sources
- ffmpeg_kit_flutter_new (license, variants, zimg/VideoToolbox, SAF): https://pub.dev/packages/ffmpeg_kit_flutter_new
- photo_manager docs (originFile, iCloud, permissions): https://pub.dev/packages/photo_manager · https://pub.dev/documentation/photo_manager/latest/
- Slo-mo as AVComposition: https://github.com/fluttercandies/flutter_photo_manager/issues/704 · edited originFile: https://github.com/fluttercandies/flutter_photo_manager/issues/1180 · exported fps: https://stackoverflow.com/questions/53259203
- gal setup: https://pub.dev/packages/gal · flutter_secure_storage v10+ Android ciphers: https://pub.dev/packages/flutter_secure_storage · speech_to_text limits: https://pub.dev/packages/speech_to_text
- ffmpeg filters (reverse memory warning, tmix, v360 formats, tonemap/zscale, exposure, colortemperature, timeline editing): https://ffmpeg.org/ffmpeg-filters.html. The timeline-support flags come from a local `ffmpeg -filters` (7.1.5).
- OpenRouter tool calling (as cited in the plan): https://openrouter.ai/docs/guides/features/tool-calling
