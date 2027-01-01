// Icarus Pango addition — Apache-2.0

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/record/record_match_setup.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class RecordMatchButton extends ConsumerWidget {
  const RecordMatchButton({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ShadTooltip(
      builder: (context) => const Text(PangoStrings.recordMatchTooltip),
      child: ShadButton.outline(
        key: const ValueKey('pango-record-match'),
        height: height,
        padding: const EdgeInsets.only(left: 8, right: 10),
        leading: const Icon(LucideIcons.video, size: 16),
        onPressed: () => Navigator.push(context, RecordMatchSetup.route()),
        child: const Text(PangoStrings.recordMatch),
      ),
    );
  }
}
