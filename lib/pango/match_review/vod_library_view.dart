// Icarus Pango addition — Apache-2.0
//
// Replays: team folders, the videos not in a folder, and the open folder's
// weekly rollup. Copies of the video files are started here so a later open
// can play the copy when the original path is gone.

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pango/const/maps.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/comms/comms_dashboard.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/comms/comms_report.dart';
import 'package:pango/pango/match_review/match_review_setup.dart';
import 'package:pango/pango/match_review/vod_week_pdf.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/widgets/context_menu_region.dart';
import 'package:pango/widgets/custom_text_field.dart';
import 'package:pango/widgets/confirm_alert_dialog.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class VodLibraryView extends ConsumerStatefulWidget {
  const VodLibraryView({super.key, this.home, this.analyses});

  /// Icarus Pango data folder. Null uses the real one. Tests pass their own.
  final String? home;

  /// Analyses folder. Null uses the real one.
  final String? analyses;

  @override
  ConsumerState<VodLibraryView> createState() => _VodLibraryViewState();
}

class _VodLibraryViewState extends ConsumerState<VodLibraryView> {
  final _startedCopies = <String>{};

  VodBoardQuery get _query =>
      VodBoardQuery(analyses: widget.analyses, home: widget.home);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _backfillNow());
  }

  void _backfillNow() {
    if (!mounted) return;
    final board = ref.read(vodBoardProvider(_query)).asData?.value;
    if (board != null) _backfill(board);
  }

  void _backfill(VodBoard board) {
    for (final video in board.videos) {
      if (!_startedCopies.add(video.cacheId)) continue;
      if (video.copyPath != null || !video.entry.videoExists) continue;
      unawaited(ensureVodCopy(
        video.cacheId,
        video.entry.videoPath,
        home: widget.home,
      ));
    }
  }

  void _reload() {
    ref.invalidate(vodHistoryProvider);
    ref.invalidate(vodBoardProvider(_query));
  }

  Future<void> _createFolder() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) return;
    try {
      final folder = VodFolder(id: newVodFolderId(), name: trimmed);
      final store = VodLibraryStore(home: widget.home);
      final library = await store.load();
      await store.save(library.upsert(folder));
      if (!mounted) return;
      ref.read(openVodFolderProvider.notifier).state = folder.id;
      _reload();
    } catch (_) {
      if (!mounted) return;
      Settings.showToast(
        message: PangoStrings.saveFolderFailed,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(vodBoardProvider(_query), (_, next) {
      final board = next.asData?.value;
      if (board != null) _backfill(board);
    });
    final openId = ref.watch(openVodFolderProvider);
    final board = ref.watch(vodBoardProvider(_query));
    if (openId != null) {
      return board.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _BoardError('$error'),
        data: (data) {
          final folder = data.library.folder(openId);
          if (folder == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (ref.read(openVodFolderProvider) == openId) {
                ref.read(openVodFolderProvider.notifier).state = null;
              }
            });
            return const SizedBox.shrink();
          }
          return _FolderPage(
            folder: folder,
            videos: data.videosIn(openId),
            library: data.library,
            query: _query,
            onChanged: _reload,
          );
        },
      );
    }
    return _Home(
      board: board.asData?.value,
      error: board.hasError ? '${board.error}' : null,
      onCreate: _createFolder,
      onOpenFolder: (id) => ref.read(openVodFolderProvider.notifier).state = id,
      onChanged: _reload,
      query: _query,
    );
  }
}

class _Home extends ConsumerWidget {
  const _Home({
    required this.board,
    required this.error,
    required this.onCreate,
    required this.onOpenFolder,
    required this.onChanged,
    required this.query,
  });

  final VodBoard? board;
  final String? error;
  final VoidCallback onCreate;
  final ValueChanged<String> onOpenFolder;
  final VoidCallback onChanged;
  final VodBoardQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final folders = board?.library.folders ?? const <VodFolder>[];
    final unfiled = board?.videosIn(null) ?? const <VodRollup>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                PangoStrings.videos,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.mutedForeground,
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey('pango-new-folder'),
                onPressed: onCreate,
                child: const Text(PangoStrings.newFolder),
              ),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(error!, style: TextStyle(color: theme.destructive)),
            ),
          if (folders.isNotEmpty) ...[
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: folders.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final folder = folders[index];
                  return _FolderCard(
                    folder: folder,
                    videos: board!.videosIn(folder.id),
                    onOpen: () => onOpenFolder(folder.id),
                    onDrop: (video) =>
                        fileVod(video, folder.id, query, onChanged),
                    onRename: () =>
                        renameVodFolder(context, folder, query, onChanged),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(
              PangoStrings.dragOntoFolder,
              style: TextStyle(fontSize: 12, color: theme.mutedForeground),
            ),
            const SizedBox(height: 8),
          ],
          if (unfiled.isNotEmpty) ...[
            if (folders.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  PangoStrings.unfiled,
                  style: TextStyle(fontSize: 12, color: theme.mutedForeground),
                ),
              ),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: unfiled.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) => _VideoCard(
                  video: unfiled[index],
                  library: board!.library,
                  query: query,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FolderPage extends ConsumerWidget {
  const _FolderPage({
    required this.folder,
    required this.videos,
    required this.library,
    required this.query,
    required this.onChanged,
  });

  final VodFolder folder;
  final List<VodRollup> videos;
  final VodLibrary library;
  final VodBoardQuery query;
  final VoidCallback onChanged;

  Future<void> _exportPdf(BuildContext context, int weak) async {
    final chosen = await _askPdfPath(weeklyReviewPdfName(folder.name));
    if (chosen == null || !context.mounted) return;
    try {
      final bytes = await buildVodWeekPdf(
        folderName: folder.name,
        videos: videos,
        weakRoundScore: weak,
      );
      await File(chosen).writeAsBytes(bytes);
      if (!context.mounted) return;
      await showReportFolder(chosen);
    } catch (_) {
      if (!context.mounted) return;
      Settings.showToast(
        message: PangoStrings.exportFailed,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
    }
  }

  Future<String?> _askPdfPath(String name) async {
    final home = Platform.environment['USERPROFILE'];
    final downloads = home == null ? null : p.join(home, 'Downloads');
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: PangoStrings.saveWeeklyPdf,
      fileName: name,
      initialDirectory: downloads != null && Directory(downloads).existsSync()
          ? downloads
          : null,
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (chosen == null) return null;
    return chosen.toLowerCase().endsWith('.pdf') ? chosen : '$chosen.pdf';
  }

  Future<void> _deleteFolder(BuildContext context, WidgetRef ref) async {
    final yes = await ConfirmAlertDialog.show(
      context: context,
      title: PangoStrings.removeFolderTitle,
      content: PangoStrings.removeFolderBody,
      confirmText: PangoStrings.removeFolder,
      cancelText: PangoStrings.cancel,
      isDestructive: true,
    );
    if (!yes || !context.mounted) return;
    try {
      final store = VodLibraryStore(home: query.home);
      final library = await store.load();
      await store.save(library.removeFolder(folder.id));
      if (!context.mounted) return;
      ref.read(openVodFolderProvider.notifier).state = null;
      onChanged();
    } catch (_) {
      if (!context.mounted) return;
      Settings.showToast(
        message: PangoStrings.saveFolderFailed,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final weak = ref.watch(
      assetsControllerProvider.select((state) => state.settings.weakRoundScore),
    );
    final weeks = vodWeeks(videos);
    final muted = TextStyle(fontSize: 12, color: theme.mutedForeground);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(
            children: [
              TextButton.icon(
                key: const ValueKey('pango-folder-back'),
                onPressed: () =>
                    ref.read(openVodFolderProvider.notifier).state = null,
                icon: Icon(Icons.arrow_back, size: 16, color: theme.foreground),
                label: Text(
                  PangoStrings.backToVideos,
                  style: TextStyle(color: theme.foreground),
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey('pango-week-pdf'),
                onPressed:
                    videos.isEmpty ? null : () => _exportPdf(context, weak),
                child: const Text(PangoStrings.weeklyReviewPdf),
              ),
              TextButton(
                onPressed: () => _deleteFolder(context, ref),
                child: Text(
                  PangoStrings.removeFolder,
                  style: TextStyle(color: theme.destructive),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              ContextMenuRegion(
                items: [
                  ShadContextMenuItem(
                    leading: const Icon(LucideIcons.pencil, size: 14),
                    onPressed: () =>
                        renameVodFolder(context, folder, query, onChanged),
                    child: const Text(PangoStrings.renameFolder),
                  ),
                ],
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    folder.name,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: theme.foreground,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(PangoStrings.commsDashboard, style: muted),
              const SizedBox(height: 12),
              if (videos.isEmpty)
                Text(PangoStrings.folderEmpty, style: muted)
              else ...[
                _FolderDashboard(videos: videos, weak: weak),
                const SizedBox(height: 8),
                Text(PangoStrings.reviewedNote, style: muted),
                const SizedBox(height: 16),
                for (final week in weeks) ...[
                  _WeekCard(
                    week: week,
                    weak: weak,
                    library: library,
                    query: query,
                    onChanged: onChanged,
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _FolderDashboard extends StatelessWidget {
  const _FolderDashboard({required this.videos, required this.weak});

  final List<VodRollup> videos;
  final int weak;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final stats = _statsOf(videos);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${PangoStrings.weekVideos(videos.length)} · '
            '${PangoStrings.callScore} ${stats.score ?? '-'}',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: commsScoreColor(stats.score, weak) ?? theme.foreground,
            ),
          ),
          const SizedBox(height: 12),
          _FocusStatGrid(
            positions: stats.positions,
            abilities: stats.abilities,
            plays: stats.plays,
            agents: stats.agents,
            positionNames: _mergedNames(videos, (video) => video.positionNames),
            abilityNames: _mergedNames(videos, (video) => video.abilityNames),
            playNames: _mergedNames(videos, (video) => video.playNames),
            agentNames: _mergedNames(videos, (video) => video.agentNames),
          ),
          if (stats.issues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final issue in stats.issues.take(6))
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.background,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      '${PangoStrings.issueType(issue.key)} ${issue.value}',
                      style: TextStyle(fontSize: 12, color: theme.foreground),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekCard extends ConsumerWidget {
  const _WeekCard({
    required this.week,
    required this.weak,
    required this.library,
    required this.query,
    required this.onChanged,
  });

  final VodWeek week;
  final int weak;
  final VodLibrary library;
  final VodBoardQuery query;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final score = week.averageScore;
    final videos = week.videos;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PangoStrings.weekOf(formatVodWeek(week.start)),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: theme.foreground,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${PangoStrings.weekVideos(week.videos.length)} · '
            '${PangoStrings.callScore} ${score ?? '-'}',
            key: ValueKey(
                'pango-week-score-${week.start.millisecondsSinceEpoch}'),
            style: TextStyle(
              fontSize: 13,
              color: commsScoreColor(score, weak) ?? theme.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
          _FocusStatGrid(
            positions: week.positions,
            abilities: week.abilities,
            plays: week.plays,
            agents: week.agents,
            positionNames: _mergedNames(videos, (video) => video.positionNames),
            abilityNames: _mergedNames(videos, (video) => video.abilityNames),
            playNames: _mergedNames(videos, (video) => video.playNames),
            agentNames: _mergedNames(videos, (video) => video.agentNames),
          ),
          if (week.issues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final issue in week.issues.take(6))
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.background,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      '${PangoStrings.issueType(issue.key)} ${issue.value}',
                      style: TextStyle(fontSize: 12, color: theme.foreground),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          for (final video in week.videos) ...[
            _VideoRow(
              video: video,
              weak: weak,
              library: library,
              query: query,
              onChanged: onChanged,
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

Map<String, int> _mergedNames(
  List<VodRollup> videos,
  Map<String, int> Function(VodRollup video) pick,
) =>
    mergeFocusCounts(videos.map(pick));

class _FocusStatGrid extends StatelessWidget {
  const _FocusStatGrid({
    required this.positions,
    required this.abilities,
    required this.plays,
    required this.agents,
    this.positionNames = const {},
    this.abilityNames = const {},
    this.playNames = const {},
    this.agentNames = const {},
    this.compact = false,
  });

  final int positions;
  final int abilities;
  final int plays;
  final int agents;
  final Map<String, int> positionNames;
  final Map<String, int> abilityNames;
  final Map<String, int> playNames;
  final Map<String, int> agentNames;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    Widget card(String label, int value, Map<String, int> names, Color color) {
      final detail = formatFocusCounts(names);
      return Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.secondary.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 12,
              vertical: compact ? 6 : 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11 : 12,
                    color: theme.mutedForeground,
                  ),
                ),
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: compact ? 16 : 22,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    Widget row(Widget left, Widget right) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            left,
            const SizedBox(width: 8),
            right,
          ],
        );

    return Column(
      children: [
        row(
          card(PangoStrings.positions, positions, positionNames,
              Settings.allyInk),
          card(PangoStrings.abilities, abilities, abilityNames,
              const Color(0xFFFFB020)),
        ),
        const SizedBox(height: 8),
        row(
          card(PangoStrings.whereToPlay, plays, playNames, theme.primary),
          card(
              PangoStrings.agentAndPlace, agents, agentNames, theme.foreground),
        ),
      ],
    );
  }
}

class _FolderCard extends StatelessWidget {
  const _FolderCard({
    required this.folder,
    required this.videos,
    required this.onOpen,
    required this.onDrop,
    required this.onRename,
  });

  final VodFolder folder;
  final List<VodRollup> videos;
  final VoidCallback onOpen;
  final ValueChanged<VodRollup> onDrop;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final stats = _statsOf(videos);
    final detail = stats.score == null
        ? PangoStrings.weekVideos(videos.length)
        : '${PangoStrings.weekVideos(videos.length)} · ${stats.score}';
    return ContextMenuRegion(
      items: [
        ShadContextMenuItem(
          key: ValueKey('pango-rename-${folder.id}'),
          leading: const Icon(LucideIcons.pencil, size: 14),
          onPressed: onRename,
          child: const Text(PangoStrings.renameFolder),
        ),
      ],
      child: DragTarget<VodRollup>(
        onWillAcceptWithDetails: (details) =>
            !videos.any((video) => video.cacheId == details.data.cacheId),
        onAcceptWithDetails: (details) => onDrop(details.data),
        builder: (context, candidate, rejected) {
          final hot = candidate.isNotEmpty;
          return Material(
            color:
                hot ? Settings.accentInk.withValues(alpha: 0.18) : theme.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: ValueKey('pango-folder-${folder.id}'),
              onTap: onOpen,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 200,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hot ? Settings.accentInk : theme.border,
                    width: hot ? 2 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.folder, size: 16, color: theme.foreground),
                    const SizedBox(height: 8),
                    Text(
                      folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: theme.mutedForeground),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _VideoCard extends ConsumerWidget {
  const _VideoCard({
    required this.video,
    required this.library,
    required this.query,
    required this.onChanged,
  });

  final VodRollup video;
  final VodLibrary library;
  final VodBoardQuery query;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final map = _mapValue(video.entry.map);
    final detail = [
      if (map != null) Maps.displayName(map),
      formatVodDuration(video.entry.durationMs),
      if (video.score != null) '${video.score}',
    ].join(' · ');
    final current = library.folderOf(video.cacheId);
    final card = Opacity(
      opacity: video.playable ? 1 : 0.5,
      child: Material(
        color: theme.card,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 320,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  key: ValueKey('pango-vod-${video.entry.videoPath}'),
                  onTap: () => openVod(context, ref, video, query),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        _Thumbnail(map: map),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                video.entry.fileName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: theme.foreground,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_canMove(library, current))
                IconButton(
                  tooltip: PangoStrings.moveVideo,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => moveVod(
                      context, ref, video, library, current, query, onChanged),
                  icon: Icon(Icons.drive_file_move_outlined,
                      size: 16, color: theme.mutedForeground),
                ),
              IconButton(
                key: ValueKey('pango-vod-remove-${video.entry.cacheDir}'),
                tooltip: PangoStrings.removeVideo,
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    removeVod(context, ref, video, query, onChanged),
                icon: Icon(LucideIcons.trash2,
                    size: 16, color: theme.destructive),
              ),
            ],
          ),
        ),
      ),
    );
    return Draggable<VodRollup>(
      data: video,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _DragChip(name: video.entry.fileName),
      childWhenDragging: Opacity(opacity: 0.35, child: card),
      child: card,
    );
  }
}

class _DragChip extends StatelessWidget {
  const _DragChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Material(
      color: theme.card,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          name,
          style: TextStyle(fontSize: 13, color: theme.foreground),
        ),
      ),
    );
  }
}

class _VideoRow extends ConsumerWidget {
  const _VideoRow({
    required this.video,
    required this.weak,
    required this.library,
    required this.query,
    required this.onChanged,
  });

  final VodRollup video;
  final int weak;
  final VodLibrary library;
  final VodBoardQuery query;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final map = _mapValue(video.entry.map);
    final current = library.folderOf(video.cacheId);
    return Opacity(
      opacity: video.playable ? 1 : 0.5,
      child: InkWell(
        onTap: () => openVod(context, ref, video, query),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      video.entry.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: theme.foreground),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    map == null ? '' : Maps.displayName(map),
                    style:
                        TextStyle(fontSize: 12, color: theme.mutedForeground),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${video.score ?? '-'}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: commsScoreColor(video.score, weak) ??
                            theme.mutedForeground,
                      ),
                    ),
                  ),
                  if (_canMove(library, current))
                    IconButton(
                      tooltip: PangoStrings.moveVideo,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => moveVod(context, ref, video, library,
                          current, query, onChanged),
                      icon: Icon(Icons.drive_file_move_outlined,
                          size: 16, color: theme.mutedForeground),
                    ),
                  IconButton(
                    tooltip: PangoStrings.removeVideo,
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        removeVod(context, ref, video, query, onChanged),
                    icon: Icon(LucideIcons.trash2,
                        size: 16, color: theme.destructive),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _FocusStatGrid(
                positions: video.positions,
                abilities: video.abilities,
                plays: video.plays,
                agents: video.agents,
                positionNames: video.positionNames,
                abilityNames: video.abilityNames,
                playNames: video.playNames,
                agentNames: video.agentNames,
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.map});

  final MapValue? map;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final name = map == null ? null : Maps.mapNames[map];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 76,
        height: 76,
        child: name == null
            ? ColoredBox(color: theme.secondary)
            : Image.asset(
                'assets/maps/thumbnails/${name}_thumbnail.webp',
                fit: BoxFit.cover,
              ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    this.initial = '',
    this.title = PangoStrings.newFolder,
    this.confirm = PangoStrings.createFolder,
  });

  final String initial;
  final String title;
  final String confirm;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial);
    _name.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return AlertDialog(
      backgroundColor: theme.card,
      title: Text(
        widget.title,
        style: TextStyle(color: theme.foreground),
      ),
      content: SizedBox(
        width: 280,
        child: CustomTextField(
          controller: _name,
          hintText: PangoStrings.folderName,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(PangoStrings.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

class _MoveDialog extends StatelessWidget {
  const _MoveDialog({required this.folders, required this.current});

  final List<VodFolder> folders;
  final String? current;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final choices = [
      if (current != null) (id: null, name: PangoStrings.noFolder),
      for (final folder in folders)
        if (folder.id != current) (id: folder.id, name: folder.name),
    ];
    return AlertDialog(
      backgroundColor: theme.card,
      title: Text(
        PangoStrings.moveVideoTitle,
        style: TextStyle(color: theme.foreground),
      ),
      content: SizedBox(
        width: 280,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final choice in choices)
              ListTile(
                title: Text(choice.name,
                    style: TextStyle(color: theme.foreground)),
                onTap: () => Navigator.pop(context, _MovePick(choice.id)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(PangoStrings.cancel),
        ),
      ],
    );
  }
}

class _MovePick {
  const _MovePick(this.folderId);

  final String? folderId;
}

class _BoardError extends StatelessWidget {
  const _BoardError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        message,
        style: TextStyle(color: Settings.tacticalVioletTheme.destructive),
      ),
    );
  }
}

class _VodStats {
  const _VodStats({
    required this.score,
    required this.positions,
    required this.abilities,
    required this.plays,
    required this.agents,
    required this.issues,
  });

  final int? score;
  final int positions;
  final int abilities;
  final int plays;
  final int agents;
  final List<MapEntry<String, int>> issues;
}

_VodStats _statsOf(List<VodRollup> videos) {
  final scores = [for (final video in videos) video.score].whereType<int>();
  final counted = scores.toList();
  final issues = <String, int>{};
  for (final video in videos) {
    for (final issue in video.issues.entries) {
      issues[issue.key] = (issues[issue.key] ?? 0) + issue.value;
    }
  }
  final ranked = issues.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return _VodStats(
    score: counted.isEmpty
        ? null
        : (counted.reduce((a, b) => a + b) / counted.length).round(),
    positions: videos.fold(0, (sum, video) => sum + video.positions),
    abilities: videos.fold(0, (sum, video) => sum + video.abilities),
    plays: videos.fold(0, (sum, video) => sum + video.plays),
    agents: videos.fold(0, (sum, video) => sum + video.agents),
    issues: ranked,
  );
}

Future<void> renameVodFolder(
  BuildContext context,
  VodFolder folder,
  VodBoardQuery query,
  VoidCallback onChanged,
) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      initial: folder.name,
      title: PangoStrings.renameFolderTitle,
      confirm: PangoStrings.renameFolder,
    ),
  );
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty || trimmed == folder.name || !context.mounted) return;
  try {
    final store = VodLibraryStore(home: query.home);
    final library = await store.load();
    final current =
        library.folders.where((item) => item.id == folder.id).firstOrNull;
    await store.save(library.upsert(VodFolder(
      id: folder.id,
      name: trimmed,
      side: current?.side ?? folder.side,
      players: current?.players ?? folder.players,
    )));
    onChanged();
  } catch (_) {
    if (!context.mounted) return;
    Settings.showToast(
      message: PangoStrings.saveFolderFailed,
      backgroundColor: Settings.tacticalVioletTheme.destructive,
    );
  }
}

Future<void> fileVod(
  VodRollup video,
  String folderId,
  VodBoardQuery query,
  VoidCallback onChanged,
) async {
  try {
    final store = VodLibraryStore(home: query.home);
    final library = await store.load();
    await store.save(library.assign(video.cacheId, folderId));
    onChanged();
  } catch (_) {
    Settings.showToast(
      message: PangoStrings.saveFolderFailed,
      backgroundColor: Settings.tacticalVioletTheme.destructive,
    );
  }
}

bool _canMove(VodLibrary library, String? current) =>
    current != null || library.folders.isNotEmpty;

Future<void> openVod(
  BuildContext context,
  WidgetRef ref,
  VodRollup video,
  VodBoardQuery query,
) async {
  final copy =
      video.copyPath ?? await findVodCopy(video.cacheId, home: query.home);
  final path = copy ?? video.entry.videoPath;
  final exists = copy != null || await File(video.entry.videoPath).exists();
  if (!context.mounted) return;
  if (!exists) {
    Settings.showToast(
      message: PangoStrings.videoMissing,
      backgroundColor: Settings.tacticalVioletTheme.destructive,
    );
    return;
  }
  await Navigator.push(context, MatchReviewSetup.route(initialPath: path));
  ref.invalidate(vodHistoryProvider);
  ref.invalidate(vodBoardProvider(query));
}

Future<void> moveVod(
  BuildContext context,
  WidgetRef ref,
  VodRollup video,
  VodLibrary library,
  String? current,
  VodBoardQuery query,
  VoidCallback onChanged,
) async {
  final pick = await showDialog<_MovePick>(
    context: context,
    builder: (_) => _MoveDialog(folders: library.folders, current: current),
  );
  if (pick == null) return;
  try {
    final store = VodLibraryStore(home: query.home);
    final fresh = await store.load();
    await store.save(fresh.assign(video.cacheId, pick.folderId));
    onChanged();
  } catch (_) {
    if (!context.mounted) return;
    Settings.showToast(
      message: PangoStrings.saveFolderFailed,
      backgroundColor: Settings.tacticalVioletTheme.destructive,
    );
  }
}

Future<void> removeVod(
  BuildContext context,
  WidgetRef ref,
  VodRollup video,
  VodBoardQuery query,
  VoidCallback onChanged,
) async {
  final yes = await ConfirmAlertDialog.show(
    context: context,
    title: PangoStrings.removeVideoTitle,
    content: PangoStrings.removeVideoBody,
    confirmText: PangoStrings.removeVideo,
    cancelText: PangoStrings.cancel,
    isDestructive: true,
  );
  if (!yes) return;
  try {
    await removeVodFromReplays(
      video.entry.cacheDir,
      analyses: query.analyses,
      home: query.home,
    );
  } catch (_) {
    if (!context.mounted) return;
    Settings.showToast(
      message: PangoStrings.removeVideoFailed,
      backgroundColor: Settings.tacticalVioletTheme.destructive,
    );
    return;
  }
  ref.invalidate(vodHistoryProvider);
  onChanged();
}

MapValue? _mapValue(String name) {
  for (final value in MapValue.values) {
    if (value.name == name) return value;
  }
  return null;
}
