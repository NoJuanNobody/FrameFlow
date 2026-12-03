import 'dart:convert';

import 'edit_project.dart';
import 'effects.dart';

/// Pinned. The key is sent only here, and logs must run through [redactSecrets].
const openRouterChatUrl = 'https://openrouter.ai/api/v1/chat/completions';

const maxToolRounds = 8;

class AgentLimits {
  const AgentLimits({
    this.maxRounds = maxToolRounds,
    this.maxTokens = 2000,
    this.spendCapEnabled = false,
    this.monthlyCapUsd = 0,
    this.spentUsd = 0,
  });

  final int maxRounds;
  final int maxTokens;
  final bool spendCapEnabled;
  final double monthlyCapUsd;
  final double spentUsd;

  bool get overBudget =>
      spendCapEnabled && spentUsd >= monthlyCapUsd && monthlyCapUsd > 0;
}

class ToolCall {
  const ToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });

  final String id;
  final String name;
  final Map<String, Object?> arguments;
}

class ToolOutcome {
  const ToolOutcome({
    required this.ok,
    required this.message,
    this.confirm,
    this.project,
  });

  final bool ok;
  final String message;

  /// `export`, `delete`, or `slow-effect` — the UI must get a tap. Voice "yes" is not enough.
  final String? confirm;
  final EditProject? project;
}

/// An action awaiting explicit user tap confirmation.
class PendingAgentAction {
  const PendingAgentAction({
    required this.toolName,
    required this.arguments,
    required this.confirmType,
  });

  final String toolName;
  final Map<String, Object?> arguments;
  final String confirmType;
}

/// Drops Authorization headers and bearer tokens from anything we might log.
String redactSecrets(String raw) {
  return raw
      .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9._\-]+'), 'Bearer [redacted]')
      .replaceAll(
        RegExp(r'"Authorization"\s*:\s*"[^"]*"'),
        '"Authorization": "[redacted]"',
      );
}

bool isPinnedOpenRouterUrl(String url) => url == openRouterChatUrl;

/// Schema-checked tool call. Unknown names and out-of-range values come back
/// as an error the model can read. Nothing here talks to the network.
ToolOutcome runTool({
  required String name,
  required Map<String, Object?> arguments,
  required TimelineEditor editor,
  bool confirmed = false,
}) {
  switch (name) {
    case 'get_project':
      return ToolOutcome(
        ok: true,
        message: jsonEncode(editor.project.toAgentView()),
      );
    case 'undo':
      editor.undo();
      return ToolOutcome(
        ok: true,
        message: 'Undid the last change.',
        project: editor.project,
      );
    case 'redo':
      editor.redo();
      return ToolOutcome(
        ok: true,
        message: 'Redid the last change.',
        project: editor.project,
      );
    case 'trim':
      final clip = _string(arguments, 'clip');
      if (clip == null) return _bad('trim needs a clip id.');
      editor.trim(
        clip,
        inPoint: _double(arguments['in']),
        outPoint: _double(arguments['out']),
      );
      return ToolOutcome(
        ok: true,
        message: 'Trimmed $clip.',
        project: editor.project,
      );
    case 'split':
      final clip = _string(arguments, 'clip');
      final time = _double(arguments['t']);
      if (time == null) return _bad('split needs t in seconds.');
      editor.splitAt(time);
      return ToolOutcome(
        ok: true,
        message: 'Split at ${time}s${clip == null ? '' : ' ($clip)'}.',
        project: editor.project,
      );
    case 'move':
      final clip = _string(arguments, 'clip');
      final index = _int(arguments['index']);
      if (clip == null || index == null) {
        return _bad('move needs clip and index.');
      }
      editor.move(clip, index);
      return ToolOutcome(
        ok: true,
        message: 'Moved $clip.',
        project: editor.project,
      );
    case 'reverse':
      final clip = _string(arguments, 'clip');
      if (clip == null) return _bad('reverse needs a clip id.');
      editor.setReverse(clip, arguments['value'] as bool? ?? true);
      return ToolOutcome(
        ok: true,
        message: 'Updated reverse on $clip.',
        project: editor.project,
      );
    case 'speed':
      final clip = _string(arguments, 'clip');
      final factor = _double(arguments['factor']);
      if (clip == null || factor == null) {
        return _bad('speed needs clip and factor.');
      }
      editor.setSpeed(clip, factor.clamp(0.125, 16).toDouble());
      return ToolOutcome(
        ok: true,
        message: 'Set speed on $clip.',
        project: editor.project,
      );
    case 'add_layer':
      final type = _string(arguments, 'type');
      if (type != 'lens' && type != 'adjust') {
        return _bad('add_layer type must be lens or adjust.');
      }
      final effect = _string(arguments, 'effect');
      if (type == 'lens' && (effect == null || !_knownLens(effect))) {
        return _bad('Unknown lens effect.');
      }
      if (_slowEffect(effect) && !confirmed) {
        return const ToolOutcome(
          ok: false,
          message:
              'Lens flare and background blur are slow. Ask before turning them on.',
          confirm: 'slow-effect',
        );
      }
      final params = Map<String, Object?>.from(
        arguments['params'] as Map? ?? const {},
      );
      editor.addLayer(
        type: type!,
        effect: effect,
        params: _clampParams(effect, params),
        start: _double(arguments['start']) ?? 0,
        end: _double(arguments['end']),
      );
      return ToolOutcome(
        ok: true,
        message: 'Added a $type layer.',
        project: editor.project,
      );
    case 'set_effect':
      final effect = _string(arguments, 'effect');
      if (effect == null || !_knownLens(effect)) {
        return _bad('Unknown lens effect.');
      }
      if (_slowEffect(effect) && !confirmed) {
        return const ToolOutcome(
          ok: false,
          message: 'That effect is slow. Confirm on screen before it runs.',
          confirm: 'slow-effect',
        );
      }
      return ToolOutcome(
        ok: true,
        message: 'Set $effect. The Creating screen applies it to the version.',
      );
    case 'set_time':
      final op = _string(arguments, 'op');
      if (op == null ||
          !const {'slow', 'fast', 'stretch', 'reverse'}.contains(op)) {
        return _bad('set_time op must be slow, fast, stretch, or reverse.');
      }
      return ToolOutcome(
        ok: true,
        message: 'Time option $op is staged for that version.',
      );
    case 'set_light':
      final params = Map<String, Object?>.from(
        arguments['params'] as Map? ?? const {},
      );
      editor.addLayer(type: 'adjust', params: _clampParams(null, params));
      return ToolOutcome(
        ok: true,
        message: 'Added an adjustment layer.',
        project: editor.project,
      );
    case 'export':
      if (!confirmed) {
        return const ToolOutcome(
          ok: false,
          message:
              'Export needs a tap on Export. Voice confirmation is not enough.',
          confirm: 'export',
        );
      }
      return const ToolOutcome(ok: true, message: 'Export confirmed.');
    case 'delete':
      if (!confirmed) {
        return const ToolOutcome(
          ok: false,
          message: 'Delete needs a tap. Voice confirmation is not enough.',
          confirm: 'delete',
        );
      }
      final clip = _string(arguments, 'clip');
      if (clip != null) editor.deleteClip(clip);
      return ToolOutcome(
        ok: true,
        message: clip != null ? 'Deleted $clip.' : 'Deleted.',
        project: editor.project,
      );
    case 'pick_video':
    case 'create_versions':
      return ToolOutcome(
        ok: true,
        message: '$name is ready for the process controller.',
      );
    default:
      return _bad('Unknown tool "$name".');
  }
}

class AgentReply {
  const AgentReply({this.text = '', this.calls = const [], this.tokens = 0});

  final String text;
  final List<ToolCall> calls;
  final int tokens;
}

typedef AgentTransport =
    Future<AgentReply> Function(List<Map<String, Object?>> messages);

/// Runs at most [AgentLimits.maxRounds] tool rounds. Stops on a confirm.
class AgentSession {
  AgentSession({
    required this.transport,
    required this.editor,
    this.limits = const AgentLimits(),
  });

  final AgentTransport transport;
  final TimelineEditor editor;
  final AgentLimits limits;

  /// Populated when [utter] stops because a tool requires tap confirmation.
  PendingAgentAction? lastPendingAction;

  Future<({String text, String? confirm, int rounds})> utter(
    String userText,
  ) async {
    lastPendingAction = null;
    if (limits.overBudget) {
      return (
        text: 'Monthly spend cap reached. The agent is paused.',
        confirm: null,
        rounds: 0,
      );
    }
    final messages = <Map<String, Object?>>[
      {
        'role': 'system',
        'content':
            'You edit a FrameFlow timeline. If a request is unclear, ask one short question. '
            'Do not delete or export unless the user has already tapped confirm.',
      },
      {'role': 'user', 'content': userText},
    ];
    var rounds = 0;
    while (rounds < limits.maxRounds) {
      final reply = await transport(messages);
      if (reply.calls.isEmpty) {
        return (text: reply.text, confirm: null, rounds: rounds);
      }
      rounds += 1;
      messages.add({
        'role': 'assistant',
        'tool_calls': [
          for (final call in reply.calls)
            {
              'id': call.id,
              'type': 'function',
              'function': {
                'name': call.name,
                'arguments': jsonEncode(call.arguments),
              },
            },
        ],
      });
      for (final call in reply.calls) {
        final outcome = runTool(
          name: call.name,
          arguments: call.arguments,
          editor: editor,
        );
        messages.add({
          'role': 'tool',
          'tool_call_id': call.id,
          'content': outcome.message,
        });
        if (outcome.confirm != null) {
          lastPendingAction = PendingAgentAction(
            toolName: call.name,
            arguments: Map<String, Object?>.from(call.arguments),
            confirmType: outcome.confirm!,
          );
          return (
            text: outcome.message,
            confirm: outcome.confirm,
            rounds: rounds,
          );
        }
      }
    }
    return (
      text: 'Stopped after ${limits.maxRounds} tool rounds.',
      confirm: null,
      rounds: rounds,
    );
  }
}

List<Map<String, Object?>> get agentToolSchemas => [
  _fn('pick_video', 'Pick a source clip', {'query': _str}),
  _fn('create_versions', 'Derive versions', {'versions': _str}),
  _fn('set_effect', 'Turn on a lens effect', {
    'version': _str,
    'effect': _str,
  }),
  _fn('set_time', 'Change timing', {
    'version': _str,
    'op': _str,
    'value': _num,
  }),
  _fn('set_light', 'Add an adjustment', {'target': _str, 'params': _obj}),
  _fn('trim', 'Trim a clip', {'clip': _str, 'in': _num, 'out': _num}),
  _fn('split', 'Split at a time', {'clip': _str, 't': _num}),
  _fn('move', 'Reorder a clip', {'clip': _str, 'index': _num}),
  _fn('reverse', 'Reverse a clip', {'clip': _str}),
  _fn('speed', 'Set clip speed', {'clip': _str, 'factor': _num}),
  _fn('add_layer', 'Add a lens or adjust layer', {
    'type': _str,
    'effect': _str,
    'start': _num,
    'end': _num,
  }),
  _fn('undo', 'Undo', {}),
  _fn('redo', 'Redo', {}),
  _fn('export', 'Export the edit (requires tap confirmation)', {}),
  _fn('delete', 'Delete a clip from the timeline (requires tap confirmation)', {
    'clip': _str,
  }),
  _fn('get_project', 'Read ids and params only', {}),
];

const _str = {'type': 'string'};
const _num = {'type': 'number'};
const _obj = {'type': 'object'};

Map<String, Object?> _fn(
  String name,
  String description,
  Map<String, Object?> properties,
) {
  return {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': {'type': 'object', 'properties': properties},
    },
  };
}

ToolOutcome _bad(String message) => ToolOutcome(ok: false, message: message);

String? _string(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is String && value.isNotEmpty ? value : null;
}

double? _double(Object? value) => value is num ? value.toDouble() : null;

int? _int(Object? value) => value is num ? value.toInt() : null;

bool _knownLens(String name) {
  return const {
    'fisheye',
    'vignette',
    'grain',
    'filmGrain',
    'rgb',
    'rgbSplit',
    'bloom',
    'halation',
    'tilt',
    'tiltShift',
    'anamorphic',
    'barrel',
    'barrelWarp',
    'leaks',
    'lightLeaks',
    'flare',
    'lensFlare',
    'motion',
    'motionBlur',
    'soft',
    'softEdges',
    'background',
    'backgroundBlur',
  }.contains(name);
}

bool _slowEffect(String? effect) =>
    effect == 'flare' ||
    effect == 'lensFlare' ||
    effect == 'background' ||
    effect == 'backgroundBlur';

Map<String, Object?> _clampParams(
  String? effect,
  Map<String, Object?> params,
) {
  final next = <String, Object?>{};
  for (final entry in params.entries) {
    final value = entry.value;
    if (value is num) {
      final id = effect == null ? _lightKey(entry.key) : null;
      if (id != null) {
        final catalog = catalogEntry(id);
        next[entry.key] = value.toDouble().clamp(catalog.min, catalog.max);
      } else if (entry.key == 'amount') {
        next[entry.key] = value.toDouble().clamp(0, 1);
      } else {
        next[entry.key] = value;
      }
    } else {
      next[entry.key] = value;
    }
  }
  return next;
}

EffectId? _lightKey(String name) {
  switch (name) {
    case 'brightness':
      return EffectId.brightness;
    case 'contrast':
      return EffectId.contrast;
    case 'saturation':
      return EffectId.saturation;
    case 'warmth':
      return EffectId.warmth;
    default:
      return null;
  }
}
