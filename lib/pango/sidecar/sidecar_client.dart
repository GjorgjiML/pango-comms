// Icarus Pango addition — Apache-2.0
//
// Talks to the Python analysis sidecar (sidecar/, SPEC.md §6): one long-lived
// process, NDJSON requests on stdin, events and results on stdout, logs on
// stderr. Each request gets its own event stream that ends with its result or
// error. If the process dies, every request in flight fails with a plain
// message and the next request starts a fresh process.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pango/pango/model/analysis.dart';
import 'package:path/path.dart' as p;

sealed class SidecarEvent {
  const SidecarEvent();
}

class SidecarProgress extends SidecarEvent {
  const SidecarProgress(this.stage, this.pct, this.message);

  final String stage;
  final double pct;
  final String message;
}

class SidecarRound extends SidecarEvent {
  const SidecarRound(this.round);

  final AnalysisRound round;
}

class SidecarSegments extends SidecarEvent {
  const SidecarSegments(this.round, this.segments);

  final int round;
  final List<TranscriptSegment> segments;
}

class SidecarComms extends SidecarEvent {
  const SidecarComms(this.round);

  final CommsRound round;
}

class SidecarCaption extends SidecarEvent {
  const SidecarCaption({
    required this.text,
    required this.rawText,
    required this.confidence,
    required this.source,
    required this.startMs,
    required this.endMs,
  });

  final String text;
  final String rawText;
  final double confidence;
  final String source;
  final int startMs;
  final int endMs;
}

class SidecarHealth extends SidecarEvent {
  const SidecarHealth({
    required this.fps,
    required this.gameSilent,
    required this.commsMissing,
    required this.elapsedMs,
  });

  final double fps;
  final bool gameSilent;
  final bool commsMissing;
  final int elapsedMs;
}

class SidecarResult extends SidecarEvent {
  const SidecarResult(this.result);

  final Map<String, dynamic> result;
}

class SidecarFailure extends SidecarEvent implements Exception {
  const SidecarFailure(this.code, this.message, this.userMessage);

  final String code;
  final String message;
  final String userMessage;

  bool get cancelled => code == 'CANCELLED';

  @override
  String toString() => 'SidecarFailure($code: $message)';
}

/// The command that starts the sidecar.
class SidecarCommand {
  const SidecarCommand(this.executable, this.arguments,
      {this.workingDirectory});

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;

  /// `uv run --directory <sidecar> pango-sidecar`. The sidecar folder comes
  /// from PANGO_SIDECAR_DIR, or from [findSidecarDir]. uv is the one on PATH,
  /// else the copy the Downloads panel installed under the storage folder.
  static SidecarCommand? resolve(
      {Map<String, String>? environment, String? managedUv}) {
    final env = environment ?? Platform.environment;
    final dir = sidecarDir(environment: env);
    if (dir == null) return null;
    final ownUv = managedUv;
    final uv = ownUv != null && File(ownUv).existsSync() && !_uvOnPath(env)
        ? ownUv
        : 'uv';
    return SidecarCommand(
        uv, ['run', '--frozen', '--inexact', '--directory', dir, 'pango-sidecar'],
        workingDirectory: dir);
  }

  static String? sidecarDir({
    Map<String, String>? environment,
    String? executableDir,
    String? currentDir,
  }) =>
      (environment ?? Platform.environment)['PANGO_SIDECAR_DIR'] ??
      findSidecarDir(
        executableDir: executableDir ?? p.dirname(Platform.resolvedExecutable),
        currentDir: currentDir ?? Directory.current.path,
      );

  static bool _uvOnPath(Map<String, String> env) {
    final exe = Platform.isWindows ? 'uv.exe' : 'uv';
    return (env['PATH'] ?? '')
        .split(Platform.isWindows ? ';' : ':')
        .any((d) => d.isNotEmpty && File(p.join(d, exe)).existsSync());
  }
}

/// The analysis engine's project directory.
///
/// A `sidecar` folder that already has a `.venv` wins, which is how a dev
/// build finds the engine in the repo. Next is `sidecar.path` beside the
/// executable: one line, the project directory. Then a project that has no
/// environment yet, which the Downloads panel can set up.
String? findSidecarDir({
  required String executableDir,
  required String currentDir,
}) {
  final ready = _walkFor(executableDir, _ready) ?? _walkFor(currentDir, _ready);
  if (ready != null) return ready;
  final pointed = _pointedSidecar(executableDir);
  if (pointed != null) return pointed;
  return _walkFor(executableDir, _project) ?? _walkFor(currentDir, _project);
}

bool _project(String dir) => File(p.join(dir, 'pyproject.toml')).existsSync();

bool _ready(String dir) =>
    _project(dir) && Directory(p.join(dir, '.venv')).existsSync();

String? _walkFor(String start, bool Function(String dir) match) {
  var dir = start;
  while (true) {
    final candidate = p.join(dir, 'sidecar');
    if (match(candidate)) return candidate;
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

String? _pointedSidecar(String executableDir) {
  final file = File(p.join(executableDir, 'sidecar.path'));
  if (!file.existsSync()) return null;
  final target = file.readAsStringSync().trim();
  if (target.isEmpty || !_project(target)) return null;
  return target;
}

typedef ProcessStarter = Future<Process> Function(
    String executable, List<String> arguments,
    {String? workingDirectory});

Future<Process> _startProcess(String executable, List<String> arguments,
        {String? workingDirectory}) =>
    Process.start(executable, arguments, workingDirectory: workingDirectory);

class SidecarRequest {
  SidecarRequest._(this.id, this.events);

  final String id;

  /// Progress and partial events, then exactly one [SidecarResult] or
  /// [SidecarFailure], then done.
  final Stream<SidecarEvent> events;
}

class SidecarClient {
  SidecarClient(this.command,
      {ProcessStarter? start, SidecarCommand? Function()? resolveCommand})
      : _start = start ?? _startProcess,
        _resolveCommand = resolveCommand;

  static const crashedMessage =
      'The analysis engine stopped unexpectedly. Try again.';
  static const missingMessage =
      'The analysis engine could not be started. Check that uv is installed and the sidecar folder is set up.';

  final SidecarCommand? command;
  final SidecarCommand? Function()? _resolveCommand;
  final ProcessStarter _start;
  final _pending = <String, StreamController<SidecarEvent>>{};
  final _log = <String>[];
  Process? _process;
  Future<Process>? _starting;
  var _nextId = 0;

  /// The last lines the sidecar wrote to stderr, for "show details".
  List<String> get recentLog => List.unmodifiable(_log);

  SidecarRequest request(String method, Map<String, dynamic> params) {
    final id = '${++_nextId}';
    final controller = StreamController<SidecarEvent>();
    _pending[id] = controller;
    () async {
      try {
        final process = await _ensureStarted();
        process.stdin.writeln(
            jsonEncode({'id': id, 'method': method, 'params': params}));
      } catch (e) {
        _finish(
            id, SidecarFailure('SIDECAR_UNAVAILABLE', '$e', missingMessage));
      }
    }();
    return SidecarRequest._(id, controller.stream);
  }

  /// The request's result, or throws its [SidecarFailure].
  Future<Map<String, dynamic>> call(String method,
      [Map<String, dynamic> params = const {}]) async {
    await for (final event in request(method, params).events) {
      if (event is SidecarResult) return event.result;
      if (event is SidecarFailure) throw event;
    }
    throw const SidecarFailure('NO_RESULT', 'stream ended', crashedMessage);
  }

  /// Asks the sidecar to stop request [id]; it then fails with CANCELLED.
  Future<void> cancel(String id) async {
    final process = _process;
    if (process == null || !_pending.containsKey(id)) return;
    process.stdin.writeln(jsonEncode({
      'id': 'cancel-$id',
      'method': 'cancel',
      'params': {'id': id}
    }));
  }

  /// Stops the running sidecar process and waits briefly for it to exit so
  /// Windows releases file locks in `.venv` before `uv sync`. The next request
  /// starts a fresh process.
  Future<void> stop() async {
    final process = _process;
    _process = null;
    if (process != null) {
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        // Best-effort wait; proceed if the OS takes longer to reap it.
      }
    }
    for (final id in _pending.keys.toList()) {
      _finish(id,
          const SidecarFailure('RESTARTED', 'sidecar stopped', crashedMessage));
    }
  }

  /// No request is waiting for an answer.
  bool get idle => _pending.isEmpty;

  Future<void> dispose() async {
    final process = _process;
    _process = null;
    process?.kill();
    for (final id in _pending.keys.toList()) {
      _finish(id,
          const SidecarFailure('DISPOSED', 'client disposed', crashedMessage));
    }
  }

  Future<Process> _ensureStarted() {
    final running = _process;
    if (running != null) return Future.value(running);
    return _starting ??= () async {
      final cmd = _resolveCommand?.call() ?? command;
      if (cmd == null) {
        throw StateError('sidecar folder not found');
      }
      try {
        final process = await _start(cmd.executable, cmd.arguments,
            workingDirectory: cmd.workingDirectory);
        process.stdin.encoding = utf8;
        _attach(process);
        _process = process;
        return process;
      } finally {
        _starting = null;
      }
    }();
  }

  void _attach(Process process) {
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine);
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      _log.add(line);
      if (_log.length > 200) _log.removeAt(0);
    });
    process.exitCode.then((code) {
      if (!identical(_process, process)) return;
      _process = null;
      for (final id in _pending.keys.toList()) {
        _finish(
            id,
            SidecarFailure(
                'SIDECAR_CRASHED', 'exit code $code', crashedMessage));
      }
    });
  }

  void _onLine(String line) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      _log.add('[stdout, not protocol] $line');
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    final id = decoded['id']?.toString();
    final controller = _pending[id];
    if (id == null || controller == null) return;
    if (decoded.containsKey('result')) {
      _finish(
          id,
          SidecarResult(
              (decoded['result'] as Map?)?.cast<String, dynamic>() ?? {}));
    } else if (decoded['error'] is Map) {
      final error = (decoded['error'] as Map).cast<String, dynamic>();
      final message = '${error['message'] ?? ''}';
      _finish(
          id,
          SidecarFailure('${error['code'] ?? 'ERROR'}', message,
              '${error['userMessage'] ?? message}'));
    } else {
      final event = _event(decoded);
      if (event != null) controller.add(event);
    }
  }

  SidecarEvent? _event(Map<String, dynamic> json) {
    try {
      return switch (json['event']) {
        'progress' => SidecarProgress('${json['stage']}',
            (json['pct'] as num?)?.toDouble() ?? 0, '${json['message'] ?? ''}'),
        'round' => SidecarRound(AnalysisRound.fromJson(
            (json['round'] as Map).cast<String, dynamic>())),
        'segments' => SidecarSegments((json['round'] as num).toInt(), [
            for (final s in json['segments'] as List)
              TranscriptSegment.fromJson((s as Map).cast<String, dynamic>())
          ]),
        'comms' => SidecarComms(CommsRound.fromJson(
            (json['round'] as Map).cast<String, dynamic>())),
        'caption' => SidecarCaption(
            text: '${json['text'] ?? ''}',
            rawText: '${json['rawText'] ?? json['text'] ?? ''}',
            confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
            source: '${json['source'] ?? 'asr'}',
            startMs: (json['startMs'] as num?)?.toInt() ?? 0,
            endMs: (json['endMs'] as num?)?.toInt() ?? 0,
          ),
        'health' => SidecarHealth(
            fps: (json['fps'] as num?)?.toDouble() ?? 0,
            gameSilent: json['gameSilent'] == true,
            commsMissing: json['commsMissing'] == true,
            elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
          ),
        _ => null,
      };
    } catch (e) {
      _log.add('[bad event] $e: $json');
      return null;
    }
  }

  void _finish(String id, SidecarEvent last) {
    final controller = _pending.remove(id);
    if (controller == null) return;
    controller.add(last);
    controller.close();
  }
}
