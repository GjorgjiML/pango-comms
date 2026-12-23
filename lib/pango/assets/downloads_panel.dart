// Icarus Pango addition — Apache-2.0
//
// Every download in assets/manifest.json: size, speed, time left, pause,
// resume, cancel and retry, the recommended ones first. The footer has the
// storage folder, its free space and what Pango uses, a move, and a check
// that re-hashes everything installed.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/asset_status.dart';
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/match_review/match_review_setup.dart'
    show formatBytes;
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/update/update_banner.dart';
import 'package:pango/widgets/loading_spinner.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

Future<void> showDownloadsPanel(BuildContext context) =>
    showShadDialog<void>(
      context: context,
      builder: (_) => const DownloadsPanel(),
    );

String formatDuration(int seconds) {
  if (seconds < 60) return '${seconds}s';
  if (seconds < 3600) return '${(seconds / 60).ceil()} min';
  final h = seconds ~/ 3600;
  return '$h h ${((seconds % 3600) / 60).round()} min';
}

class DownloadsPanel extends ConsumerStatefulWidget {
  const DownloadsPanel({super.key});

  @override
  ConsumerState<DownloadsPanel> createState() => _DownloadsPanelState();
}

class _DownloadsPanelState extends ConsumerState<DownloadsPanel> {
  late final AssetsController _controller;
  String? _note;
  bool _showErrorDetails = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(assetsControllerProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.panelOpened());
  }

  @override
  void dispose() {
    _controller.panelClosed();
    super.dispose();
  }

  Future<void> _changeFolder() async {
    final status = ref.read(assetsControllerProvider).status;
    if (status != null && status.busy.isNotEmpty) {
      setState(() => _note = PangoStrings.pauseBeforeMoving);
      return;
    }
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir == null || !mounted) return;
    await _controller.moveStorage(dir);
    if (mounted) {
      setState(() => _note = ref.read(assetsControllerProvider).error);
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _note = null;
    });
    final broken = await _controller.repair();
    if (mounted) {
      setState(() {
        _checking = false;
        _note = PangoStrings.checkedFiles(broken.length);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final state = ref.watch(assetsControllerProvider);
    final status = state.status;
    final muted = TextStyle(fontSize: 12, color: theme.mutedForeground);
    final recommended = status?.recommended ?? const <AssetRow>[];
    final others = status?.assets
            .where((a) => !a.recommended && a.kind != 'env' && a.downloadable)
            .toList() ??
        const <AssetRow>[];
    return ShadDialog(
      title: const Text(PangoStrings.downloads),
      description: const Text(PangoStrings.downloadsIntro),
      constraints: const BoxConstraints(maxWidth: 640),
      actions: [
        if (status != null && status.missing.isNotEmpty)
          ShadButton(
            key: const ValueKey('pango-download-recommended'),
            onPressed: () => unawaited(_controller.downloadRecommended()),
            child: const Text(PangoStrings.downloadRecommended),
          ),
      ],
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.settingUp ||
                    (status != null &&
                        (status.busy.isNotEmpty ||
                            status.missing.isNotEmpty))) ...[
                  const SizedBox(height: 12),
                  _OverallProgress(state: state),
                ],
                if (status != null)
                  Text(
                    status.radeonSpeech != null && status.gpuName != null
                        ? PangoStrings.radeonLine(
                            status.gpuName!,
                            ((status.gpuTotalMb ?? 0) / 1024).round(),
                            status.radeonSpeech!,
                            status.radeonReason)
                        : status.backend == 'vulkan' && status.gpuName != null
                        ? PangoStrings.graphicsLine(status.gpuName!)
                        : status.gpuName != null
                            ? PangoStrings.gpuLine(status.gpuName!,
                                ((status.gpuTotalMb ?? 0) / 1024).round())
                            : PangoStrings.noGpuLine,
                    style: muted,
                  ),
                if (state.phase == AssetsPhase.needsSetup ||
                    state.phase == AssetsPhase.settingUp) ...[
                  const SizedBox(height: 12),
                  _SetupRow(state: state, onStart: _controller.downloadRecommended),
                ],
                if (state.error != null) ...[
                  const SizedBox(height: 12),
                  Text(state.error!,
                      style: TextStyle(fontSize: 12, color: theme.destructive)),
                  if (state.phase == AssetsPhase.failed) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ShadButton.outline(
                          size: ShadButtonSize.sm,
                          onPressed: _controller.downloadRecommended,
                          child: const Text(PangoStrings.retry),
                        ),
                        if (state.errorDetails != null &&
                            state.errorDetails!.trim().isNotEmpty) ...[
                          const SizedBox(width: 8),
                          ShadButton.ghost(
                            size: ShadButtonSize.sm,
                            onPressed: () => setState(
                                () => _showErrorDetails = !_showErrorDetails),
                            child: Text(_showErrorDetails
                                ? PangoStrings.hideDetails
                                : PangoStrings.showDetails),
                          ),
                        ],
                      ],
                    ),
                    if (_showErrorDetails &&
                        state.errorDetails != null &&
                        state.errorDetails!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: theme.secondary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: SelectableText(
                          state.errorDetails!.trim(),
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: theme.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
                if (recommended.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const _Heading(PangoStrings.recommendedForThisPc),
                  for (final a in recommended)
                    if (a.kind != 'env') _AssetTile(asset: a, controller: _controller),
                ],
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const _Heading(PangoStrings.otherDownloads),
                  for (final a in others) _AssetTile(asset: a, controller: _controller),
                ],
                if (status != null) ...[
                  const SizedBox(height: 16),
                  const _Heading(PangoStrings.storage),
                  Text(
                    PangoStrings.storageLine(status.storage,
                        formatBytes(status.freeDiskBytes), formatBytes(status.storageBytes)),
                    style: muted,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ShadButton.outline(
                        size: ShadButtonSize.sm,
                        onPressed: _changeFolder,
                        child: const Text(PangoStrings.changeFolder),
                      ),
                      const SizedBox(width: 8),
                      ShadButton.outline(
                        size: ShadButtonSize.sm,
                        enabled: !_checking,
                        leading: _checking
                            ? const SizedBox.square(
                                dimension: 12, child: LoadingSpinner(strokeWidth: 2))
                            : null,
                        onPressed: _check,
                        child: const Text(PangoStrings.checkFiles),
                      ),
                      const SizedBox(width: 8),
                      const CheckForUpdatesButton(),
                      const Spacer(),
                      Text(PangoStrings.autoDownload, style: muted),
                      const SizedBox(width: 8),
                      ShadSwitch(
                        value: state.settings.autoDownload,
                        onChanged: (on) => unawaited(_controller.setAutoDownload(on)),
                      ),
                    ],
                  ),
                  if (_note != null) ...[
                    const SizedBox(height: 8),
                    Text(_note!, style: muted),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Settings.tacticalVioletTheme.mutedForeground)),
      );
}

class _OverallProgress extends StatelessWidget {
  const _OverallProgress({required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final status = state.status;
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
    final text = remaining > 0 && total > 0
        ? PangoStrings.downloadLeft(formatBytes(remaining), formatBytes(total))
        : total > 0
            ? PangoStrings.neededToWork(formatBytes(total))
            : PangoStrings.neededToWorkUnknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text, style: TextStyle(fontSize: 13, color: theme.foreground)),
        if (moving || total > 0) ...[
          const SizedBox(height: 6),
          ShadProgress(value: progress, minHeight: 6),
        ],
      ],
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({required this.state, required this.onStart});

  final AssetsState state;
  final Future<void> Function() onStart;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final running = state.settingUp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                running
                    ? state.setupMessage ?? PangoStrings.pillSetUp
                    : PangoStrings.setupNeeded,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: theme.foreground),
              ),
            ),
            if (!running)
              ShadButton.outline(
                size: ShadButtonSize.sm,
                onPressed: () => unawaited(onStart()),
                child: const Text(PangoStrings.download),
              ),
          ],
        ),
        if (running) ...[
          const SizedBox(height: 6),
          ShadProgress(value: state.setupProgress, minHeight: 4),
          if (state.setupTotalBytes > 0) ...[
            const SizedBox(height: 4),
            Text(
              PangoStrings.downloadLeft(
                  formatBytes(state.setupRemainingBytes),
                  formatBytes(state.setupTotalBytes)),
              style: TextStyle(fontSize: 12, color: theme.mutedForeground),
            ),
          ],
        ],
      ],
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({required this.asset, required this.controller});

  final AssetRow asset;
  final AssetsController controller;

  String _detail() {
    final a = asset;
    final size = formatBytes(a.bytes);
    return switch (a.state) {
      AssetState.installed => '${PangoStrings.installed} · ${formatBytes(a.onDiskBytes)}',
      AssetState.downloading when a.unpacking => PangoStrings.unpacking,
      AssetState.downloading => [
          if (a.kind == 'game-assets')
            PangoStrings.filesOf(a.filesDone, a.filesTotal)
          else ...[
            PangoStrings.sizeOf(formatBytes(a.doneBytes), size),
            if (a.remainingBytes > 0)
              PangoStrings.bytesLeft(formatBytes(a.remainingBytes)),
          ],
          if (a.speed > 0 && a.etaS != null)
            PangoStrings.speedEta('${formatBytes(a.speed.round())}/s', formatDuration(a.etaS!)),
        ].join(' · '),
      AssetState.queued => '${PangoStrings.queued} · $size',
      AssetState.paused => [
          PangoStrings.paused,
          PangoStrings.sizeOf(formatBytes(a.doneBytes), size),
          if (a.remainingBytes > 0)
            PangoStrings.bytesLeft(formatBytes(a.remainingBytes)),
        ].join(' · '),
      AssetState.waiting => PangoStrings.waitingForNetwork,
      AssetState.failed => a.error?.userMessage ?? '',
      AssetState.unavailable => PangoStrings.notPublished,
      AssetState.needsToken => PangoStrings.needsToken,
      AssetState.idle => a.bytes > 0 ? '${PangoStrings.notDownloaded} · $size' : PangoStrings.notDownloaded,
    };
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final a = asset;
    final busy = a.state.busy || a.state == AssetState.paused;
    final actions = <Widget>[
      if (a.state == AssetState.downloading || a.state == AssetState.queued || a.state == AssetState.waiting)
        _Action(PangoStrings.pauseDownload, () => controller.pause(a.id)),
      if (a.state == AssetState.paused) _Action(PangoStrings.resume, () => controller.resume(a.id)),
      if (a.state == AssetState.failed) _Action(PangoStrings.retryDownload, () => controller.resume(a.id)),
      if (busy || a.state == AssetState.failed)
        _Action(PangoStrings.cancelDownload, () => controller.cancel(a.id)),
      if (a.state == AssetState.idle) _Action(PangoStrings.download, () => controller.download(a.id)),
    ];
    return Padding(
      key: ValueKey('pango-asset-${a.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: theme.foreground)),
                    const SizedBox(height: 2),
                    Text(
                      [_detail(), if (a.licence.isNotEmpty) a.licence].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          color: a.state == AssetState.failed
                              ? theme.destructive
                              : theme.mutedForeground),
                    ),
                  ],
                ),
              ),
              ...actions,
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 6),
            ShadProgress(value: a.progress, minHeight: 4),
          ],
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.onPressed);

  final String label;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: ShadButton.ghost(
          size: ShadButtonSize.sm,
          onPressed: () => unawaited(onPressed()),
          child: Text(label),
        ),
      );
}
