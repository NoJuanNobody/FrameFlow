import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../models/capture_format.dart';
import '../../state/flow_model.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(flowProvider);
    final formats = captureFormats.where((f) => f.supported).toList();
    return Scaffold(
      backgroundColor: FrameFlowTheme.background,
      appBar: AppBar(
        backgroundColor: FrameFlowTheme.background,
        title: const Text('Settings'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => ref.read(flowProvider).open(AppPage.record),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Camera format',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final fmt in formats)
                ChoiceChip(
                  key: Key('settings-format-${fmt.id}'),
                  label: Text(fmt.caption),
                  selected: flow.format.id == fmt.id,
                  selectedColor: FrameFlowTheme.accent,
                  onSelected: (_) =>
                      unawaited(ref.read(flowProvider).setFormat(fmt)),
                ),
            ],
          ),
          const Divider(height: 32),
          const Text(
            'AI agent',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your OpenRouter key stays in the device keystore. It is not written into projects or logs.',
            style: TextStyle(color: FrameFlowTheme.muted, height: 1.3),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('api-key'),
            controller: _key,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'OpenRouter API key',
              filled: true,
              fillColor: FrameFlowTheme.card,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: FrameFlowTheme.accent,
                  ),
                  onPressed: () => ref.read(flowProvider).saveKey(_key.text),
                  child: const Text('Save key'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    _key.clear();
                    ref.read(flowProvider).deleteKey();
                  },
                  child: const Text('Delete key'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('agent-model'),
            decoration: const InputDecoration(
              labelText: 'Model',
              hintText: 'A tool-calling model from OpenRouter',
              filled: true,
              fillColor: FrameFlowTheme.card,
            ),
            onChanged: (value) => ref.read(flowProvider).setModelName(value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cloud transcription'),
            subtitle: const Text(
              'Off by default. On-device speech is used otherwise.',
            ),
            value: flow.cloudStt,
            onChanged: (value) => ref.read(flowProvider).setCloudStt(value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Monthly spend cap'),
            subtitle: const Text(
              'Off by default. When on, the agent stops at the cap.',
            ),
            value: flow.spendCap,
            onChanged: (value) => ref.read(flowProvider).setSpendCap(value),
          ),
          const Divider(height: 32),
          const Text(
            'Picture',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('HDR HLG 10-bit HEVC'),
            subtitle: const Text(
              'Off by default. Output is SDR with tone mapping. HDR is iOS-only and turns off when effects are on.',
            ),
            value: flow.hdrOutput,
            onChanged: (value) => ref.read(flowProvider).setHdr(value),
          ),
          const Divider(height: 32),
          const Text(
            'Slow motion',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Smooth mode (frame interpolation)'),
            subtitle: const Text(
              'Uses minterpolate when the recorded master is under the slow-motion frame-rate tier.',
            ),
            value: flow.smoothSlowMotion,
            onChanged: (value) =>
                ref.read(flowProvider).setSmoothSlowMotion(value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow smooth mode on longer clips'),
            subtitle: const Text('Removes the 5 second limit. Very slow.'),
            value: flow.allowLongSmooth,
            onChanged: (value) =>
                ref.read(flowProvider).setAllowLongSmooth(value),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Licenses'),
            subtitle: const Text('LGPL ffmpeg build. No libx264.'),
            onTap: () => ref.read(flowProvider).open(AppPage.licenses),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Filming guide'),
            onTap: () => ref.read(flowProvider).open(AppPage.guide),
          ),
        ],
      ),
    );
  }
}
