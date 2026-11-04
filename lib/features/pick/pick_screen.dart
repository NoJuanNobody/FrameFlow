import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../services/clips.dart';
import '../../state/flow_model.dart';

class PickScreen extends ConsumerWidget {
  const PickScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 393),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'FrameFlow',
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      key: const Key('open-settings'),
                      tooltip: 'Settings',
                      onPressed: () => ref.read(flowProvider).open(AppPage.settings),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                  ],
                ),
                const Text(
                  'Turn one video into four',
                  style: TextStyle(color: FrameFlowTheme.muted, fontSize: 15),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: 60,
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('choose-photos'),
                    style: FilledButton.styleFrom(
                      backgroundColor: FrameFlowTheme.accent,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => ref.read(flowProvider).chooseFromPhotos(),
                    child: const Text('Choose from Photos'),
                  ),
                ),
                if (flow.banner != null) ...[
                  const SizedBox(height: 12),
                  Text(flow.banner!, style: const TextStyle(color: FrameFlowTheme.muted, height: 1.3)),
                ],
                if (flow.importError != null) ...[
                  const SizedBox(height: 12),
                  Text(flow.importError!, style: const TextStyle(color: FrameFlowTheme.accent, height: 1.3)),
                ],
                const SizedBox(height: 22),
                const Text(
                  'Recent videos',
                  style: TextStyle(color: FrameFlowTheme.muted, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: flow.recent.length.clamp(0, 6),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 166.5 / 118,
                  ),
                  itemBuilder: (context, index) {
                    final clip = flow.recent[index];
                    final selected = flow.selected?.id == clip.id;
                    return _ClipTile(
                      clip: clip,
                      selected: selected,
                      onTap: () => ref.read(flowProvider).selectClip(clip),
                    );
                  },
                ),
                const SizedBox(height: 18),
                const Text(
                  'High-frame-rate videos give the smoothest slow motion',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: FrameFlowTheme.dim, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Text(
                  FlowModel.rampNotice,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: FrameFlowTheme.dim, fontSize: 12, height: 1.3),
                ),
                TextButton(
                  key: const Key('open-guide'),
                  onPressed: () => ref.read(flowProvider).open(AppPage.guide),
                  child: const Text('Filming guide'),
                ),
                TextButton(
                  key: const Key('import-files'),
                  onPressed: () async {
                    try {
                      final result = await FilePicker.platform.pickFiles(type: FileType.video);
                      final path = result?.files.single.path;
                      if (path == null) return;
                      await ref.read(flowProvider).importFromFiles(path);
                    } catch (error) {
                      ref.read(flowProvider).setBanner('Files import is not available here.');
                    }
                  },
                  child: const Text('Import from Files (beta)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ClipTile extends StatelessWidget {
  const _ClipTile({required this.clip, required this.selected, required this.onTap});

  final LibraryClip clip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${clip.label.isEmpty ? 'Video' : clip.label}, ${clip.durationLabel}',
      child: Material(
        key: Key('clip-${clip.id}'),
        color: FrameFlowTheme.thumb,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? FrameFlowTheme.accent : FrameFlowTheme.thumb,
                width: 3,
              ),
            ),
            child: Stack(
              children: [
                if (clip.frameRate != null)
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0x99000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${clip.frameRate} fps',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (selected)
                  const Positioned(
                    right: 8,
                    top: 8,
                    child: _Check(size: 24),
                  ),
                Positioned(
                  right: 10,
                  bottom: 8,
                  child: Text(
                    clip.durationLabel,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: FrameFlowTheme.accent, shape: BoxShape.circle),
      child: Icon(Icons.check, color: Colors.white, size: size * 0.62),
    );
  }
}
