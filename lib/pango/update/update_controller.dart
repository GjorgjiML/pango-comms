// Icarus Pango addition — Apache-2.0
//
// Riverpod surface for the Windows self-updater: silent startup check,
// manual "Check for updates", download progress, and apply.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/pango/update/update_manifest.dart';
import 'package:pango/pango/update/update_service.dart';

enum UpdatePhase {
  idle,
  checking,
  available,
  downloading,
  ready,
  applying,
  upToDate,
  error,
}

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.manifest,
    this.current,
    this.downloadDone = 0,
    this.downloadTotal = 0,
    this.installerPath,
    this.error,
    this.manual = false,
  });

  final UpdatePhase phase;
  final UpdateManifest? manifest;
  final AppVersion? current;
  final int downloadDone;
  final int downloadTotal;
  final String? installerPath;
  final String? error;
  final bool manual;

  double? get progress {
    if (downloadTotal <= 0) return null;
    return (downloadDone / downloadTotal).clamp(0.0, 1.0);
  }

  bool get hasUpdate =>
      phase == UpdatePhase.available ||
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.ready ||
      phase == UpdatePhase.applying;

  UpdateState copyWith({
    UpdatePhase? phase,
    UpdateManifest? manifest,
    AppVersion? current,
    int? downloadDone,
    int? downloadTotal,
    String? installerPath,
    String? error,
    bool? manual,
    bool clearManifest = false,
    bool clearError = false,
    bool clearInstaller = false,
  }) =>
      UpdateState(
        phase: phase ?? this.phase,
        manifest: clearManifest ? null : (manifest ?? this.manifest),
        current: current ?? this.current,
        downloadDone: downloadDone ?? this.downloadDone,
        downloadTotal: downloadTotal ?? this.downloadTotal,
        installerPath:
            clearInstaller ? null : (installerPath ?? this.installerPath),
        error: clearError ? null : (error ?? this.error),
        manual: manual ?? this.manual,
      );
}

final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) {
  return UpdateController(ref.watch(updateServiceProvider));
});

class UpdateController extends StateNotifier<UpdateState> {
  UpdateController(this._service) : super(const UpdateState());

  final UpdateService _service;
  bool _started = false;

  /// Non-blocking startup check. Network failures stay silent.
  Future<void> startOnLaunch() async {
    if (_started) return;
    _started = true;
    if (!_service.isEnabled) return;
    await check(manual: false);
  }

  Future<void> check({bool manual = true}) async {
    if (!_service.isEnabled && !manual) return;
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.applying) {
      return;
    }
    state = state.copyWith(
      phase: UpdatePhase.checking,
      manual: manual,
      clearError: true,
    );
    try {
      final current = await _service.currentVersion();
      final manifest = await _service.checkForUpdate(force: manual);
      if (manifest == null) {
        state = state.copyWith(
          phase: manual ? UpdatePhase.upToDate : UpdatePhase.idle,
          current: current,
          clearManifest: true,
          clearInstaller: true,
        );
        return;
      }
      state = state.copyWith(
        phase: UpdatePhase.available,
        manifest: manifest,
        current: current,
        clearInstaller: true,
      );
    } on Object catch (e) {
      state = state.copyWith(
        phase: manual ? UpdatePhase.error : UpdatePhase.idle,
        error: manual ? _friendly(e) : null,
      );
    }
  }

  Future<void> downloadAndApply() async {
    final manifest = state.manifest;
    if (manifest == null) return;
    state = state.copyWith(
      phase: UpdatePhase.downloading,
      downloadDone: 0,
      downloadTotal: manifest.size,
      clearError: true,
    );
    try {
      final file = await _service.downloadInstaller(
        manifest,
        onProgress: (done, total) {
          state = state.copyWith(
            phase: UpdatePhase.downloading,
            downloadDone: done,
            downloadTotal: total,
          );
        },
      );
      state = state.copyWith(
        phase: UpdatePhase.ready,
        installerPath: file.path,
        downloadDone: manifest.size,
        downloadTotal: manifest.size,
      );
      state = state.copyWith(phase: UpdatePhase.applying);
      await _service.applyUpdate(file);
    } on Object catch (e) {
      state = state.copyWith(
        phase: UpdatePhase.error,
        error: _friendly(e),
        clearInstaller: true,
      );
    }
  }

  void dismiss() {
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.applying) {
      return;
    }
    state = state.copyWith(
      phase: UpdatePhase.idle,
      clearManifest: true,
      clearError: true,
      clearInstaller: true,
    );
  }

  String _friendly(Object e) {
    if (e is SocketException || e is HttpException || e is TimeoutException) {
      return "Can't reach the update server. Check the connection and try again.";
    }
    if (e is StateError && e.message.contains('SHA-256')) {
      return "The download didn't match its checksum, so it was deleted.";
    }
    if (e is StateError && e.message.contains('size mismatch')) {
      return "The download size didn't match, so it was deleted.";
    }
    return 'Update failed. Try again, or download the installer from the website.';
  }
}
