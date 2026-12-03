import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/edit/edit_screen.dart';
import '../features/guide/guide_screen.dart';
import '../features/pick/pick_screen.dart';
import '../features/process/creating_screen.dart';
import '../features/record/record_screen.dart';
import '../features/saved/saved_screen.dart';
import '../features/settings/settings_screen.dart';
import '../state/flow_model.dart';
import 'theme.dart';

class FrameFlowApp extends StatelessWidget {
  const FrameFlowApp({super.key, this.model});

  /// Optional model override for tests and custom wiring.
  final FlowModel? model;

  @override
  Widget build(BuildContext context) {
    final overrides = model == null
        ? const <Override>[]
        : [flowProvider.overrideWith((ref) => model!)];
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        title: 'FrameFlow',
        debugShowCheckedModeBanner: false,
        theme: FrameFlowTheme.dark(),
        home: const _Shell(),
      ),
    );
  }
}

class _Shell extends ConsumerWidget {
  const _Shell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(flowProvider).page;
    return switch (page) {
      AppPage.record => const RecordScreen(),
      AppPage.pick => const PickScreen(),
      AppPage.creating => const CreatingScreen(),
      AppPage.saved => const SavedScreen(),
      AppPage.edit => const EditScreen(),
      AppPage.settings => const SettingsScreen(),
      AppPage.guide => const GuideScreen(),
      AppPage.licenses => const LicensesScreen(),
    };
  }
}
