# FrameFlow implementation plan

> **Update (record-first re-scope):** FrameFlow now launches directly on `RecordScreen` with in-app high-frame-rate camera capture (`720p@240`, `1080p@120/240`, `4K@60`), automatically derives Slow Motion / Normal / Time-lapse / Cinematic versions into the `FrameFlow` album, includes an in-app artifact viewer on `SavedScreen`, and provides a pro mobile NLE `EditScreen` (stationary playhead, zoomable ruler, bracket trim handles), smooth slow motion (`minterpolate`), Apple Vision / ML Kit Subject Segmentation background blur (failing clearly when unavailable), golden HLG/VFR/30 fps media fixtures (`test/export/golden_media_test.dart`), and a live voice agent with tap-to-confirm `export`/`delete`. Photos and Files import remain supported as a secondary entry point (iCloud download progress was dropped in the record-first re-scope). See [README.md](../README.md) for current shipped behavior.

FrameFlow turns one high-frame-rate video—recorded directly in-app on `RecordScreen` or imported from Photos/Files—into four new videos: slow motion, normal speed, time-lapse, and cinematic. It saves all four to the `FrameFlow` album automatically. The app is built in Flutter for iOS and Android.

## 1. Repo and project setup
- Create a public `FrameFlow` repo under NoJuanNobody on GitHub and push the current build, including `design/` with `frameflow.figcraft` and the PNGs.
- Flutter stable, with these folders: `lib/app`, `lib/features/{pick,process,saved}`, `lib/services`, `lib/derive`.
- Packages:
  - `photo_manager` to read the library and get the original file
  - `ffmpeg_kit_flutter_new` (a maintained fork, because the original ffmpeg_kit was retired) for probing and encoding
  - `gal` to save videos
  - `flutter_riverpod` for app state
  - `video_player` for the Edit screen preview
  - `flutter_secure_storage`, `speech_to_text`, `flutter_tts` and `http` for the optional AI agent
- Use an LGPL build of ffmpeg so the app can go on the App Store. **Review fix C1: `ffmpeg_kit_flutter_new` is the Full-GPL variant; use `ffmpeg_kit_flutter_new_full` (LGPL, no x264) instead — see Review fixes.**
- Add GitHub Actions to run `flutter analyze` and `flutter test` on every push.

## 2. Architecture
- **MediaLibraryService** lists recent videos, gets thumbnails and fetches the original file.
- **ProbeService** reads each clip's frame rate, resolution, length, rotation and color format. Results are cached by clip.
- **DerivePlanner** is plain Dart with no device code. It takes the clip info and works out the ffmpeg settings for each version. All the math is unit-tested here.
- **FfmpegRunner** runs one job at a time and reports progress and cancellation.
- **GallerySaver** saves each finished file to a "FrameFlow" album in Photos.
- **ProcessController** (Riverpod) tracks each version's state (queued, in progress, done or failed), moves between the three screens, and handles retries.
- **ProjectModel / EDL** is plain Dart: the edit decision list for the optional Edit screen (clips, layers, canvas), saved as JSON. See 4c.
- **TimelineController** (Riverpod) is the only thing that changes the ProjectModel. The UI and the AI agent both call it.
- **PreviewRenderer** plays a fast low-res preview of the project while you edit.
- **UndoStack** keeps every ProjectModel change so Undo and Redo always work.
- **SecretStore**, **VoiceService** and **EditAgent** run the optional AI editing agent. See 4d.

## 3. Importing a video from Photos
- The app needs the **original** file. If it asks for the default version of an iPhone Slo-mo clip, iOS hands back an edited copy at the normal playback rate, and the 240 fps frames are lost. `photo_manager` provides the original file.
- Clips that live only in iCloud need to download first. Show download progress.
- Copy the source into the app's temporary folder, then process that copy. Delete it once all four versions are saved.

## 4. How each version is made (from a 240 fps source)
| Version | How frames are used | Output | ffmpeg idea |
|---|---|---|---|
| Slow motion | Every frame, played at 30 fps | 8× longer | `setpts=8*PTS`, `-r 30`, audio removed |
| Normal speed | Every 8th frame | Same length, 30 fps | `fps=30`, original audio kept |
| Time-lapse | Every Nth frame, with N set so the result runs about 15× faster and is at least 2 s long | 30 fps | `select=not(mod(n\,N))`, `setpts=N/8*PTS` — **corrected (C2): `setpts=N/(30*TB)`, N = speed×src_fps/30** |
| Cinematic | Blend 5 frames into each output frame to mimic a film camera's 1/48 s shutter, keep every 10th | 24 fps, motion blur, optional 2.39:1 crop | `tmix=frames=5`, `fps=24`, optional crop and grade |

The planner scales these numbers to the real frame rate. For example, a 120 fps clip gives 4× slow motion, normal speed keeps every 4th frame, and cinematic blends 2 or 3 frames.

## 4b. Optional effects
Any of the four versions (slow motion, normal speed, time-lapse, cinematic) can have **any combination** of the options below. They're added on top of a version and never replace it.

### How they work in the app
- **UI:** each tile on the Creating versions screen gets a small **Effects** button. It opens a simple sheet with three sections: Lens, Time and Light. Each option has a big on/off toggle and at most one slider or preset. Any combination you set can be saved as a preset (for example "Dreamy slow-mo") and set as the default for that version in Settings. Every effect starts off.
- **Output:** a version with effects is saved as an **extra** file next to the plain one, for example `FrameFlow_<clip>_slowmo_fx.mp4`, so the plain versions always stay.
- **Order in the processing chain:**
  1. Choose and retime the frames for that version.
  2. Apply the time options.
  3. Apply the lens effects.
  4. Apply the light editor.
  5. Encode.
  
  All of it goes through one ffmpeg run per output file, so frames are decoded only once.
- **Code:** each effect is an `EffectSpec`, which has an id, its settings and a pure function that returns its ffmpeg filter string. DerivePlanner puts the chain together, and the unit tests check every effect and the order they run in. Effects that need extra steps (13) or bundled image or video files (9, 10) have their own module.
- **Speed:** each turned-on effect adds encode time. The progress bar counts the whole chain as that version's job. The app warns you before you turn on effects 13 or 10 if it expects a long wait.

### Lens effects
| # | Effect | What it does | ffmpeg approach | Effort |
|---|---|---|---|---|
| 0 | **Fisheye** | Ultra-wide curved lens look. You choose Subtle, Medium or Full, and a circle or full frame | `v360=input=flat:output=fisheye` or `lenscorrection` | Easy |
| 1 | **Vignette** | Darkens the edges to draw the eye to the subject | `vignette` | Easy |
| 2 | **Film grain** | Film-like noise that changes every frame | `noise=alls=N:allf=t` | Easy |
| 3 | **Color fringing (RGB split)** | Shifts the red and blue edges apart for a vintage or glitch look | `rgbashift` / `chromashift` | Easy |
| 4 | **Bloom / diffusion** | Soft glow on highlights, slightly lower contrast | split, then bright-areas mask, then `gblur`, then `blend=screen` | Medium |
| 5 | **Halation** | Red-orange glow around bright edges | bloom chain plus a red tint with `colorchannelmixer` | Medium |
| 6 | **Tilt-shift / miniature** | Sharp band in the middle, blurred top and bottom, more saturated | `gblur` plus gradient mask through `maskedmerge`, `eq=saturation` | Medium |
| 7 | **Anamorphic widescreen** | 2.39:1 crop or black bars, with optional horizontal light streaks | `crop`/`pad`, and streaks with a wide horizontal blur | Easy to Medium |
| 8 | **Barrel / pincushion warp** | Gentle bend outward or inward, or correction of a wide lens | `lenscorrection` with k1/k2 | Easy |
| 9 | **Light leaks** | Warm colored light drifting across the frame | bundled leak clips through `blend=screen`, or a `geq` gradient | Medium (needs clips we make or license) |
| 10 | **Lens flare / starburst** | Flare or star points on bright lights | PNG/video overlay, placed by a brightest-spot pass | Medium to Hard |
| 11 | **Motion blur (shutter angle)** | Blends neighboring frames to mimic a 90°, 180° or 360° shutter | `tmix=frames=N` | Easy (already part of Cinematic; this lets other versions use it) |
| 12 | **Soft edges** | Blurs the edges and keeps the center sharp | `gblur` plus a radial mask through `maskedmerge` | Medium |
| 13 | **Background blur** | Blurs everything behind the subject, like iPhone Cinematic mode | segment the subject on the phone (Apple Vision on iOS, ML Kit on Android), then `maskedmerge` with a blurred copy | Hard |

### Time options
| Option | What it does | ffmpeg approach |
|---|---|---|
| **Slow down** | Plays that version more slowly, from 0.5× to 0.125×. It uses real frames while the source has enough of them, then generates in-between frames if you turn that on | `setpts=K*PTS`, with optional `minterpolate` |
| **Speed up** | Plays faster, from 1.25× to 16× | `setpts=PTS/K`, or drop frames with `select` |
| **Time stretch** | Stretches the result to a length you set, for example "make it exactly 15 s" for Reels or TikTok. The speed is worked out for you | `setpts` with a calculated factor, plus `atempo` for audio |
| **Reverse** | Plays the version backwards. You can also choose a boomerang that plays forward and then back | `reverse` (and `areverse`), with `concat` for the boomerang. Long clips are reversed in chunks to save memory |

Audio: when the speed changes, it's pitch-corrected with `atempo` (chained for big factors). Below 0.5× or with Reverse it's muted by default.

### Light editor (Adjust layers, Videoleap style)
Light settings work like Videoleap's Adjust tool: each one is an **adjustment layer**. On the Effects sheet it covers the whole version. On the Edit screen (4c) it's a layer on the timeline with a start and end, so it can change just one part.
- Big sliders: **Brightness, Contrast, Saturation, Exposure, Highlights, Shadows, Warmth (temperature), Tint, Vibrance, Sharpness**, plus **Auto** and **Reset**. A before/after preview uses one frame.
- Several adjustment layers can stack. They apply top to bottom, after the lens effects.
- ffmpeg approach: `eq` for brightness, contrast, saturation and gamma; `colortemperature` for warmth; `colorbalance` / `curves` for highlights, shadows and tint; `vibrance`; `unsharp` for sharpness; `exposure`. A layer with a start and end gets `enable='between(t,a,b)'`.
- Auto measures the frame's average brightness and contrast and sets the sliders from them.
- It runs last, so the colors you set are the colors that get saved.

### Build order for effects
- **7b:** the effects framework (EffectSpec, chain builder, Effects sheet, presets), plus fisheye.
- **7c:** the light editor and the time options (slow down, speed up, time stretch, reverse).
- **7d:** the easy lens effects: 1, 2, 3, 7 (crop), 8, 11.
- **7e:** the medium lens effects: 4, 5, 6, 7 (streaks), 9, 12.
- **7f:** the hard lens effects: 10 and 13, which need image overlays and finding the subject on the phone.

## 4c. Optional Edit screen (Videoleap-style timeline)
After the four versions are created and auto-saved, an optional **Edit** button opens a timeline editor. It copies Videoleap's *workflow*: a preview on top, a main clip track, stacked layers below and a toolbar along the bottom. It doesn't copy Videoleap's name, icons, assets or UI art. The plain four versions always save first. An edited project exports as an **extra** file, `FrameFlow_<clip>_edit.mp4`.

### What's on the screen
- **Preview** at the top, scrubbable by dragging. There's a big **Play** button and a playhead line through the timeline.
- **Main clip track**: the derived versions as clips. Tap a clip to select it. You can **trim** by dragging its edges, **split** at the playhead, **reorder** by long-pressing and dragging, **duplicate** and **delete**. Pinch to zoom the timeline.
- **Layers** stacked under the main track. Each lens effect and each light adjustment is a layer bar with a start and end that you drag. Selecting a layer opens its one slider or preset.
- **Bottom toolbar** of big buttons: **Speed, Reverse, Lens, Light, Split, Trim, Undo, Redo**. Speed and Reverse act on the selected clip. Lens and Light add a layer at the playhead, 3 s long by default.
- **Export** at the top right. It renders, saves to the FrameFlow album, and returns to Saved.
- Projects auto-save, so you can leave and come back.

### Project model (edit decision list)
The timeline is a JSON document. The UI only ever draws it, and only TimelineController changes it.
```json
{ "canvas": {"aspect": "9:16", "fps": 30},
  "clips": [ {"id": "c1", "src": "slowmo.mp4", "in": 1.2, "out": 6.0, "speed": 0.5, "reverse": false} ],
  "layers": [ {"id": "l1", "type": "lens", "effect": "vignette", "params": {"amount": 0.4}, "start": 2.0, "end": 5.0},
              {"id": "l2", "type": "adjust", "params": {"brightness": 0.1, "warmth": 0.2}, "start": 0, "end": 8} ] }
```
- **Render**: one ffmpeg filtergraph per export. Each clip becomes `trim=in:out,setpts=(PTS-STARTPTS)/speed` (plus `reverse` if set). The clips are joined with `concat`. Each layer is added on the joined timeline with its filter and `enable='between(t,start,end)'`. Effects that support `enable` use it directly. The others (such as blends or overlays) are applied to a split copy and merged with `overlay=enable='between(t,a,b)'`.
- The same EffectSpec code from 4b builds each layer's filter string, so effects behave the same in both places.
- **Undo/Redo**: every change is a small command (Trim, Split, Move, AddLayer, SetParam and so on) pushed onto UndoStack. Undo is unlimited for the session.

### Fast preview
- **Basic path:** `video_player` plays the source clip and seeks to match the playhead. Trims, reorder and speed are previewed by moving between clips and setting the playback rate. Simple light and lens layers are drawn live with a Flutter fragment shader over the video.
- **Accurate path:** for effects the shader can't draw, render a low-res proxy (for example 540p, fast preset) of the affected part in the background and play that.
- The final export always uses the full ffmpeg render.

### Later phase: keyframes
Keyframes (values that change over time for a layer's strength, or for zoom and position) come after the timeline is solid. They'd be stored as `[{t, value}]` on a layer's parameter and rendered with ffmpeg expressions or by splitting the layer into short segments. Speed ramps (Videoleap's Curve presets) would build on the same keyframe model.

## 4d. AI editing agent (voice)
An optional agent you talk to that edits for you. You supply your own OpenRouter API key.

### Key storage
- Entered once in **Settings → AI agent**, stored with `flutter_secure_storage` (iOS Keychain; on Android, Keystore-backed EncryptedSharedPreferences).
- Never logged, never written into project files or exports, and never in crash reports. There's a **Delete key** button.
- The app calls OpenRouter directly from the phone, so the key only exists on that device. A thin proxy (which would hold the key and add limits) is optional for later, such as if the app is ever shared with other people.
- Requests go to `https://openrouter.ai/api/v1/chat/completions` with the header `Authorization: Bearer <key>` (source: openrouter.ai/docs).

### Voice in
- One big **push-to-talk mic** button: hold to talk, release to send.
- Default: on-device `speech_to_text` (Apple Speech on iOS, Android SpeechRecognizer).
- Optional: cloud transcription through an audio-capable model on OpenRouter, or Whisper. It's off by default.
- Permissions: `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` on iOS, `RECORD_AUDIO` on Android.

### Voice out
- `flutter_tts` (on-device) speaks short confirmations, such as "Added vignette to slow motion, 2 to 5 seconds." Cloud TTS can come later.

### Turning speech into edits
- OpenRouter chat completions with tool (function) calling, using the OpenAI-compatible schema. Tools are sent as `{"type": "function", "function": {name, description, parameters}}`, the model replies with `tool_calls`, and the app sends results back as `role: "tool"` messages. The `tools` list has to go with every request (source: openrouter.ai/docs/guides/features/tool-calling).
- Tool set, mirroring the app's own actions:

| Tool | What it does |
|---|---|
| `pick_video(query)` | Picks a source clip, such as "the latest 240 fps clip" |
| `create_versions(versions[])` | Makes any of slow motion, normal, time-lapse, cinematic |
| `set_effect(version, effect, params)` | Turns on one of the 14 lens effects |
| `set_time(version, op, value)` | Slow down, speed up, stretch to a length, reverse |
| `set_light(target, params)` | Adds or changes an adjustment layer |
| `trim(clip, in, out)`, `split(clip, t)`, `move(clip, index)` | Timeline clip edits |
| `reverse(clip)`, `speed(clip, factor)` | Per-clip time edits |
| `add_layer(type, effect, start, end, params)` | Adds a lens or Adjust layer |
| `undo()`, `redo()` | Undo or redo |
| `export()` | Renders the edited project |
| `get_project()` | Returns the current ProjectModel so the agent knows what's there |

- Each tool call goes through the **same TimelineController and ProcessController** the buttons use. Every change shows on the timeline and can be undone like a tap.
- Arguments are checked against the schema before anything runs. Unknown tools or bad values are sent back to the model as an error.
- The agent **asks first** before deleting things, exporting, or starting slow jobs (background blur, lens flare, long reverses).
- If a request is unclear ("make it nicer"), it asks one short question rather than guessing.
- What you said appears as a small **transcript chip** above the mic, with the agent's reply under it.
- The model is set in Settings. The default is a fast, cheap tool-calling model listed on OpenRouter (filter: openrouter.ai/models?supported_parameters=tools). No model name is hard-coded.

### UI
- One floating mic button on the **Creating versions** and **Edit** screens. Nothing else is added. When no key is set, the mic opens the Settings screen to add one.

### Privacy and cost
- With the default on-device speech, only the text of your request and a small project summary (no video frames) go to OpenRouter and the model provider you choose. Cloud transcription would also send your audio.
- You pay OpenRouter for usage on your own key. Costs depend on the model chosen. The app shows a rough per-request count of tokens and has an on/off switch for the agent.

## 5. Encoding the output files
- Use the phone's hardware encoder: `h264_videotoolbox` or `hevc_videotoolbox` on iOS, and `h264_mediacodec` on Android. Fall back to `libx264` if hardware encoding fails.
- Keep the source resolution and rotation. Target about 20 Mbps for 1080p.
- Use HEVC where the phone supports it, and H.264 everywhere else for compatibility.
- HDR clips: keep the HDR on iOS. Convert to standard dynamic range on Android unless the phone supports HDR encoding.

## 6. Saving to the camera roll
- iOS settings: `NSPhotoLibraryUsageDescription` and `NSPhotoLibraryAddUsageDescription`.
- Android permissions: `READ_MEDIA_VIDEO` on Android 13 and later, and `READ_EXTERNAL_STORAGE` on Android 12 and earlier. Saving through MediaStore needs no extra permission on Android 10 and later.
- Save each version as soon as it finishes, rather than waiting for all four. Name the files `FrameFlow_<clip>_slowmo.mp4` and so on.

## 7. UI, matching `frameflow.figcraft` (extended for record-first flow)
0. **Record (`RecordScreen`, launch screen)**: in-app high-frame-rate camera capture supporting `720p@240`, `1080p@120/240`, and `4K@60`, feeding straight into automatic 4-format derivation, with quick access to Pick from Photos/Files.
1. **Pick a video**: a big Choose from Photos button, plus a 2×3 grid of recent videos showing length and an fps tag (240 or 120, from the probe). Tapping a video starts processing right away.
2. **Creating versions**: a card for the source clip, then four big tiles showing queued, a progress bar with percent, a check, or failed with a retry button. The line "Extracting frames from your video…" sits underneath. Cancel is a small button.
3. **Saved (`SavedScreen`)**: a big check, "Saved to Camera Roll", an in-app artifact viewer with mode switcher and descriptions, four rows, a big Record / Choose Another Video button, View in Photos, and an **Edit** button.
4. **Edit (`EditScreen`, pro mobile NLE, see 4c)**: preview with stationary playhead, zoomable time ruler, bracket trim handles, interactive clip and layer tracks, and a bottom toolbar of big buttons (Speed, Reverse, Lens, Light, Split, Trim, Undo, Redo). Export at the top right returns to Saved with the extra file added.
- A floating mic button (the AI agent, see 4d) appears on Creating versions and Edit only.
- Design: dark theme, red accent `#E5302A`, large tap targets of at least 56 px.

## 8. Clips that aren't high frame rate, and other errors
- **200 fps or more**: all four versions at full quality.
- **100 to 199 fps**: a "120 fps" tag and a note that slow motion is 4×.
- **50 to 60 fps**: a warning that slow motion will be only 2×. Offer an optional smooth mode that generates in-between frames (ffmpeg `minterpolate`), which is slower.
- **30 fps or less**: tagged "Low fps". Slow motion is turned off unless the user turns on smooth mode. Normal speed, time-lapse and cinematic still run.
- Clips with a changing frame rate are converted to a constant rate first.
- Other failures to handle:
  - The phone is short on storage. Check before starting: four versions need roughly 10× the source size.
  - Very long clips. Warn above 60 s of 240 fps footage.
  - The app is sent to the background. On iOS, run the work as a background task and resume it when the app reopens.
  - Photo access is denied. Show a screen with a link to Settings.
- Each version can fail on its own without stopping the other three.

## 9. Build order
1. Push the repo to GitHub and turn on CI.
2. Build the three screens with fake data, matching the FigCraft design.
3. Pick from Photos and fetch the original file, testing on a real iPhone Slo-mo clip.
4. ProbeService and the fps tags.
5. DerivePlanner with unit tests, plus the desktop script `tools/derive.sh` to check output on a laptop.
6. Run ffmpeg on the phone with progress, one version at a time.
7. Save to the camera roll and the FrameFlow album.
7b–7f. Optional effects: the framework and fisheye, then the light editor (as Adjust layers) and time options, then the easy, medium and hard lens effects (see 4b).
7g. Edit timeline (4c): ProjectModel/EDL with tests, the filtergraph builder, TimelineController and UndoStack, the Edit screen, the preview path, then export. Keyframes and speed ramps come later.
7h. AI voice agent (4d): key storage in Settings, push-to-talk with on-device speech, the tool set wired to the same controllers, spoken confirmations, the confirm-first rules.
8. Handle low-frame-rate clips, errors, cancel and retry.
9. Polish: tune the cinematic look, hardware encoding and speed.
10. Test on real devices (iPhone 15 Pro or newer, a Pixel, a Samsung), then release through TestFlight and Google Play internal testing.

## 10. Filming guide shown in the app (linked from Pick a video)
- Film in Slo-mo at 1080p and 240 fps, saved in HEVC (High Efficiency), in bright daylight.
- Lock focus and exposure, and keep the phone steady.
- Don't trim or edit the clip in Photos first.

## 11. Stretch goal: DSLR footage support
- **Scope:** ProRes 422/4444, 4K–8K, and 10-bit 4:2:2 H.264/H.265. ProRes RAW, BRAW and CinemaDNG are **out of scope** because they need debayering and vendor SDKs.
- **Main risk is mobile decode performance:**
  - ProRes hardware decode exists only on some Apple devices.
  - Android decodes ProRes in software through ffmpeg.
  - 10-bit 4:2:2 is often not hardware-decodable.
  - 8K buffers explode memory for `tmix` and `reverse`.
- The frame-sampling logic (DerivePlanner) is format-agnostic. The work is in the decoder and performance layer:
  - **Import from Files** (document picker or SAF), not just Photos.
  - **Proxy/transcode on import** to 1080p (or 4K on capable devices), 4:2:0 HEVC, keeping the frame rate.
  - Probe whitelist and caps, plus an optional Log→Rec.709 LUT (`lut3d`).
- **Gate:** an early spike with real sample files (ProRes 422 HQ 4K, 10-bit 4:2:2 HEVC, H.264 4:2:2, 4K/120) on an iPhone 15 Pro, an older iPhone, a Pixel and a Samsung.
  - Measure with `ffmpeg -benchmark -i sample -f null -`: decode fps, peak memory, temperature and battery.
  - Go only if decode is at least 0.5× real time with no thermal shutdown within 2 minutes.
  - If it passes, ship as "Import from Files (beta)".

## Review fixes (changelog, Nov 4 2026)
See `frameflow-plan-review.md` for sources. These override the conflicting lines above.

- **C1 Licensing.** Swap `ffmpeg_kit_flutter_new` (Full GPL; apps become GPL-3.0) for `ffmpeg_kit_flutter_new_full` (LGPL, includes zimg and VideoToolbox).
  - Remove the `libx264` fallback (it's GPL). Fall back to the other hardware encoder at lower settings, or fail that version cleanly.
  - Add a licenses screen.
  - Licensing decision (LGPL relink obligations vs open-sourcing under GPL) before release.
- **C2 Time-lapse and slow-motion timestamps.** Use index-based timestamps.
  - Time-lapse: `select='not(mod(n\,N))',setpts=N/(30*TB)`.
  - Slow motion: `setpts=N/(30*TB)`.
  - Unit test: output duration = source duration × slow factor, or ÷ speed.
- **H1 iOS import.** Always use `originFile` / `loadFile(isOriginal: true)`. Other getters export the composition and lose 240 fps.
  - Re-probe the file and reject it if a slow-mo asset comes back under 100 fps.
  - Tell the user that Photos slo-mo ramps and trims are ignored.
- **H2 VFR.** The probe records `r_frame_rate`, `avg_frame_rate` and the counted frames.
  - Index-based PTS for slow motion and time-lapse, `fps=` for normal and cinematic.
  - Output `-fps_mode cfr`.
  - Add a VFR test fixture.
- **H3 HDR/Dolby Vision.** The probe records `pix_fmt` and the color tags.
  - The Dolby Vision RPU is dropped on re-encode.
  - **HDR path** (iOS, HEVC, no effects): `hevc_videotoolbox -profile:v main10 -pix_fmt p010le -color_primaries bt2020 -color_trc arib-std-b67 -colorspace bt2020nc -tag:v hvc1`.
  - **SDR path** (H.264, Android, or any effects on): `zscale`→`tonemap=hable`→`zscale` to BT.709, then `yuv420p`.
  - Golden tests on an HLG sample.
- **H4 Background.** Persist the job queue. Each version is restartable.
  - iOS: a short `beginBackgroundTask`, plus `BGContinuedProcessingTask` on iOS 26+.
  - Android: a foreground service with a notification.
  - Show "Paused — tap to continue" on return.
- **H5 Timeline windows.** EffectSpec gets `supportsTimeline`. `v360`, `minterpolate`, `reverse`, `zscale` and `tonemap` lack timeline support, so they use `split→filter→overlay=enable=...`.
  - Time ops are per-clip only.
- **H6 Reverse memory.** Reverse only after retiming and downscaling to the output fps and resolution.
  - Work in chunks: encode segments of at most 1–2 s (cap width×height×1.5×frames < 512 MB), reverse each, then concat them in reverse order.
  - Boomerang = forward + reversed chunks.
- **H7 Agent safety.** flutter_secure_storage v10+ default Android ciphers (RSA-OAEP + AES-GCM, not EncryptedSharedPreferences). iOS uses `first_unlock_this_device`.
  - Redact `Authorization` from all logs, and pin the base URL.
  - At most 8 tool rounds per utterance, plus token and monthly cost caps.
  - `get_project` returns ids and params only.
  - All tool args go through the same EffectSpec validators and clamps.
  - Export and delete always need a tap confirmation.
- **H8 Android sources and permissions.** Run a Pixel/Samsung slow-motion spike and trust the probed fps over OEM labels.
  - Declare `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED` and `READ_EXTERNAL_STORAGE maxSdkVersion=32`.
  - For gal: `WRITE_EXTERNAL_STORAGE maxSdkVersion=29` and `requestLegacyExternalStorage` (API 29).
- **Added:** §11, the DSLR stretch goal.
