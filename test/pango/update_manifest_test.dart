// Icarus Pango addition — Apache-2.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pango/pango/update/update_manifest.dart';

void main() {
  group('compareSemver', () {
    test('orders major.minor.patch', () {
      expect(compareSemver('1.0.0', '1.0.1'), lessThan(0));
      expect(compareSemver('1.2.0', '1.1.9'), greaterThan(0));
      expect(compareSemver('2.0.0', '1.9.9'), greaterThan(0));
      expect(compareSemver('1.0.0', '1.0.0'), 0);
    });

    test('ignores pre-release and build metadata for the core compare', () {
      expect(compareSemver('1.0.1-beta', '1.0.0'), greaterThan(0));
      expect(compareSemver('1.0.0+5', '1.0.0+9'), 0);
    });
  });

  group('isUpdateNewer', () {
    const current = AppVersion(version: '1.0.0', buildNumber: 1);

    test('true when remote semver is higher', () {
      final remote = _manifest(version: '1.0.1', buildNumber: 1);
      expect(isUpdateNewer(remote, current), isTrue);
    });

    test('true when same semver but higher buildNumber', () {
      final remote = _manifest(version: '1.0.0', buildNumber: 2);
      expect(isUpdateNewer(remote, current), isTrue);
    });

    test('false when remote is older or equal', () {
      expect(
        isUpdateNewer(_manifest(version: '1.0.0', buildNumber: 1), current),
        isFalse,
      );
      expect(
        isUpdateNewer(_manifest(version: '0.9.9', buildNumber: 99), current),
        isFalse,
      );
    });
  });

  group('UpdateManifest.parse', () {
    test('reads a full latest.json object', () {
      final manifest = UpdateManifest.parse(jsonEncode({
        'version': '1.0.1',
        'buildNumber': 2,
        'tag': 'v1.0.1',
        'publishedAt': '2026-12-21T17:00:00Z',
        'notes': 'Release notes...',
        'url':
            'https://downloads.pango-coach.app/windows/stable/PangoComms-Setup-1.0.1.exe',
        'sha256': 'a' * 64,
        'size': 12345678,
        'mandatory': false,
      }));
      expect(manifest.version, '1.0.1');
      expect(manifest.buildNumber, 2);
      expect(manifest.tag, 'v1.0.1');
      expect(manifest.size, 12345678);
      expect(manifest.mandatory, isFalse);
      expect(manifest.sha256, 'a' * 64);
    });

    test('normalizes sha256 to lower-case', () {
      final manifest = UpdateManifest.parse(jsonEncode(_validJson()
        ..['sha256'] = 'AB' * 32));
      expect(manifest.sha256, 'ab' * 32);
    });

    test('rejects missing fields and bad hashes', () {
      expect(() => UpdateManifest.parse('[]'), throwsFormatException);
      expect(
        () => UpdateManifest.parse(jsonEncode(_validJson()..remove('url'))),
        throwsFormatException,
      );
      expect(
        () => UpdateManifest.parse(jsonEncode(_validJson()..['sha256'] = 'nope')),
        throwsFormatException,
      );
      expect(
        () => UpdateManifest.parse(jsonEncode(_validJson()..['version'] = '1')),
        throwsFormatException,
      );
      expect(
        () => UpdateManifest.parse(
            jsonEncode(_validJson()..['url'] = 'ftp://evil.example/x.exe')),
        throwsFormatException,
      );
    });
  });

  group('sha256 helpers', () {
    test('hex digest and match', () {
      final hex = sha256Hex(utf8.encode('pango'));
      expect(hex.length, 64);
      expect(sha256Matches(hex.toUpperCase(), hex), isTrue);
      expect(sha256Matches('b' * 64, hex), isFalse);
    });
  });
}

Map<String, dynamic> _validJson() => {
      'version': '1.0.1',
      'buildNumber': 2,
      'tag': 'v1.0.1',
      'publishedAt': '2026-12-21T17:00:00Z',
      'notes': 'notes',
      'url':
          'https://downloads.pango-coach.app/windows/stable/PangoComms-Setup-1.0.1.exe',
      'sha256': 'a' * 64,
      'size': 100,
      'mandatory': false,
    };

UpdateManifest _manifest({required String version, required int buildNumber}) =>
    UpdateManifest(
      version: version,
      buildNumber: buildNumber,
      tag: 'v$version',
      publishedAt: '2026-12-21T17:00:00Z',
      notes: '',
      url:
          'https://downloads.pango-coach.app/windows/stable/PangoComms-Setup-$version.exe',
      sha256: 'a' * 64,
      size: 1,
      mandatory: false,
    );
