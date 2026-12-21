// Icarus Pango addition — Apache-2.0
//
// latest.json from the Windows update feed, plus version and SHA-256 helpers
// the updater and its tests share.

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Default feed for signed Windows installs.
const defaultUpdateFeedUrl =
    'https://downloads.pango-coach.app/windows/stable/latest.json';

/// Running app identity from pubspec / PackageInfo.
class AppVersion {
  const AppVersion({required this.version, required this.buildNumber});

  final String version;
  final int buildNumber;

  String get label => '$version+$buildNumber';
}

/// One row of windows/stable/latest.json.
class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.buildNumber,
    required this.tag,
    required this.publishedAt,
    required this.notes,
    required this.url,
    required this.sha256,
    required this.size,
    required this.mandatory,
  });

  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    final version = '${json['version'] ?? ''}'.trim();
    final url = '${json['url'] ?? ''}'.trim();
    final sha = '${json['sha256'] ?? ''}'.trim().toLowerCase();
    final build = json['buildNumber'];
    final size = json['size'];
    if (version.isEmpty || !_isSemver(version)) {
      throw const FormatException('latest.json: missing or invalid version');
    }
    if (build is! num) {
      throw const FormatException('latest.json: missing buildNumber');
    }
    final uri = Uri.tryParse(url);
    if (url.isEmpty ||
        uri == null ||
        !uri.isAbsolute ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const FormatException('latest.json: missing or invalid url');
    }
    if (!_isSha256Hex(sha)) {
      throw const FormatException('latest.json: missing or invalid sha256');
    }
    if (size is! num || size < 0) {
      throw const FormatException('latest.json: missing or invalid size');
    }
    return UpdateManifest(
      version: version,
      buildNumber: build.toInt(),
      tag: '${json['tag'] ?? ''}'.trim(),
      publishedAt: '${json['publishedAt'] ?? ''}'.trim(),
      notes: '${json['notes'] ?? ''}'.trim(),
      url: url,
      sha256: sha,
      size: size.toInt(),
      mandatory: json['mandatory'] == true,
    );
  }

  factory UpdateManifest.parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('latest.json: root must be an object');
    }
    return UpdateManifest.fromJson(decoded);
  }

  final String version;
  final int buildNumber;
  final String tag;
  final String publishedAt;
  final String notes;
  final String url;
  final String sha256;
  final int size;
  final bool mandatory;

  String get label => '$version+$buildNumber';

  Map<String, dynamic> toJson() => {
        'version': version,
        'buildNumber': buildNumber,
        'tag': tag,
        'publishedAt': publishedAt,
        'notes': notes,
        'url': url,
        'sha256': sha256,
        'size': size,
        'mandatory': mandatory,
      };
}

/// True when [remote] is newer than [current] (semver first, then build).
bool isUpdateNewer(UpdateManifest remote, AppVersion current) {
  final byName = compareSemver(remote.version, current.version);
  if (byName != 0) return byName > 0;
  return remote.buildNumber > current.buildNumber;
}

/// Compare dotted semver strings (major.minor.patch[+prerelease ignored]).
/// Returns negative / zero / positive like Comparator.
int compareSemver(String a, String b) {
  final left = _semverParts(a);
  final right = _semverParts(b);
  for (var i = 0; i < 3; i++) {
    final diff = left[i].compareTo(right[i]);
    if (diff != 0) return diff;
  }
  return 0;
}

/// Hex SHA-256 of [bytes], lower-case.
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// True when [actualHex] matches [expectedHex] (case-insensitive).
bool sha256Matches(String expectedHex, String actualHex) =>
    expectedHex.trim().toLowerCase() == actualHex.trim().toLowerCase();

bool _isSemver(String value) =>
    RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$').hasMatch(value);

bool _isSha256Hex(String value) =>
    RegExp(r'^[0-9a-f]{64}$').hasMatch(value);

List<int> _semverParts(String value) {
  final core = value.split(RegExp(r'[-+]')).first;
  final bits = core.split('.');
  if (bits.length < 3) {
    throw FormatException('not a semver: $value');
  }
  return [
    int.parse(bits[0]),
    int.parse(bits[1]),
    int.parse(bits[2]),
  ];
}
