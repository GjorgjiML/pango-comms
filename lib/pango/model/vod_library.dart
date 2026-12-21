// Icarus Pango addition — Apache-2.0
//
// Team folders for analyzed videos. The index is vod_library.json beside the
// analyses, not a Hive folder. A copy of each video lives in vods/<cache id>
// under the same home, so playback does not depend on the original path.
// Removing a video deletes the analysis and that copy. The original file stays.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/model/vod_id.dart';
import 'package:path/path.dart' as p;

/// Parent of the analyses folder. Production is %LOCALAPPDATA%\IcarusPango.
String pangoDataHome({String? analyses, Map<String, String>? environment}) {
  if (analyses != null) return p.dirname(analyses);
  return p.dirname(analysesRoot(environment: environment));
}

/// The folder name of an analysis cache. That is the membership key.
String vodCacheId(String cacheDir) => p.basename(p.normalize(cacheDir));

/// True when [id] is a single path segment, so it cannot escape `vods/`.
bool safeVodCacheId(String id) =>
    id.isNotEmpty &&
    id != '.' &&
    id != '..' &&
    !id.contains('/') &&
    !id.contains(r'\') &&
    !id.contains('..') &&
    p.basename(id) == id;

var _folderSeq = 0;

String newVodFolderId() {
  _folderSeq += 1;
  final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
  return '$micros${_folderSeq.toRadixString(16)}';
}

class VodFolder {
  const VodFolder({
    required this.id,
    required this.name,
    this.side,
    this.players = const [],
  });

  final String id;
  final String name;
  final RoundSide? side;
  final List<String> players;

  static VodFolder? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.trim().isEmpty) {
      return null;
    }
    final players = <String>[];
    final rawPlayers = json['players'];
    if (rawPlayers is List) {
      for (final player in rawPlayers) {
        if (player is String && player.trim().isNotEmpty) {
          players.add(player.trim());
        }
      }
    }
    return VodFolder(
      id: id,
      name: name.trim(),
      side: switch (json['side']) {
        'attack' => RoundSide.attack,
        'defense' => RoundSide.defense,
        _ => null,
      },
      players: players,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (side != null) 'side': side!.name,
        'players': players,
      };
}

class VodLibrary {
  const VodLibrary({this.folders = const [], this.membership = const {}});

  static const empty = VodLibrary();

  final List<VodFolder> folders;

  /// Cache id to folder id. A video is in one folder, or in none.
  final Map<String, String> membership;

  VodFolder? folder(String id) {
    for (final folder in folders) {
      if (folder.id == id) return folder;
    }
    return null;
  }

  /// Null when the video is unfiled or the folder is gone.
  String? folderOf(String cacheId) {
    final id = membership[cacheId];
    if (id == null || folder(id) == null) return null;
    return id;
  }

  VodLibrary assign(String cacheId, String? folderId) {
    final next = Map<String, String>.of(membership);
    if (folderId == null || folder(folderId) == null) {
      next.remove(cacheId);
    } else {
      next[cacheId] = folderId;
    }
    return VodLibrary(folders: folders, membership: next);
  }

  VodLibrary upsert(VodFolder folder) {
    final next = <VodFolder>[
      for (final existing in folders)
        if (existing.id == folder.id) folder else existing,
    ];
    if (!folders.any((existing) => existing.id == folder.id)) next.add(folder);
    return VodLibrary(folders: next, membership: membership);
  }

  VodLibrary removeFolder(String id) => VodLibrary(
        folders: [
          for (final folder in folders)
            if (folder.id != id) folder
        ],
        membership: {
          for (final entry in membership.entries)
            if (entry.value != id) entry.key: entry.value,
        },
      );

  factory VodLibrary.fromJson(Map<String, dynamic> json) {
    final folders = <VodFolder>[];
    final rawFolders = json['folders'];
    if (rawFolders is List) {
      for (final item in rawFolders) {
        if (item is Map) {
          final folder = VodFolder.fromJson(item.cast<String, dynamic>());
          if (folder != null) folders.add(folder);
        }
      }
    }
    final library = VodLibrary(folders: folders);
    final membership = <String, String>{};
    final raw = json['membership'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        final cacheId = entry.key.toString();
        final folderId = entry.value?.toString();
        if (cacheId.isEmpty ||
            folderId == null ||
            library.folder(folderId) == null) {
          continue;
        }
        membership[cacheId] = folderId;
      }
    }
    return VodLibrary(folders: folders, membership: membership);
  }

  Map<String, dynamic> toJson() => {
        'folders': [for (final folder in folders) folder.toJson()],
        'membership': membership,
      };
}

class VodLibraryStore {
  VodLibraryStore({String? home}) : home = home ?? pangoDataHome();

  final String home;

  File get file => File(p.join(home, 'vod_library.json'));

  Future<VodLibrary> load() async {
    if (!await file.exists()) return VodLibrary.empty;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return VodLibrary.empty;
      return VodLibrary.fromJson(decoded.cast<String, dynamic>());
    } catch (_) {
      return VodLibrary.empty;
    }
  }

  Future<void> save(VodLibrary library) async {
    await Directory(home).create(recursive: true);
    final encoded =
        const JsonEncoder.withIndent('  ').convert(library.toJson());
    final partial = File('${file.path}.partial');
    await partial.writeAsString('$encoded\n');
    if (await file.exists()) await file.delete();
    await partial.rename(file.path);
  }
}

class VodRollup {
  const VodRollup({
    required this.entry,
    required this.score,
    required this.positions,
    required this.abilities,
    required this.plays,
    required this.agents,
    required this.issues,
    this.positionNames = const {},
    this.abilityNames = const {},
    this.playNames = const {},
    this.agentNames = const {},
    this.copyPath,
  });

  final VodHistoryEntry entry;
  final int? score;
  final int positions;
  final int abilities;
  final int plays;
  final int agents;
  final Map<String, int> issues;

  /// How often each name was said. The weekly cards show the ones said most.
  final Map<String, int> positionNames;
  final Map<String, int> abilityNames;
  final Map<String, int> playNames;
  final Map<String, int> agentNames;
  final String? copyPath;

  bool get playable => copyPath != null || entry.videoExists;

  /// The copy when Icarus has one, otherwise the path stored on the analysis.
  String get openPath => copyPath ?? entry.videoPath;

  String get cacheId => vodCacheId(entry.cacheDir);
}

/// Call score and focus counts for one analyzed video.
VodRollup rollupFor(VodHistoryEntry entry, Analysis analysis,
    {String? copyPath}) {
  final lines = [
    for (final segment in analysis.segments) FocusLineIn.fromSegment(segment),
  ];
  final lexicon = FocusLexicon.forMap(analysis.map);
  final rating = rateTranscript(lines, lexicon);
  final hits = countFocus(lines, lexicon);
  int count(FocusKind kind) => hits.where((hit) => hit.kind == kind).length;
  Map<String, int> names(FocusKind kind) {
    final counts = <String, int>{};
    for (final hit in hits) {
      if (hit.kind != kind) continue;
      counts[hit.label] = (counts[hit.label] ?? 0) + 1;
    }
    return counts;
  }

  return VodRollup(
    entry: entry,
    score: shownAverage(
      rating,
      hasTranscript: analysis.segments.isNotEmpty,
      modelAverage: analysis.comms?.match?.averageScore,
    ),
    positions: count(FocusKind.position),
    abilities: count(FocusKind.ability),
    plays: count(FocusKind.play),
    agents: count(FocusKind.agent),
    issues: analysis.comms?.match?.issueCounts ?? const {},
    positionNames: names(FocusKind.position),
    abilityNames: names(FocusKind.ability),
    playNames: names(FocusKind.play),
    agentNames: names(FocusKind.agent),
    copyPath: copyPath,
  );
}

/// Monday of the local week [time] falls in.
DateTime vodWeekStart(DateTime time) {
  final local = time.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

const vodWeekMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatVodWeek(DateTime start) =>
    '${start.day} ${vodWeekMonths[start.month - 1]} ${start.year}';

class VodWeek {
  const VodWeek({
    required this.start,
    required this.videos,
    required this.averageScore,
    required this.positions,
    required this.abilities,
    required this.plays,
    required this.agents,
    required this.issues,
  });

  final DateTime start;
  final List<VodRollup> videos;
  final int? averageScore;
  final int positions;
  final int abilities;
  final int plays;
  final int agents;

  /// Highest count first. Ties break by the issue key.
  final List<MapEntry<String, int>> issues;
}

/// Newest week first. A week with no videos is absent.
List<VodWeek> vodWeeks(List<VodRollup> videos) {
  final groups = <DateTime, List<VodRollup>>{};
  for (final video in videos) {
    groups
        .putIfAbsent(vodWeekStart(video.entry.analyzedAt), () => [])
        .add(video);
  }
  final weeks = <VodWeek>[];
  for (final group in groups.entries) {
    final list = [...group.value]..sort(
        (a, b) => b.entry.analyzedAt.compareTo(a.entry.analyzedAt),
      );
    final scores = [for (final video in list) video.score].whereType<int>();
    final counted = scores.toList();
    final issues = <String, int>{};
    for (final video in list) {
      for (final issue in video.issues.entries) {
        issues[issue.key] = (issues[issue.key] ?? 0) + issue.value;
      }
    }
    final ranked = issues.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    weeks.add(VodWeek(
      start: group.key,
      videos: list,
      averageScore: counted.isEmpty
          ? null
          : (counted.reduce((a, b) => a + b) / counted.length).round(),
      positions: list.fold(0, (sum, video) => sum + video.positions),
      abilities: list.fold(0, (sum, video) => sum + video.abilities),
      plays: list.fold(0, (sum, video) => sum + video.plays),
      agents: list.fold(0, (sum, video) => sum + video.agents),
      issues: ranked,
    ));
  }
  weeks.sort((a, b) => b.start.compareTo(a.start));
  return weeks;
}

class VodBoard {
  const VodBoard({required this.library, required this.videos});

  final VodLibrary library;
  final List<VodRollup> videos;

  List<VodRollup> videosIn(String? folderId) => [
        for (final video in videos)
          if (library.folderOf(video.cacheId) == folderId) video,
      ];
}

class VodBoardQuery {
  const VodBoardQuery({this.analyses, this.home});

  final String? analyses;
  final String? home;

  @override
  bool operator ==(Object other) =>
      other is VodBoardQuery &&
      other.analyses == analyses &&
      other.home == home;

  @override
  int get hashCode => Object.hash(analyses, home);
}

final openVodFolderProvider = StateProvider<String?>((ref) => null);

final vodBoardProvider =
    FutureProvider.family<VodBoard, VodBoardQuery>((ref, query) {
  if (query.analyses == null && query.home == null) {
    ref.watch(vodHistoryProvider);
  }
  return loadVodBoard(analyses: query.analyses, home: query.home);
});

Future<VodBoard> loadVodBoard({String? analyses, String? home}) async {
  final dataHome = home ?? pangoDataHome(analyses: analyses);
  final entries = await listVodHistory(root: analyses);
  final library = await VodLibraryStore(home: dataHome).load();
  final videos = <VodRollup>[];
  for (final entry in entries) {
    final copy = await findVodCopy(vodCacheId(entry.cacheDir), home: dataHome);
    Analysis? analysis;
    try {
      analysis = Analysis.parse(
        await File(p.join(entry.cacheDir, 'analysis.json')).readAsString(),
      );
    } catch (_) {
      analysis = null;
    }
    videos.add(
      analysis == null
          ? VodRollup(
              entry: entry,
              score: null,
              positions: 0,
              abilities: 0,
              plays: 0,
              agents: 0,
              issues: const {},
              copyPath: copy,
            )
          : rollupFor(entry, analysis, copyPath: copy),
    );
  }
  return VodBoard(library: library, videos: videos);
}

final _copies = <String, Future<String?>>{};

/// Copies [sourcePath] to `<home>/vods/<cacheId>/<file name>` when the copy
/// is missing or a different size. A second call waits for the first.
/// Returns the copy path, or null when there is nothing to play.
Future<String?> ensureVodCopy(
  String cacheId,
  String sourcePath, {
  String? home,
}) {
  if (!safeVodCacheId(cacheId)) return Future<String?>.value();
  final key = '${home ?? ''}|$cacheId';
  final existing = _copies[key];
  if (existing != null) return existing;
  final future = _copyVod(cacheId, sourcePath, home: home);
  _copies[key] = future;
  return future.whenComplete(() => _copies.remove(key));
}

Future<String?> _copyVod(
  String cacheId,
  String sourcePath, {
  String? home,
}) async {
  final name = p.basename(sourcePath);
  if (name.isEmpty || name == '.' || name == '..') return null;
  final dest = File(p.join(home ?? pangoDataHome(), 'vods', cacheId, name));
  if (p.equals(p.normalize(p.absolute(dest.path)),
      p.normalize(p.absolute(sourcePath)))) {
    return dest.path;
  }
  final source = File(sourcePath);
  final sourceExists = await source.exists();
  if (await dest.exists()) {
    final destLength = await dest.length();
    if (destLength > 0 &&
        (!sourceExists || destLength == await source.length())) {
      return dest.path;
    }
  }
  if (!sourceExists) return null;
  await dest.parent.create(recursive: true);
  final partial = File('${dest.path}.partial');
  try {
    await source.copy(partial.path);
    if (await dest.exists()) await dest.delete();
    await partial.rename(dest.path);
    return dest.path;
  } on FileSystemException {
    if (await dest.exists() && await dest.length() > 0) return dest.path;
    return null;
  }
}

Future<String?> findVodCopy(String cacheId, {String? home}) async {
  if (!safeVodCacheId(cacheId)) return null;
  final dir = Directory(p.join(home ?? pangoDataHome(), 'vods', cacheId));
  if (!await dir.exists()) return null;
  await for (final entity in dir.list()) {
    if (entity is! File || entity.path.endsWith('.partial')) continue;
    if (await entity.length() > 0) return entity.path;
  }
  return null;
}

/// Deletes `<home>/vods/<cacheId>` and nothing outside it.
Future<void> deleteVodCopy(String cacheId, {String? home}) async {
  if (!safeVodCacheId(cacheId)) {
    throw ArgumentError('Not a video copy: $cacheId');
  }
  final root = Directory(p.join(home ?? pangoDataHome(), 'vods'));
  final target = Directory(p.join(root.path, cacheId));
  if (!await target.exists()) return;
  final parent = p.normalize(await root.resolveSymbolicLinks());
  final folder = p.normalize(await target.resolveSymbolicLinks());
  if (!p.equals(p.dirname(folder), parent)) {
    throw ArgumentError('Not a video copy: $cacheId');
  }
  await target.delete(recursive: true);
}

/// Deletes the analysis, the Icarus copy, and the folder membership.
/// The original video file is not deleted.
Future<void> removeVodFromReplays(
  String cacheDir, {
  String? analyses,
  String? home,
}) async {
  final id = vodCacheId(cacheDir);
  final dataHome = home ?? pangoDataHome(analyses: analyses);
  await deleteVodAnalysis(cacheDir, root: analyses);
  await deleteVodCopy(id, home: dataHome);
  final store = VodLibraryStore(home: dataHome);
  final library = await store.load();
  if (library.membership.containsKey(id)) {
    await store.save(library.assign(id, null));
  }
}
