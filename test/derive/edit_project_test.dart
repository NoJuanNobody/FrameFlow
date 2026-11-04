import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/edit_graph.dart';
import 'package:frameflow/derive/edit_project.dart';

void main() {
  test('undo, redo, split, and nudge stay on the editor', () {
    final editor = TimelineEditor();
    editor.loadVersions({'slow': '/tmp/secret/slow.mp4'});
    editor.trim('c1', inPoint: 0.2, outPoint: 3);
    editor.nudgeTrim('c1', inDelta: 0.1);
    expect(editor.project.clips.single.inPoint, closeTo(0.3, 0.001));
    editor.splitAt(1);
    expect(editor.project.clips, hasLength(2));
    editor.undo();
    expect(editor.project.clips, hasLength(1));
    editor.redo();
    expect(editor.project.clips, hasLength(2));
  });

  test('the agent view has ids and no file paths', () {
    final editor = TimelineEditor();
    editor.loadVersions({'slow': '/tmp/secret/slow.mp4'});
    final view = editor.project.toAgentView().toString();
    expect(view, contains('c1'));
    expect(view, isNot(contains('/tmp/secret')));
    expect(view, isNot(contains('src')));
  });

  test('the edit graph trims, retimes, and windows a vignette', () {
    final editor = TimelineEditor();
    editor.loadVersions({'slow': 'slow.mp4'}, eachSeconds: 4);
    editor.setSpeed('c1', 0.5);
    editor.addLayer(type: 'lens', effect: 'vignette', start: 1, end: 2);
    final graph = editFilterGraph(editor.project);
    expect(graph, contains('trim=start=0:end=4'));
    expect(graph, contains('setpts=(PTS-STARTPTS)/0.5'));
    expect(graph, contains('vignette'));
    expect(graph, contains('enable='));
  });
}
