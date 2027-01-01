// Pango addition — Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/assets/downloads_pill.dart';
import 'package:pango/pango/match_review/review_match_button.dart';
import 'package:pango/pango/record/record_match_button.dart';
import 'package:pango/pango/match_review/vod_library_view.dart';
import 'package:pango/pango/update/update_banner.dart';
import 'package:pango/pango/update/update_controller.dart';
import 'package:pango/widgets/window_chrome.dart';

/// The first screen: folders, videos, and the weekly review.
class PangoHome extends ConsumerStatefulWidget {
  const PangoHome({super.key});

  @override
  ConsumerState<PangoHome> createState() => _PangoHomeState();
}

class _PangoHomeState extends ConsumerState<PangoHome> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(assetsControllerProvider.notifier).startOnLaunch();
      ref.read(updateControllerProvider.notifier).startOnLaunch();
    });
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Scaffold(
      backgroundColor: theme.background,
      body: const Column(
        children: [
          AppWindowStrip(
            child: Row(
              children: [
                PangoWordmark(),
                Expanded(
                  child: WindowDragArea(child: SizedBox.expand()),
                ),
                RecordMatchButton(height: 32),
                SizedBox(width: 8),
                ReviewMatchButton(height: 32),
                SizedBox(width: 8),
                DownloadsPill(height: 32),
              ],
            ),
          ),
          UpdateBanner(),
          DownloadsBanner(),
          Expanded(child: VodLibraryView()),
        ],
      ),
    );
  }
}
