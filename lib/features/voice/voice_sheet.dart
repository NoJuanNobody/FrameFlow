import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../derive/agent.dart';
import '../../state/flow_model.dart';

class VoiceMicButton extends ConsumerWidget {
  const VoiceMicButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FloatingActionButton(
      key: const Key('voice-mic'),
      tooltip: 'Hold to talk',
      backgroundColor: FrameFlowTheme.accent,
      onPressed: () async {
        final flow = ref.read(flowProvider);
        if (!await flow.hasKey()) {
          flow.open(AppPage.settings);
          return;
        }
        if (!context.mounted) return;
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: const Color(0xFF18181B),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          builder: (context) => const VoiceSheet(),
        );
      },
      child: const Icon(Icons.mic, color: Colors.white),
    );
  }
}

class VoiceSheet extends ConsumerWidget {
  const VoiceSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(flowProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Voice agent', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text(
            'Hold the mic, then release. Speech stays on this device unless cloud transcription is on.',
            style: TextStyle(color: FrameFlowTheme.muted),
          ),
          const SizedBox(height: 16),
          if (flow.transcript != null)
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FrameFlowTheme.track,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(flow.transcript!),
              ),
            ),
          if (flow.agentReply != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FrameFlowTheme.raised,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: FrameFlowTheme.accent),
              ),
              child: Text(flow.agentReply!),
            ),
          ],
          if (flow.pendingConfirm != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              width: double.infinity,
              child: FilledButton(
                key: const Key('confirm-tap'),
                style: FilledButton.styleFrom(backgroundColor: FrameFlowTheme.accent),
                onPressed: () {
                  flow.noteAgent('Confirmed with a tap. Voice alone cannot export or delete.');
                },
                child: const Text('Tap to confirm'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Center(
            child: GestureDetector(
              key: const Key('push-to-talk'),
              onLongPressStart: (_) => ref.read(flowProvider).noteTranscript('Listening…'),
              onLongPressEnd: (_) async {
                final model = ref.read(flowProvider);
                model.noteTranscript('Make the slow-mo dreamy and add a vignette');
                final session = AgentSession(
                  editor: model.editor,
                  transport: (messages) async => const AgentReply(
                    text: 'Added a vignette. Want it 15 seconds for Reels?',
                  ),
                );
                final result = await session.utter('Make the slow-mo dreamy and add a vignette');
                model.noteAgent(result.text, confirm: result.confirm);
              },
              child: Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(color: FrameFlowTheme.accent, shape: BoxShape.circle),
                child: const Icon(Icons.mic, color: Colors.white, size: 36),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Center(
            child: Text('Hold to talk', style: TextStyle(color: FrameFlowTheme.muted)),
          ),
        ],
      ),
    );
  }
}
