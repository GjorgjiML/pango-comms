// Icarus Pango addition — Apache-2.0
//
// Start a recording session: map and starting side, then capture the game,
// desktop audio and Discord. Stop opens the same review as a dropped VOD.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/maps.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/pango_settings.dart';
import 'package:pango/pango/match_review/match_review_screen.dart';
import 'package:pango/pango/match_review/match_review_session.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/model/vod_id.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/record/overlay_channel.dart';
import 'package:pango/pango/record/speech_languages.dart';
import 'package:pango/pango/sidecar/sidecar_client.dart';
import 'package:pango/pango/sidecar/sidecar_provider.dart';
import 'package:pango/widgets/eased_route_transition.dart';
import 'package:pango/widgets/window_chrome.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class RecordMatchSetup extends ConsumerStatefulWidget {
  const RecordMatchSetup({super.key, this.overlay, this.settingsRoot});

  final OverlayChannel? overlay;

  /// Settings folder override, used by tests so they don't touch the real file.
  final String? settingsRoot;

  static Route<void> route() => PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const RecordMatchSetup(),
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 150),
        transitionsBuilder: (_, animation, __, child) =>
            EasedRouteTransition(animation: animation, child: child),
      );

  @override
  ConsumerState<RecordMatchSetup> createState() => _RecordMatchSetupState();
}

class _RecordMatchSetupState extends ConsumerState<RecordMatchSetup> {
  MapValue? _map;
  RoundSide? _side;
  String? _deviceId;
  SpeechLanguage _language = speechLanguageByCode('fi');
  bool _translateToEnglish = true;
  bool _showLiveCaptions = true;
  String _liveCaptionsEngine = 'auto';
  final _name = TextEditingController();
  Map<String, dynamic>? _sources;
  String? _error;
  bool _recording = false;
  String _status = PangoStrings.recordingNow;
  final _captions = <SidecarCaption>[];
  late final OverlayChannel _overlay;
  Timer? _sourcePoll;

  SidecarClient get _client => ref.read(sidecarClientProvider);

  @override
  void initState() {
    super.initState();
    _overlay = widget.overlay ?? OverlayChannel();
    _overlay.listen();
    _overlay.onAction = (action) {
      if (action == 'stop') unawaited(_stop());
    };
    _loadPrefs();
    unawaited(_loadSources());
    _sourcePoll = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_recording) unawaited(_loadSources());
    });
  }

  void _loadPrefs() {
    final settings = PangoSettings.load(root: widget.settingsRoot);
    _translateToEnglish = settings.translateToEnglish;
    _showLiveCaptions = settings.showLiveCaptions;
    _language = speechLanguageByCode(settings.spokenLanguage);
    _liveCaptionsEngine = settings.liveCaptionsEngine;
  }

  Future<void> _saveChain = Future<void>.value();

  Future<void> _savePrefs() {
    final next = _saveChain.then((_) => _writePrefs());
    _saveChain = next.catchError((_) {});
    return next;
  }

  Future<void> _writePrefs() async {
    final current = PangoSettings.load(root: widget.settingsRoot);
    await current
        .copyWith(
          translateToEnglish: _translateToEnglish,
          showLiveCaptions: _showLiveCaptions,
          spokenLanguage: _language.code,
          liveCaptionsEngine: _liveCaptionsEngine,
        )
        .save(root: widget.settingsRoot);
  }

  @override
  void dispose() {
    _sourcePoll?.cancel();
    _overlay.onAction = null;
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    try {
      final sources = await _client.call('list_capture_sources');
      if (!mounted) return;
      setState(() {
        _sources = sources;
        _deviceId = sources['defaultPlayback'] as String?;
      });
    } on SidecarFailure catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Map<String, dynamic>? get _valorantWindow {
    final window = _sources?['valorantWindow'];
    return window is Map<String, dynamic> ? window : null;
  }

  bool get _canStart =>
      _map != null &&
      _side != null &&
      !_recording &&
      _deviceId != null &&
      _valorantWindow != null;

  Future<void> _start() async {
    final map = _map;
    final side = _side;
    if (map == null || side == null) return;
    setState(() {
      _recording = true;
      _error = null;
      _captions.clear();
      _status = PangoStrings.recordingNow;
    });
    try {
      await _overlay.show();
      await _overlay.setCaptionsVisible(_showLiveCaptions);
      await _overlay.setStatus(PangoStrings.recordingNow);
    } catch (_) {
      // Overlay is Windows-only; recording still runs without it.
    }
    final discord = (_sources?['discord'] as List?) ?? const [];
    final req = _client.request('record_start', {
      'map': map.name,
      'startingSide': side.name,
      if (_deviceId != null) 'gameDeviceId': _deviceId,
      if (discord.isNotEmpty) 'commsPid': (discord.first as Map)['pid'],
      'liveCaptions': _showLiveCaptions,
      'liveAsrEngine': _liveCaptionsEngine,
      'allowDownload': true,
      'language': _language.code,
      'translate': shouldTranslateToEnglish(
        _language.code,
        translate: _translateToEnglish,
      ),
      if (_name.text.trim().isNotEmpty) 'name': _name.text.trim(),
    });
    await for (final event in req.events) {
      if (!mounted) return;
      switch (event) {
        case SidecarProgress(:final message):
          setState(() => _status = message);
          unawaited(_overlay.setStatus(message).catchError((_) {}));
        case SidecarCaption():
          setState(() {
            _captions.add(event);
            if (_captions.length > 4) _captions.removeAt(0);
          });
          unawaited(_pushCaptions());
        case SidecarHealth(
            :final gameSilent,
            :final commsMissing,
            :final elapsedMs
          ):
          final bits = <String>[
            PangoStrings.recordingNow,
            _clock(elapsedMs),
            if (gameSilent) PangoStrings.gameAudioSilent,
            if (commsMissing) PangoStrings.commsSilent,
          ];
          final line = bits.join(' · ');
          setState(() => _status = line);
          unawaited(_overlay.setStatus(line).catchError((_) {}));
        case SidecarResult(:final result):
          await _finish(result, map.name, side);
          return;
        case SidecarFailure(:final userMessage):
          setState(() {
            _error = userMessage;
            _recording = false;
          });
          unawaited(_overlay.hide().catchError((_) {}));
          return;
        default:
          break;
      }
    }
  }

  Future<void> _pushCaptions() async {
    try {
      await _overlay.setCaptions(
        [for (final c in _captions) c.text],
        [for (final c in _captions) c.confidence < 0.5],
      );
    } catch (_) {}
  }

  Future<void> _stop() async {
    if (!_recording) return;
    try {
      await _client.call('record_stop');
    } on SidecarFailure catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _finish(
      Map<String, dynamic> result, String map, RoundSide side) async {
    try {
      await _overlay.hide();
    } catch (_) {}
    final path = result['path'] as String?;
    if (path == null) {
      setState(() {
        _recording = false;
        _error = 'The recording was not saved.';
      });
      return;
    }
    final commsTrack = (result['commsTrack'] as num?)?.toInt() ?? 1;
    final durationMs = (result['durationMs'] as num?)?.toInt() ?? 0;
    try {
      final id = (await computeVodId(path)).replaceFirst('sha256:', '');
      await ensureVodCopy(id, path);
    } catch (_) {}
    if (!mounted) return;
    final session = MatchReviewSession.pending(
      AnalyzeRequest(
        vodPath: path,
        map: map,
        audioTrack: commsTrack,
        startingSide: side,
        asrPreset: 'accurate',
        allowDownload: true,
        language: _language.code,
        translate: shouldTranslateToEnglish(
          _language.code,
          translate: _translateToEnglish,
        ),
      ),
      durationMs: durationMs,
    );
    unawaited(session.run(_client));
    await Navigator.pushReplacement(
      context,
      MatchReviewScreen.route(session),
    );
  }

  String _liveEngineLabel(String value) {
    switch (value) {
      case 'gpu':
        return PangoStrings.liveEngineGpu;
      case 'cpu':
        return PangoStrings.liveEngineCpu;
      default:
        return PangoStrings.liveEngineAuto;
    }
  }

  String _liveEngineStatusNote() {
    final info = _sources?['liveAsr'];
    if (_liveCaptionsEngine == 'cpu') {
      return 'Uses processor (Whisper small).';
    }
    if (info is! Map) {
      return _liveCaptionsEngine == 'gpu'
          ? 'Uses GPU (Whisper medium) when recording starts.'
          : 'Uses GPU (Whisper medium) when available, else CPU (Whisper small).';
    }
    final gpuAvailable = info['gpuAvailable'] == true;
    final gpuName = info['gpuName'] as String?;
    final activeModel = (info['activeModel'] as String?) ?? 'medium';
    final computeType = info['computeType'] as String?;
    final fallbackReason = info['fallbackReason'] as String?;
    if (gpuAvailable) {
      final card = gpuName ?? 'GPU';
      final quant = computeType != null ? ' ($computeType)' : '';
      return 'Ready on $card · Whisper $activeModel$quant.';
    }
    if (_liveCaptionsEngine == 'gpu') {
      return fallbackReason ?? 'No compatible GPU detected. Switch to Auto or CPU.';
    }
    return fallbackReason ?? 'No compatible GPU detected; falling back to CPU (Whisper small).';
  }

  String _captureSourceLabel() {
    final window = _valorantWindow;
    if (window == null) return PangoStrings.valorantWindowMissing;
    final title = window['title'] ?? 'VALORANT';
    final exe = window['exe'];
    final width = window['width'];
    final height = window['height'];
    final bits = <String>['${PangoStrings.valorantWindowFound}: $title'];
    if (exe != null) bits.add('$exe');
    if (width != null && height != null) bits.add('${width}x$height');
    return bits.join(' · ');
  }

  String _clock(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final devices = (_sources?['playbackDevices'] as List?) ?? const [];
    final discord = (_sources?['discord'] as List?) ?? const [];
    return Scaffold(
      backgroundColor: theme.background,
      body: Column(
        children: [
          AppWindowStrip(
            child: Row(
              children: [
                IconButton(
                  tooltip: PangoStrings.back,
                  onPressed: _recording ? null : () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.arrowLeft, size: 18),
                ),
                const Text(PangoStrings.recordTitle),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(PangoStrings.recordHint,
                        style: TextStyle(color: theme.mutedForeground)),
                    const SizedBox(height: 8),
                    Text(
                        shouldTranslateToEnglish(_language.code,
                                translate: _translateToEnglish)
                            ? PangoStrings.finnishCaptions
                            : PangoStrings.originalCaptions,
                        style: TextStyle(color: theme.mutedForeground)),
                    const SizedBox(height: 24),
                    const Text(PangoStrings.recordingName),
                    const SizedBox(height: 8),
                    ShadInput(
                      key: const ValueKey('pango-record-name'),
                      controller: _name,
                      placeholder: const Text(PangoStrings.recordingNameHint),
                      enabled: !_recording,
                    ),
                    const SizedBox(height: 16),
                    const Text(PangoStrings.spokenLanguage),
                    const SizedBox(height: 8),
                    ShadSelect<SpeechLanguage>(
                      key: const ValueKey('pango-record-language'),
                      initialValue: _language,
                      minWidth: 472,
                      options: [
                        for (final language in speechLanguages)
                          ShadOption(
                              value: language, child: Text(language.label)),
                      ],
                      selectedOptionBuilder: (context, language) =>
                          Text(language.label),
                      onChanged: _recording
                          ? null
                          : (language) {
                              if (language != null) {
                                setState(() => _language = language);
                                unawaited(_savePrefs());
                              }
                            },
                    ),
                    const SizedBox(height: 6),
                    Text(
                        shouldTranslateToEnglish(_language.code,
                                translate: _translateToEnglish)
                            ? PangoStrings.spokenLanguageHint
                            : PangoStrings.spokenLanguageOriginalHint,
                        style: TextStyle(color: theme.mutedForeground)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                            child: Text(PangoStrings.translateToEnglish)),
                        ShadSwitch(
                          key: const ValueKey('pango-record-translate'),
                          value: _translateToEnglish,
                          enabled: !_recording,
                          onChanged: _recording
                              ? null
                              : (on) {
                                  setState(() => _translateToEnglish = on);
                                  unawaited(_savePrefs());
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(PangoStrings.translateToEnglishHint,
                        style: TextStyle(color: theme.mutedForeground)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                            child: Text(PangoStrings.showLiveCaptions)),
                        ShadSwitch(
                          key: const ValueKey('pango-record-live-captions'),
                          value: _showLiveCaptions,
                          enabled: !_recording,
                          onChanged: _recording
                              ? null
                              : (on) {
                                  setState(() => _showLiveCaptions = on);
                                  unawaited(_savePrefs());
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(PangoStrings.showLiveCaptionsHint,
                        style: TextStyle(color: theme.mutedForeground)),
                    const SizedBox(height: 16),
                    const Text(PangoStrings.liveCaptionsEngine),
                    const SizedBox(height: 8),
                    ShadSelect<String>(
                      key: const ValueKey('pango-record-live-engine'),
                      initialValue: _liveCaptionsEngine,
                      minWidth: 472,
                      options: const [
                        ShadOption(
                            value: 'auto',
                            child: Text(PangoStrings.liveEngineAuto)),
                        ShadOption(
                            value: 'gpu',
                            child: Text(PangoStrings.liveEngineGpu)),
                        ShadOption(
                            value: 'cpu',
                            child: Text(PangoStrings.liveEngineCpu)),
                      ],
                      selectedOptionBuilder: (context, value) =>
                          Text(_liveEngineLabel(value)),
                      onChanged: _recording
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() => _liveCaptionsEngine = value);
                                unawaited(_savePrefs());
                              }
                            },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _liveEngineStatusNote(),
                      key: const ValueKey('pango-record-live-engine-note'),
                      style: TextStyle(color: theme.mutedForeground),
                    ),
                    const SizedBox(height: 16),
                    const Text(PangoStrings.map),
                    const SizedBox(height: 8),
                    ShadSelect<MapValue>(
                      key: const ValueKey('pango-record-map'),
                      placeholder: const Text(PangoStrings.pickMap),
                      initialValue: _map,
                      minWidth: 472,
                      options: [
                        for (final m in [
                          ...Maps.availableMaps,
                          ...Maps.outofplayMaps
                        ])
                          ShadOption(
                              value: m, child: Text(Maps.displayName(m))),
                      ],
                      selectedOptionBuilder: (context, m) =>
                          Text(Maps.displayName(m)),
                      onChanged: _recording
                          ? null
                          : (m) => setState(() => _map = m),
                    ),
                    const SizedBox(height: 16),
                    const Text(PangoStrings.startingSide),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final side in RoundSide.values)
                          ShadButton(
                            key: ValueKey('pango-record-side-${side.name}'),
                            onPressed: _recording
                                ? null
                                : () => setState(() => _side = side),
                            child: Text(side == RoundSide.attack
                                ? PangoStrings.attack
                                : PangoStrings.defense),
                          ),
                      ],
                    ),
                    if (_side == null) ...[
                      const SizedBox(height: 6),
                      Text(PangoStrings.pickSide,
                          style: TextStyle(color: theme.mutedForeground)),
                    ],
                    const SizedBox(height: 16),
                    const Text(PangoStrings.desktopAudio),
                    const SizedBox(height: 8),
                    ShadSelect<String>(
                      key: const ValueKey('pango-record-device'),
                      placeholder: const Text(PangoStrings.desktopAudio),
                      initialValue: _deviceId,
                      minWidth: 472,
                      options: [
                        for (final d in devices)
                          ShadOption(
                            value: '${(d as Map)['id']}',
                            child: Text('${d['name']}'),
                          ),
                      ],
                      selectedOptionBuilder: (context, id) {
                        final match = devices.cast<Map>().where((d) => d['id'] == id);
                        return Text(match.isEmpty ? id : '${match.first['name']}');
                      },
                      onChanged: _recording
                          ? null
                          : (id) => setState(() => _deviceId = id),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      discord.isEmpty
                          ? PangoStrings.discordMissing
                          : '${PangoStrings.discordFound}: ${(discord.first as Map)['name']}',
                    ),
                    const SizedBox(height: 16),
                    const Text(PangoStrings.captureSource),
                    const SizedBox(height: 6),
                    Text(
                      _captureSourceLabel(),
                      key: const ValueKey('pango-record-capture-source'),
                    ),
                    if (_valorantWindow?['minimized'] == true) ...[
                      const SizedBox(height: 6),
                      Text(PangoStrings.valorantWindowMinimized,
                          style: TextStyle(color: theme.mutedForeground)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: theme.destructive)),
                    ],
                    if (_recording) ...[
                      const SizedBox(height: 16),
                      Text(_status),
                      for (final c in _captions)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            c.text,
                            style: TextStyle(
                              color: c.confidence < 0.5
                                  ? theme.mutedForeground
                                  : theme.foreground,
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                    if (_recording)
                      ShadButton(
                        key: const ValueKey('pango-record-stop'),
                        onPressed: _stop,
                        child: const Text(PangoStrings.stopRecording),
                      )
                    else
                      ShadButton(
                        key: const ValueKey('pango-record-start'),
                        enabled: _canStart,
                        onPressed: _start,
                        child: const Text(PangoStrings.startRecording),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
