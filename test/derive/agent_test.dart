import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/agent.dart';
import 'package:frameflow/derive/edit_project.dart';

void main() {
  TimelineEditor editor() {
    final timeline = TimelineEditor();
    timeline.loadVersions({'slow': '/private/slow.mp4'});
    return timeline;
  }

  test('export and delete wait for a tap', () {
    final timeline = editor();
    final blocked = runTool(name: 'export', arguments: const {}, editor: timeline);
    expect(blocked.confirm, 'export');
    expect(timeline.commands, isNot(contains('export')));
    final allowed = runTool(
      name: 'delete',
      arguments: const {'clip': 'c1', 'confirmed': true},
      editor: timeline,
      confirmed: true,
    );
    expect(allowed.ok, isTrue);
    expect(timeline.project.clips, isEmpty);
  });

  test('get_project does not include paths, and secrets are redacted', () {
    final outcome = runTool(name: 'get_project', arguments: const {}, editor: editor());
    expect(outcome.message, isNot(contains('/private')));
    expect(
      redactSecrets('Authorization: Bearer sk-live-123 "Authorization": "secret"'),
      isNot(contains('sk-live')),
    );
    expect(redactSecrets('Bearer sk-live-123'), contains('[redacted]'));
    expect(isPinnedOpenRouterUrl(openRouterChatUrl), isTrue);
    expect(isPinnedOpenRouterUrl('https://example.com'), isFalse);
  });

  test('a session stops at the round cap and on confirm', () async {
    var calls = 0;
    final looping = AgentSession(
      editor: editor(),
      limits: const AgentLimits(maxRounds: 8),
      transport: (messages) async {
        calls += 1;
        return AgentReply(
          calls: [ToolCall(id: 'c$calls', name: 'undo', arguments: const {})],
        );
      },
    );
    final capped = await looping.utter('undo forever');
    expect(capped.rounds, 8);
    expect(calls, 8);

    final confirming = AgentSession(
      editor: editor(),
      transport: (messages) async => const AgentReply(
        calls: [ToolCall(id: 'e', name: 'export', arguments: {})],
      ),
    );
    final asked = await confirming.utter('export it');
    expect(asked.confirm, 'export');
    expect(asked.rounds, 1);
  });

  test('the spend cap is off until it is turned on', () async {
    final session = AgentSession(
      editor: editor(),
      limits: const AgentLimits(spendCapEnabled: true, monthlyCapUsd: 1, spentUsd: 2),
      transport: (messages) async => const AgentReply(text: 'should not run'),
    );
    final reply = await session.utter('hello');
    expect(reply.text, contains('spend cap'));
    expect(reply.rounds, 0);
  });
}
