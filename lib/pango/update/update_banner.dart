// Icarus Pango addition — Apache-2.0
//
// Home-screen strip and dialog when a newer Windows build is on the feed.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/update/update_controller.dart';
import 'package:pango/widgets/loading_spinner.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    if (!state.hasUpdate && state.phase != UpdatePhase.error) {
      return const SizedBox.shrink();
    }

    const theme = Settings.tacticalVioletTheme;
    final manifest = state.manifest;
    final downloading = state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.applying;
    final label = switch (state.phase) {
      UpdatePhase.downloading => PangoStrings.updateDownloading(
          ((state.progress ?? 0) * 100).floor(),
        ),
      UpdatePhase.applying => PangoStrings.updateApplying,
      UpdatePhase.error => state.error ?? PangoStrings.updateFailed,
      _ => PangoStrings.updateAvailable(manifest?.version ?? ''),
    };

    return Material(
      color: theme.card,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(
              state.phase == UpdatePhase.error
                  ? LucideIcons.circleAlert
                  : LucideIcons.download,
              size: 16,
              color: state.phase == UpdatePhase.error
                  ? theme.destructive
                  : theme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 13)),
                  if (downloading && state.progress != null) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: state.progress,
                        minHeight: 3,
                        color: theme.primary,
                        backgroundColor: theme.border,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (state.phase == UpdatePhase.available ||
                state.phase == UpdatePhase.error) ...[
              ShadButton.outline(
                key: const ValueKey('pango-update-later'),
                size: ShadButtonSize.sm,
                onPressed: () =>
                    ref.read(updateControllerProvider.notifier).dismiss(),
                child: const Text(PangoStrings.updateLater),
              ),
              const SizedBox(width: 8),
              ShadButton(
                key: const ValueKey('pango-update-now'),
                size: ShadButtonSize.sm,
                onPressed: () => unawaited(
                  state.phase == UpdatePhase.error
                      ? ref
                          .read(updateControllerProvider.notifier)
                          .downloadAndApply()
                      : _confirmAndUpdate(context, ref),
                ),
                child: Text(
                  state.phase == UpdatePhase.error
                      ? PangoStrings.retry
                      : PangoStrings.updateNow,
                ),
              ),
            ] else
              const SizedBox(
                width: 18,
                height: 18,
                child: LoadingSpinner(strokeWidth: 2),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _confirmAndUpdate(BuildContext context, WidgetRef ref) async {
  final state = ref.read(updateControllerProvider);
  final manifest = state.manifest;
  if (manifest == null) return;
  final go = await showShadDialog<bool>(
    context: context,
    builder: (_) => ShadDialog(
      title: Text(PangoStrings.updateAvailable(manifest.version)),
      description: Text(
        manifest.notes.isEmpty
            ? PangoStrings.updateNoNotes
            : manifest.notes,
      ),
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(PangoStrings.updateLater),
        ),
        ShadButton(
          key: const ValueKey('pango-update-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(PangoStrings.updateNow),
        ),
      ],
    ),
  );
  if (go == true) {
    await ref.read(updateControllerProvider.notifier).downloadAndApply();
  }
}

/// Compact control for the Downloads panel / settings.
class CheckForUpdatesButton extends ConsumerWidget {
  const CheckForUpdatesButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(updateServiceProvider);
    if (!service.isEnabled) return const SizedBox.shrink();
    final state = ref.watch(updateControllerProvider);
    final busy = state.phase == UpdatePhase.checking ||
        state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.applying;
    return ShadButton.outline(
      key: const ValueKey('pango-check-updates'),
      size: ShadButtonSize.sm,
      enabled: !busy,
      onPressed: () async {
        await ref.read(updateControllerProvider.notifier).check(manual: true);
        if (!context.mounted) return;
        final next = ref.read(updateControllerProvider);
        if (next.phase == UpdatePhase.upToDate) {
          Settings.showToast(
            message: PangoStrings.updateUpToDate,
            backgroundColor: Settings.tacticalVioletTheme.primary,
          );
        } else if (next.phase == UpdatePhase.available) {
          await _confirmAndUpdate(context, ref);
        } else if (next.phase == UpdatePhase.error && next.error != null) {
          Settings.showToast(
            message: next.error!,
            backgroundColor: Settings.tacticalVioletTheme.destructive,
          );
        }
      },
      child: Text(
        busy ? PangoStrings.updateChecking : PangoStrings.checkForUpdates,
      ),
    );
  }
}
