// Icarus Pango addition — Apache-2.0
//
// A row of analyzed videos at the top of the Replays tab. A tap opens Match
// Review on that file, which reads the cache and keeps the video and the
// transcript on the same clock. Remove deletes that cache and leaves the
// video file where it is.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/maps.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/match_review/match_review_setup.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/widgets/confirm_alert_dialog.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class VodHistoryStrip extends ConsumerWidget {
  const VodHistoryStrip({super.key, this.root});

  /// Analyses folder. Null uses the real local folder. Tests pass their own.
  final String? root;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(vodHistoryProvider);
    return history.maybeWhen(
      data: (entries) {
        if (entries.isEmpty) return const SizedBox.shrink();
        const theme = Settings.tacticalVioletTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                PangoStrings.videos,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.mutedForeground,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) =>
                      _VodHistoryCard(entry: entries[index], root: root),
                ),
              ),
            ],
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

class _VodHistoryCard extends ConsumerWidget {
  const _VodHistoryCard({required this.entry, this.root});

  final VodHistoryEntry entry;
  final String? root;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    if (!entry.videoExists) {
      Settings.showToast(
        message: PangoStrings.videoMissing,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
      return;
    }
    await Navigator.push(
      context,
      MatchReviewSetup.route(initialPath: entry.videoPath),
    );
    ref.invalidate(vodHistoryProvider);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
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
      await removeVodFromReplays(entry.cacheDir, analyses: root);
    } catch (_) {
      Settings.showToast(
        message: PangoStrings.removeVideoFailed,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
      return;
    }
    ref.invalidate(vodHistoryProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final map = _mapValue(entry.map);
    final detail = [
      if (map != null) Maps.displayName(map),
      formatVodDuration(entry.durationMs),
      PangoStrings.vodRounds(entry.rounds),
      entry.transcribed
          ? PangoStrings.vodLines(entry.lines)
          : PangoStrings.noCommsShort,
    ].join(' · ');
    return Opacity(
      opacity: entry.videoExists ? 1 : 0.5,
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
                  key: ValueKey('pango-vod-${entry.videoPath}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _open(context, ref),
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
                                entry.fileName,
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
              IconButton(
                key: ValueKey('pango-vod-remove-${entry.cacheDir}'),
                tooltip: PangoStrings.removeVideo,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 32, height: 32),
                onPressed: () => _remove(context, ref),
                icon: Icon(LucideIcons.trash2,
                    size: 16, color: theme.destructive),
              ),
              const SizedBox(width: 4),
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

MapValue? _mapValue(String name) {
  for (final value in MapValue.values) {
    if (value.name == name) return value;
  }
  return null;
}
