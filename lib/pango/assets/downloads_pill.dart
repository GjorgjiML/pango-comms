// Icarus Pango addition — Apache-2.0
//
// A small pill in the window strip: what is downloading and how much is
// left, or an offer to download when something recommended is missing.
// Hidden once everything recommended is installed. A click opens the
// Downloads panel; a finished download gets a toast.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/assets/downloads_panel.dart';
import 'package:pango/pango/match_review/match_review_setup.dart'
    show formatBytes;
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/widgets/loading_spinner.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class DownloadsPill extends ConsumerWidget {
  const DownloadsPill({super.key, this.height = 28});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(assetsControllerProvider.select((s) => s.justReady),
        (_, ready) {
      for (final title in ready) {
        Settings.showToast(
          message: PangoStrings.readyToast(title),
          backgroundColor: Settings.tacticalVioletTheme.primary,
        );
      }
    });
    final state = ref.watch(assetsControllerProvider);
    const theme = Settings.tacticalVioletTheme;
    final (Widget icon, String label)? look = switch (state) {
      _ when state.settingUp => (
          _ring(state.setupProgress),
          state.setupTotalBytes > 0
              ? PangoStrings.pillLeft(formatBytes(state.setupRemainingBytes))
              : PangoStrings.pillSettingUp(
                  state.setupMessage ?? PangoStrings.pillSetUp)
        ),
      _ when state.needsAttention => (
          Icon(LucideIcons.circleAlert, size: 14, color: theme.destructive),
          PangoStrings.pillAttention
        ),
      _ when state.downloading => (
          _ring(state.status!.progress),
          state.status!.remainingBytes > 0
              ? PangoStrings.pillLeft(formatBytes(state.status!.remainingBytes))
              : PangoStrings.pillProgress(
                  (state.status!.progress * 100).floor())
        ),
      _ when state.phase == AssetsPhase.needsSetup => (
          const Icon(LucideIcons.download, size: 14),
          PangoStrings.pillSetUp
        ),
      _ when state.somethingMissing => (
          const Icon(LucideIcons.download, size: 14),
          (state.status?.missingBytes ?? 0) > 0
              ? PangoStrings.pillDownloadSize(
                  formatBytes(state.status!.missingBytes))
              : PangoStrings.pillDownload
        ),
      _ => null,
    };
    if (look == null) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: ShadButton.outline(
        key: const ValueKey('pango-downloads-pill'),
        height: height,
        padding: const EdgeInsets.only(left: 8, right: 10),
        leading: look.$1,
        onPressed: () => showDownloadsPanel(context),
        child: Flexible(
          child: Text(look.$2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
        ),
      ),
    );
  }

  Widget _ring(double? pct) => SizedBox.square(
        dimension: 14,
        child: pct == null || pct <= 0
            ? const LoadingSpinner(strokeWidth: 2)
            : CircularProgressIndicator(
                value: pct,
                strokeWidth: 2,
                color: Settings.tacticalVioletTheme.primary,
                backgroundColor: Settings.tacticalVioletTheme.border,
              ),
      );
}

/// Home-screen bar: remaining MB or GB, a progress bar, and a download button
/// when the models still have to be fetched.
class DownloadsBanner extends ConsumerWidget {
  const DownloadsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(assetsControllerProvider);
    final status = state.status;
    final show = state.settingUp ||
        state.downloading ||
        state.somethingMissing ||
        state.needsAttention;
    if (!show) return const SizedBox.shrink();

    const theme = Settings.tacticalVioletTheme;
    final muted = TextStyle(fontSize: 12, color: theme.mutedForeground);
    final remaining = state.settingUp
        ? state.setupRemainingBytes
        : status?.remainingBytes ?? 0;
    final total = state.settingUp
        ? state.setupTotalBytes
        : (status?.busy.isNotEmpty ?? false)
            ? status!.wantedBytes
            : status?.missingBytes ?? 0;
    final progress = state.settingUp
        ? state.setupProgress
        : (status?.busy.isNotEmpty ?? false)
            ? status!.progress
            : 0.0;
    final moving = state.settingUp || (status?.busy.isNotEmpty ?? false);
    final label = moving && remaining > 0 && total > 0
        ? PangoStrings.downloadLeft(formatBytes(remaining), formatBytes(total))
        : state.settingUp
            ? (state.setupMessage ?? PangoStrings.pillSetUp)
            : total > 0
                ? PangoStrings.neededToWork(formatBytes(total))
                : PangoStrings.neededToWorkUnknown;
    final extra = !state.settingUp &&
            status != null &&
            status.speed > 0 &&
            status.etaS != null
        ? PangoStrings.speedEta(
            '${formatBytes(status.speed.round())}/s',
            formatDuration(status.etaS!))
        : null;

    return Material(
      color: theme.card,
      child: InkWell(
        key: const ValueKey('pango-downloads-banner'),
        onTap: () => showDownloadsPanel(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      extra == null ? label : '$label · $extra',
                      style: TextStyle(fontSize: 13, color: theme.foreground),
                    ),
                  ),
                  if (!moving && state.somethingMissing)
                    ShadButton(
                      size: ShadButtonSize.sm,
                      onPressed: () => ref
                          .read(assetsControllerProvider.notifier)
                          .downloadRecommended(),
                      child: Text(total > 0
                          ? PangoStrings.pillDownloadSize(formatBytes(total))
                          : PangoStrings.downloadRecommended),
                    ),
                ],
              ),
              if (moving || total > 0) ...[
                const SizedBox(height: 8),
                ShadProgress(value: progress, minHeight: 6),
                const SizedBox(height: 4),
                Text(
                  remaining > 0
                      ? PangoStrings.bytesLeft(formatBytes(remaining))
                      : PangoStrings.pillProgress(
                          ((progress ?? 0) * 100).floor()),
                  style: muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
