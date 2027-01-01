// Icarus Pango addition — Apache-2.0

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/pango_settings.dart';
import 'package:pango/pango/match_review/match_review_session.dart';
import 'package:pango/pango/record/speech_languages.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/record/overlay_channel.dart';
import 'package:pango/pango/record/record_match_setup.dart';
import 'package:pango/pango/sidecar/sidecar_provider.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'fakes.dart';

void main() {
  testWidgets('record setup needs map and side before start', (tester) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final started = <FakeProcess>[];
    final client = fakeClient(started);

    Future<void> settle([bool Function()? until]) async {
      for (var i = 0; i < 40 && !(until?.call() ?? i > 1); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pump();
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [sidecarClientProvider.overrideWithValue(client)],
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: RecordMatchSetup(overlay: OverlayChannel()),
      ),
    ));
    await settle(
        () => started.isNotEmpty && started.single.requests.isNotEmpty);
    final process = started.single;
    expect(process.requests.single['method'], 'list_capture_sources');
    await tester.runAsync(() async {
      process.send({
        'id': process.requests.last['id'],
        'result': {
          'playbackDevices': [
            {'id': 'dev1', 'name': 'Headphones', 'default': true}
          ],
          'discord': [
            {'pid': 9, 'name': 'Discord.exe'}
          ],
          'valorantWindow': {
            'hwnd': 42,
            'title': 'VALORANT',
            'exe': 'VALORANT-Win64-Shipping.exe',
            'width': 1920,
            'height': 1080,
            'minimized': false,
          },
          'defaultPlayback': 'dev1',
        },
      });
    });
    await settle();

    final start = tester.widget<ShadButton>(
        find.byKey(const ValueKey('pango-record-start')));
    expect(start.enabled, isFalse);

    await tester.tap(find.byKey(const ValueKey('pango-record-map')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haven').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pango-record-side-attack')));
    await tester.pump();

    final ready = tester.widget<ShadButton>(
        find.byKey(const ValueKey('pango-record-start')));
    expect(ready.enabled, isTrue);
    expect(find.text(PangoStrings.startRecording), findsOneWidget);
    expect(find.byKey(const ValueKey('pango-record-name')), findsOneWidget);
    expect(find.byKey(const ValueKey('pango-record-language')), findsOneWidget);
    expect(find.text('Finnish'), findsOneWidget);
    expect(find.byKey(const ValueKey('pango-record-capture-source')), findsOneWidget);
    expect(find.textContaining('VALORANT-Win64-Shipping.exe'), findsOneWidget);
    expect(find.byKey(const ValueKey('pango-record-live-engine')), findsOneWidget);
    expect(find.byKey(const ValueKey('pango-record-live-engine-note')), findsOneWidget);
  });

  test('analyze request for a recording asks for the chosen language', () {
    const finnish = AnalyzeRequest(
      vodPath: 'Haven scrim.mkv',
      map: 'haven',
      audioTrack: 1,
      language: 'fi',
      translate: true,
    );
    expect(finnish.toParams()['options']['language'], 'fi');
    expect(finnish.toParams()['options']['translate'], isTrue);
    expect(finnish.toParams()['audioTrack'], 1);

    const english = AnalyzeRequest(
      vodPath: 'Haven scrim.mkv',
      map: 'haven',
      audioTrack: 1,
      language: 'en',
      translate: false,
    );
    expect(english.toParams()['options'].containsKey('language'), isFalse);
    expect(english.toParams()['options'].containsKey('translate'), isFalse);
  });

  test('translation stays on unless the saved setting turns it off', () {
    expect(shouldTranslateToEnglish('fi'), isTrue);
    expect(shouldTranslateToEnglish('fi', translate: true), isTrue);
    expect(shouldTranslateToEnglish('fi', translate: false), isFalse);
    expect(shouldTranslateToEnglish('en', translate: true), isFalse);

    final dir = Directory.systemTemp.createTempSync('pango-record-settings');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(PangoSettings.load(root: dir.path).translateToEnglish, isTrue);
    expect(PangoSettings.load(root: dir.path).showLiveCaptions, isTrue);
  });

  testWidgets('translate and live caption switches default on and are remembered',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('pango-record-settings');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final started = <FakeProcess>[];
    final client = fakeClient(started);

    Future<void> settle([bool Function()? until]) async {
      for (var i = 0; i < 40 && !(until?.call() ?? i > 1); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pump();
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [sidecarClientProvider.overrideWithValue(client)],
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: RecordMatchSetup(
          overlay: OverlayChannel(),
          settingsRoot: dir.path,
        ),
      ),
    ));
    await settle(() => started.isNotEmpty && started.single.requests.isNotEmpty);

    final translate = tester.widget<ShadSwitch>(
        find.byKey(const ValueKey('pango-record-translate')));
    final captions = tester.widget<ShadSwitch>(
        find.byKey(const ValueKey('pango-record-live-captions')));
    expect(translate.value, isTrue);
    expect(captions.value, isTrue);
    expect(find.text(PangoStrings.translateToEnglish), findsOneWidget);
    expect(find.text(PangoStrings.showLiveCaptions), findsOneWidget);

    await tester.runAsync(() async {
      tester
          .widget<ShadSwitch>(
              find.byKey(const ValueKey('pango-record-translate')))
          .onChanged
          ?.call(false);
      tester
          .widget<ShadSwitch>(
              find.byKey(const ValueKey('pango-record-live-captions')))
          .onChanged
          ?.call(false);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 800)));

    expect(
        tester
            .widget<ShadSwitch>(
                find.byKey(const ValueKey('pango-record-translate')))
            .value,
        isFalse);
    expect(
        tester
            .widget<ShadSwitch>(
                find.byKey(const ValueKey('pango-record-live-captions')))
            .value,
        isFalse);


    final saved = PangoSettings.load(root: dir.path);
    expect(saved.translateToEnglish, isFalse);
    expect(saved.showLiveCaptions, isFalse);
  });


  test('live captions engine defaults to auto and persists in settings', () async {
    final dir = Directory.systemTemp.createTempSync('pango-live-engine-settings');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(PangoSettings.load(root: dir.path).liveCaptionsEngine, 'auto');
    await PangoSettings.load(root: dir.path)
        .copyWith(liveCaptionsEngine: 'gpu')
        .save(root: dir.path);
    expect(PangoSettings.load(root: dir.path).liveCaptionsEngine, 'gpu');
    await PangoSettings.load(root: dir.path)
        .copyWith(liveCaptionsEngine: 'cpu')
        .save(root: dir.path);
    expect(PangoSettings.load(root: dir.path).liveCaptionsEngine, 'cpu');
  });
}
