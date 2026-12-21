// Pango addition — Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pango/widgets/right_click_detector.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

class ContextMenuRegion extends StatefulWidget {
  const ContextMenuRegion({
    super.key,
    required this.items,
    required this.child,
    this.controller,
  });

  final List<Widget> items;
  final Widget child;
  final ShadContextMenuController? controller;

  @override
  State<ContextMenuRegion> createState() => _ContextMenuRegionState();

  static void closeOpen() {
    _ContextMenuRegionState._closes += 1;
    _ContextMenuRegionState._open?.hide();
  }
}

class _ContextMenuRegionState extends State<ContextMenuRegion> {
  static ShadContextMenuController? _open;
  static var _closes = 0;

  final _ownController = ShadContextMenuController();
  final _idle = ShadContextMenuController();
  final _pointerLayer = OverlayPortalController();
  Offset? _pointer;
  Offset? _longPressAt;
  final _browserMenuWasOff = kIsWeb && !BrowserContextMenu.enabled;
  bool _browserMenuOff = false;

  Future<void> _offerBrowserMenu() async {
    if (!_browserMenuOff) return;
    _browserMenuOff = false;
    await BrowserContextMenu.enableContextMenu();
  }

  ShadContextMenuController get _controller =>
      widget.controller ?? _ownController;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onOpenChanged);
  }

  @override
  void didUpdateWidget(covariant ContextMenuRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.controller ?? _ownController;
    if (identical(previous, _controller)) return;
    previous.removeListener(_onOpenChanged);
    if (identical(_open, previous)) _open = null;
    _controller.addListener(_onOpenChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onOpenChanged);
    if (identical(_open, _controller)) _open = null;
    _ownController.dispose();
    _idle.dispose();
    _offerBrowserMenu();
    super.dispose();
  }

  void _onOpenChanged() {
    if (_controller.isOpen) {
      _closeOtherMenu();
      _open = _controller;
      return;
    }
    if (identical(_open, _controller)) _open = null;
    if (_pointer != null) {
      setState(() => _pointer = null);
      _pointerLayer.hide();
    }
  }

  void _closeOtherMenu() {
    if (!identical(_open, _controller)) _open?.hide();
  }

  void _openAt(Offset pointer) {
    _controller.hide();
    setState(() => _pointer = pointer);
    _pointerLayer.show();
    final closes = _closes;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pointer != pointer) return;
      if (closes == _closes) {
        _controller.show();
      } else {
        _pointerLayer.hide();
        setState(() => _pointer = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pointer = _pointer;
    final longPress = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final onButtonUp = defaultTargetPlatform == TargetPlatform.windows;

    return Listener(
      onPointerDown: (_) => _closeOtherMenu(),
      child: OverlayPortal(
        controller: _pointerLayer,
        overlayChildBuilder: (_) => Positioned.fill(
          child: ContextMenuAtPoint(
            controller: pointer == null ? _idle : _controller,
            position: pointer ?? Offset.zero,
            items: widget.items,
          ),
        ),
        child: ShadContextMenu(
          controller: pointer == null ? _controller : _idle,
          items: widget.items,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _controller.hide(),
            onLongPressStart: longPress
                ? (details) => _longPressAt = details.globalPosition
                : null,
            onLongPress: longPress ? () => _openAt(_longPressAt!) : null,
            child: RightClickDetector(
              behavior: HitTestBehavior.opaque,
              onDown: (details) async {
                if (kIsWeb && !_browserMenuWasOff) {
                  _browserMenuOff = true;
                  await BrowserContextMenu.disableContextMenu();
                }
                if (!onButtonUp) _openAt(details.globalPosition);
              },
              onUp: (details) async {
                if (onButtonUp) _openAt(details.globalPosition);
                await Future<void>.delayed(Duration.zero);
                await _offerBrowserMenu();
              },
              onCancel: _offerBrowserMenu,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class ContextMenuAtPoint extends StatelessWidget {
  const ContextMenuAtPoint({
    super.key,
    required this.controller,
    required this.position,
    required this.items,
  });

  final ShadContextMenuController controller;
  final Offset position;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    return ShadContextMenu(
      controller: controller,
      anchor: ShadAnchorAuto(
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomRight,
        offset: overlay.globalToLocal(position),
      ),
      items: items,
      child: const SizedBox.expand(),
    );
  }
}
