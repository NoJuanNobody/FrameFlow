import 'dart:convert';

/// One clip on the main track. Times are seconds on the source.
class EditClip {
  const EditClip({
    required this.id,
    required this.src,
    required this.inPoint,
    required this.outPoint,
    this.speed = 1,
    this.reverse = false,
  });

  final String id;
  final String src;
  final double inPoint;
  final double outPoint;
  final double speed;
  final bool reverse;

  double get sourceLength {
    final length = outPoint - inPoint;
    return length < 0 ? 0 : length;
  }

  double get timelineLength {
    final speedSafe = speed <= 0 ? 1 : speed;
    return sourceLength / speedSafe;
  }

  EditClip copyWith({
    String? id,
    String? src,
    double? inPoint,
    double? outPoint,
    double? speed,
    bool? reverse,
  }) {
    return EditClip(
      id: id ?? this.id,
      src: src ?? this.src,
      inPoint: inPoint ?? this.inPoint,
      outPoint: outPoint ?? this.outPoint,
      speed: speed ?? this.speed,
      reverse: reverse ?? this.reverse,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'src': src,
    'in': inPoint,
    'out': outPoint,
    'speed': speed,
    'reverse': reverse,
  };

  factory EditClip.fromJson(Map<String, Object?> json) {
    return EditClip(
      id: json['id']! as String,
      src: json['src']! as String,
      inPoint: (json['in'] as num).toDouble(),
      outPoint: (json['out'] as num).toDouble(),
      speed: (json['speed'] as num?)?.toDouble() ?? 1,
      reverse: json['reverse'] as bool? ?? false,
    );
  }
}

class EditLayer {
  const EditLayer({
    required this.id,
    required this.type,
    required this.start,
    required this.end,
    this.effect,
    this.params = const {},
  });

  final String id;

  /// `lens` or `adjust`.
  final String type;
  final String? effect;
  final Map<String, Object?> params;
  final double start;
  final double end;

  EditLayer copyWith({
    String? id,
    String? type,
    String? effect,
    Map<String, Object?>? params,
    double? start,
    double? end,
  }) {
    return EditLayer(
      id: id ?? this.id,
      type: type ?? this.type,
      effect: effect ?? this.effect,
      params: params ?? this.params,
      start: start ?? this.start,
      end: end ?? this.end,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    'effect': effect,
    'params': params,
    'start': start,
    'end': end,
  };

  factory EditLayer.fromJson(Map<String, Object?> json) {
    return EditLayer(
      id: json['id']! as String,
      type: json['type']! as String,
      effect: json['effect'] as String?,
      params: Map<String, Object?>.from(json['params'] as Map? ?? const {}),
      start: (json['start'] as num).toDouble(),
      end: (json['end'] as num).toDouble(),
    );
  }
}

class EditCanvas {
  const EditCanvas({this.aspect = '9:16', this.fps = 30});

  final String aspect;
  final int fps;

  Map<String, Object?> toJson() => {'aspect': aspect, 'fps': fps};

  factory EditCanvas.fromJson(Map<String, Object?> json) {
    return EditCanvas(
      aspect: json['aspect'] as String? ?? '9:16',
      fps: (json['fps'] as num?)?.toInt() ?? 30,
    );
  }
}

/// The edit decision list. The UI draws it. Only [TimelineEditor] changes it.
class EditProject {
  const EditProject({
    this.canvas = const EditCanvas(),
    this.clips = const [],
    this.layers = const [],
  });

  final EditCanvas canvas;
  final List<EditClip> clips;
  final List<EditLayer> layers;

  double get duration => clips.fold(0, (sum, clip) => sum + clip.timelineLength);

  EditProject copyWith({
    EditCanvas? canvas,
    List<EditClip>? clips,
    List<EditLayer>? layers,
  }) {
    return EditProject(
      canvas: canvas ?? this.canvas,
      clips: clips ?? this.clips,
      layers: layers ?? this.layers,
    );
  }

  Map<String, Object?> toJson() => {
    'canvas': canvas.toJson(),
    'clips': [for (final clip in clips) clip.toJson()],
    'layers': [for (final layer in layers) layer.toJson()],
  };

  String toJsonString() => jsonEncode(toJson());

  factory EditProject.fromJson(Map<String, Object?> json) {
    return EditProject(
      canvas: EditCanvas.fromJson(
        Map<String, Object?>.from(json['canvas'] as Map? ?? const {}),
      ),
      clips: [
        for (final raw in json['clips'] as List? ?? const [])
          EditClip.fromJson(Map<String, Object?>.from(raw as Map)),
      ],
      layers: [
        for (final raw in json['layers'] as List? ?? const [])
          EditLayer.fromJson(Map<String, Object?>.from(raw as Map)),
      ],
    );
  }

  factory EditProject.decode(String source) {
    return EditProject.fromJson(jsonDecode(source) as Map<String, Object?>);
  }

  /// What the agent is allowed to see: ids and params, no file paths.
  Map<String, Object?> toAgentView() => {
    'canvas': canvas.toJson(),
    'duration': duration,
    'clips': [
      for (final clip in clips)
        {
          'id': clip.id,
          'in': clip.inPoint,
          'out': clip.outPoint,
          'speed': clip.speed,
          'reverse': clip.reverse,
        },
    ],
    'layers': [for (final layer in layers) layer.toJson()],
  };
}

class TimelineEditor {
  TimelineEditor({EditProject? project}) : project = project ?? const EditProject();

  EditProject project;
  final List<EditProject> _undo = [];
  final List<EditProject> _redo = [];
  final List<String> commands = [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _commit(String command, EditProject next) {
    _undo.add(project);
    _redo.clear();
    project = next;
    commands.add(command);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(project);
    project = _undo.removeLast();
    commands.add('undo');
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(project);
    project = _redo.removeLast();
    commands.add('redo');
  }

  void replaceClips(List<EditClip> clips, {String command = 'replace'}) {
    _commit(command, project.copyWith(clips: clips));
  }

  /// Loads the four derived versions as the starting timeline.
  void loadVersions(
    Map<String, String> sources, {
    double eachSeconds = 4,
    Map<String, double>? durations,
  }) {
    final clips = <EditClip>[];
    var index = 1;
    for (final entry in sources.entries) {
      final length = durations?[entry.key] ?? eachSeconds;
      clips.add(
        EditClip(
          id: 'c$index',
          src: entry.value,
          inPoint: 0,
          outPoint: length > 0.2 ? length : eachSeconds,
        ),
      );
      index += 1;
    }
    _commit('load', project.copyWith(clips: clips, layers: const []));
  }

  void trim(String clipId, {double? inPoint, double? outPoint}) {
    final next = [
      for (final clip in project.clips)
        if (clip.id == clipId)
          clip.copyWith(
            inPoint: inPoint ?? clip.inPoint,
            outPoint: outPoint ?? clip.outPoint,
          )
        else
          clip,
    ];
    _commit('trim', project.copyWith(clips: next));
  }

  void nudgeTrim(String clipId, {double inDelta = 0, double outDelta = 0}) {
    final clip = _clip(clipId);
    if (clip == null) return;
    final newIn = (clip.inPoint + inDelta).clamp(0, clip.outPoint - 0.1);
    final newOut = (clip.outPoint + outDelta).clamp(clip.inPoint + 0.1, 1e9);
    trim(clipId, inPoint: newIn.toDouble(), outPoint: newOut.toDouble());
  }

  void setSpeed(String clipId, double speed) {
    final safe = speed.clamp(0.125, 16).toDouble();
    final next = [
      for (final clip in project.clips)
        if (clip.id == clipId) clip.copyWith(speed: safe) else clip,
    ];
    _commit('speed', project.copyWith(clips: next));
  }

  void setReverse(String clipId, bool reverse) {
    final next = [
      for (final clip in project.clips)
        if (clip.id == clipId) clip.copyWith(reverse: reverse) else clip,
    ];
    _commit('reverse', project.copyWith(clips: next));
  }

  void move(String clipId, int index) {
    final clips = [...project.clips];
    final current = clips.indexWhere((clip) => clip.id == clipId);
    if (current < 0) return;
    final clip = clips.removeAt(current);
    var target = index;
    if (target < 0) target = 0;
    if (target > clips.length) target = clips.length;
    clips.insert(target, clip);
    _commit('move', project.copyWith(clips: clips));
  }

  void duplicate(String clipId) {
    final clips = <EditClip>[];
    for (final clip in project.clips) {
      clips.add(clip);
      if (clip.id == clipId) {
        clips.add(clip.copyWith(id: _nextId('c')));
      }
    }
    _commit('duplicate', project.copyWith(clips: clips));
  }

  void deleteClip(String clipId) {
    _commit(
      'delete',
      project.copyWith(
        clips: [for (final clip in project.clips) if (clip.id != clipId) clip],
      ),
    );
  }

  /// Splits the clip under [time] (timeline seconds) at the playhead.
  void splitAt(double time) {
    final clips = <EditClip>[];
    var cursor = 0.0;
    var did = false;
    for (final clip in project.clips) {
      final length = clip.timelineLength;
      final hit = !did && time > cursor && time < cursor + length;
      if (!hit) {
        clips.add(clip);
      } else {
        final local = (time - cursor) * (clip.speed <= 0 ? 1 : clip.speed);
        final cut = clip.inPoint + local;
        clips.add(clip.copyWith(outPoint: cut));
        clips.add(clip.copyWith(id: _nextId('c'), inPoint: cut));
        did = true;
      }
      cursor += length;
    }
    if (did) _commit('split', project.copyWith(clips: clips));
  }

  EditLayer addLayer({
    required String type,
    String? effect,
    Map<String, Object?> params = const {},
    double? start,
    double? end,
  }) {
    final begin = start ?? 0;
    final layer = EditLayer(
      id: _nextId('l'),
      type: type,
      effect: effect,
      params: params,
      start: begin,
      end: end ?? begin + 3,
    );
    _commit('addLayer', project.copyWith(layers: [...project.layers, layer]));
    return layer;
  }

  void setLayerParam(String layerId, String key, Object? value) {
    final next = [
      for (final layer in project.layers)
        if (layer.id == layerId)
          layer.copyWith(params: {...layer.params, key: value})
        else
          layer,
    ];
    _commit('setParam', project.copyWith(layers: next));
  }

  void moveLayer(String layerId, {required double start, required double end}) {
    final next = [
      for (final layer in project.layers)
        if (layer.id == layerId) layer.copyWith(start: start, end: end) else layer,
    ];
    _commit('moveLayer', project.copyWith(layers: next));
  }

  void deleteLayer(String layerId) {
    _commit(
      'deleteLayer',
      project.copyWith(
        layers: [for (final layer in project.layers) if (layer.id != layerId) layer],
      ),
    );
  }

  EditClip? _clip(String id) {
    for (final clip in project.clips) {
      if (clip.id == id) return clip;
    }
    return null;
  }

  String _nextId(String prefix) {
    final ids = {
      for (final clip in project.clips) clip.id,
      for (final layer in project.layers) layer.id,
    };
    var n = 1;
    while (ids.contains('$prefix$n')) {
      n += 1;
    }
    return '$prefix$n';
  }
}
