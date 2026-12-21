// Pango addition — Apache-2.0
import 'package:flutter/widgets.dart';
import 'package:pango/const/settings.dart';

class EasedRouteTransition extends StatefulWidget {
  const EasedRouteTransition({
    super.key,
    required this.animation,
    required this.child,
    this.scaleFrom,
  });

  final Animation<double> animation;
  final Widget child;
  final double? scaleFrom;

  @override
  State<EasedRouteTransition> createState() => _EasedRouteTransitionState();
}

class _EasedRouteTransitionState extends State<EasedRouteTransition> {
  late CurvedAnimation _eased = _ease(widget.animation);

  static CurvedAnimation _ease(Animation<double> parent) => CurvedAnimation(
        parent: parent,
        curve: Settings.easeOut,
        reverseCurve: Settings.easeOut.flipped,
      );

  @override
  void didUpdateWidget(EasedRouteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _eased.dispose();
      _eased = _ease(widget.animation);
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = FadeTransition(opacity: _eased, child: widget.child);
    final scaleFrom = widget.scaleFrom;
    if (scaleFrom == null) return fade;
    return ScaleTransition(
      scale: Tween<double>(begin: scaleFrom, end: 1).animate(_eased),
      child: fade,
    );
  }
}
