// Pango addition — Apache-2.0
import 'package:flutter/material.dart';

class LoadingSpinner extends StatefulWidget {
  const LoadingSpinner({super.key, this.strokeWidth, this.color});

  final double? strokeWidth;
  final Color? color;

  static final Duration cycle =
      CircularProgressIndicator.defaultAnimationDuration * 0.6;

  @override
  State<LoadingSpinner> createState() => _LoadingSpinnerState();
}

class _LoadingSpinnerState extends State<LoadingSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LoadingSpinner.cycle,
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CircularProgressIndicator(
      controller: _controller,
      strokeWidth: widget.strokeWidth,
      color: widget.color,
    );
  }
}
