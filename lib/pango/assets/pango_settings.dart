// Icarus Pango addition — Apache-2.0
//
// Pango's own settings, in %LOCALAPPDATA%\IcarusPango\settings.json. The
// sidecar reads the same file (sidecar/src/pango_sidecar/settings.py), so the
// keys and defaults match there. Automatic downloads stay off until the user
// says yes, on the installer or on the Downloads pill.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const llmFamilies = ['qwen', 'llama'];
const liveCaptionsEngines = ['auto', 'gpu', 'cpu'];

class PangoSettings {
  const PangoSettings({
    this.storageDir,
    this.autoDownload = false,
    this.llmFamily = 'qwen',
    this.weakRoundScore = 50,
    this.translateToEnglish = true,
    this.showLiveCaptions = true,
    this.spokenLanguage = 'fi',
    this.liveCaptionsEngine = 'auto',
  });

  factory PangoSettings.fromJson(Map<String, dynamic> json) => PangoSettings(
        storageDir: json['storageDir'] as String?,
        autoDownload: json['autoDownload'] == true,
        llmFamily: llmFamilies.contains(json['llmFamily'])
            ? json['llmFamily'] as String
            : 'qwen',
        weakRoundScore: (json['weakRoundScore'] as num?)?.toInt() ?? 50,
        translateToEnglish: json['translateToEnglish'] != false,
        showLiveCaptions: json['showLiveCaptions'] != false,
        spokenLanguage: json['spokenLanguage'] is String
            ? json['spokenLanguage'] as String
            : 'fi',
        liveCaptionsEngine:
            liveCaptionsEngines.contains(json['liveCaptionsEngine'])
                ? json['liveCaptionsEngine'] as String
                : 'auto',
      );

  /// Where models and tools go; null means the local folder.
  final String? storageDir;
  final bool autoDownload;
  final String llmFamily;

  /// Rounds scoring under this are marked red on the comms dashboard.
  final int weakRoundScore;

  /// Live captions and the review transcript are translated to English.
  /// On by default. Off keeps the spoken language.
  final bool translateToEnglish;

  /// Show the live caption overlay while recording. The recording strip stays.
  final bool showLiveCaptions;

  /// Last spoken language chosen for a recording.
  final String spokenLanguage;

  /// Live captions inference engine: 'auto', 'gpu' or 'cpu'.
  final String liveCaptionsEngine;

  Map<String, dynamic> toJson() => {
        'storageDir': storageDir,
        'autoDownload': autoDownload,
        'llmFamily': llmFamily,
        'weakRoundScore': weakRoundScore,
        'translateToEnglish': translateToEnglish,
        'showLiveCaptions': showLiveCaptions,
        'spokenLanguage': spokenLanguage,
        'liveCaptionsEngine': liveCaptionsEngine,
      };

  PangoSettings copyWith({
    String? storageDir,
    bool? autoDownload,
    String? llmFamily,
    int? weakRoundScore,
    bool? translateToEnglish,
    bool? showLiveCaptions,
    String? spokenLanguage,
    String? liveCaptionsEngine,
  }) =>
      PangoSettings(
        storageDir: storageDir ?? this.storageDir,
        autoDownload: autoDownload ?? this.autoDownload,
        llmFamily: llmFamily ?? this.llmFamily,
        weakRoundScore: weakRoundScore ?? this.weakRoundScore,
        translateToEnglish: translateToEnglish ?? this.translateToEnglish,
        showLiveCaptions: showLiveCaptions ?? this.showLiveCaptions,
        spokenLanguage: spokenLanguage ?? this.spokenLanguage,
        liveCaptionsEngine: liveCaptionsEngine ?? this.liveCaptionsEngine,
      );

  /// %LOCALAPPDATA%\IcarusPango, where analyses, voices and the token live.
  static String localRoot({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final local = env['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) return p.join(local, 'IcarusPango');
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '.';
    return p.join(home, '.local', 'share', 'IcarusPango');
  }

  static File file({String? root}) =>
      File(p.join(root ?? localRoot(), 'settings.json'));

  String storageRoot({String? root}) => storageDir ?? root ?? localRoot();

  static PangoSettings load({String? root}) {
    final f = file(root: root);
    try {
      if (!f.existsSync()) return const PangoSettings();
      final data = jsonDecode(f.readAsStringSync());
      return data is Map<String, dynamic>
          ? PangoSettings.fromJson(data)
          : const PangoSettings();
    } on FormatException {
      return const PangoSettings();
    } on FileSystemException {
      return const PangoSettings();
    }
  }

  /// Keeps keys this version doesn't know, so an older app doesn't drop a
  /// newer one's settings.
  Future<void> save({String? root}) async {
    final f = file(root: root);
    await f.parent.create(recursive: true);
    Map<String, dynamic> existing = {};
    try {
      final data = jsonDecode(await f.readAsString());
      if (data is Map<String, dynamic>) existing = data;
    } on Object {
      existing = {};
    }
    final tmp = File('${f.path}.partial');
    await tmp.writeAsString(
        const JsonEncoder.withIndent(' ').convert({...existing, ...toJson()}));
    await tmp.rename(f.path);
  }
}
