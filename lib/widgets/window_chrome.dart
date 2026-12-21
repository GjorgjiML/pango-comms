// Pango addition — Apache-2.0
import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:window_manager/window_manager.dart';

const double kWindowStripHeight = 40;

class WindowDragArea extends StatelessWidget {
  const WindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DragToMoveArea(child: child);
}

class PangoWordmark extends StatelessWidget {
  const PangoWordmark({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/logo.png',
            width: 18,
            height: 18,
            filterQuality: FilterQuality.medium,
          ),
          const SizedBox(width: 8),
          const Text(
            'Pango Comms',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// The strip the app draws in place of the native title bar.
class AppWindowStrip extends StatelessWidget {
  const AppWindowStrip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('app-window-strip'),
      height: kWindowStripHeight,
      decoration: BoxDecoration(
        color: Settings.tacticalVioletTheme.card,
        border: Border(
          bottom: BorderSide(color: Settings.tacticalVioletTheme.border),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: child),
          const WindowCaptionButtons(),
        ],
      ),
    );
  }
}

class WindowCaptionButtons extends StatelessWidget {
  const WindowCaptionButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Settings.tacticalVioletTheme.foreground;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Minimize',
          icon: Icon(Icons.remove, size: 16, color: color),
          onPressed: windowManager.minimize,
        ),
        IconButton(
          tooltip: 'Maximize',
          icon: Icon(Icons.crop_square, size: 14, color: color),
          onPressed: () async {
            if (await windowManager.isMaximized()) {
              await windowManager.unmaximize();
            } else {
              await windowManager.maximize();
            }
          },
        ),
        IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close, size: 16, color: color),
          onPressed: windowManager.close,
        ),
      ],
    );
  }
}
