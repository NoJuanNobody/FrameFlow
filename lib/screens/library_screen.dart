import 'package:flutter/material.dart';

import '../state/frameflow_model.dart';
import '../theme.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key, required this.model});

  final FrameFlowModel model;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final masters = model.masters;
        return Scaffold(
          appBar: AppBar(title: const Text('Library')),
          body: masters.isEmpty
              ? const Center(
                  child: Text(
                    'No recordings yet',
                    style: TextStyle(color: FrameFlowTheme.muted),
                  ),
                )
              : ListView.separated(
                  itemCount: masters.length,
                  separatorBuilder: (context, index) =>
                      const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = masters[index];
                    return ListTile(
                      title: Text(item.title),
                      subtitle: Text(
                        item.subtitle,
                        style: const TextStyle(color: FrameFlowTheme.muted),
                      ),
                      trailing: Text(
                        item.sample ? 'Sample' : 'Saved',
                        style: const TextStyle(
                          color: FrameFlowTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
