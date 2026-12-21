// Icarus Pango addition — Apache-2.0
//
// Review replaces the setup page as soon as the rounds exist, which is
// before analysis.json is saved. The Replays row reloads when that review
// leaves, or a video that just finished never shows up.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/pango/model/vod_history.dart';

class VodHistoryRefresh extends StatefulWidget {
  const VodHistoryRefresh({super.key, required this.child});

  final Widget child;

  @override
  State<VodHistoryRefresh> createState() => _VodHistoryRefreshState();
}

class _VodHistoryRefreshState extends State<VodHistoryRefresh> {
  ProviderContainer? _container;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  @override
  void dispose() {
    _container?.invalidate(vodHistoryProvider);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
