import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keep Material's directional traversal and ActivateIntent, including inside
/// dialogs. Track focus above every route, including player overlays.
class TvNavigation extends StatefulWidget {
  const TvNavigation({super.key, required this.child});

  final Widget child;

  @override
  State<TvNavigation> createState() => _TvNavigationState();
}

class _TvNavigationState extends State<TvNavigation> {
  final _bounds = ValueNotifier<Rect?>(null);
  final _manager = FocusManager.instance;
  late final FocusHighlightStrategy _oldStrategy;

  @override
  void initState() {
    super.initState();
    _oldStrategy = _manager.highlightStrategy;
    _manager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    _manager.addEarlyKeyEventHandler(_handleKey);
    _manager.addListener(_focusChanged);
    WidgetsBinding.instance.addPostFrameCallback(_trackFocus);
  }

  @override
  void dispose() {
    _manager.removeListener(_focusChanged);
    _manager.removeEarlyKeyEventHandler(_handleKey);
    _manager.highlightStrategy = _oldStrategy;
    _bounds.dispose();
    super.dispose();
  }

  void _focusChanged() {
    // An unstyled Focus may change without any other widget needing a frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _enterScope(FocusScopeNode scope) {
    if (scope == _manager.rootScope ||
        scope.context == null ||
        scope.focusedChild != null ||
        scope.traversalDescendants.isEmpty) {
      return false;
    }
    return scope.nextFocus();
  }

  KeyEventResult _handleKey(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final focus = _manager.primaryFocus;
    if (focus is FocusScopeNode &&
        (key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.gameButtonA) &&
        _enterScope(focus)) {
      // Never activate a newly focused button with the same key press.
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.select &&
        key != LogicalKeyboardKey.gameButtonA) {
      return KeyEventResult.ignored;
    }
    final target = focus?.context;
    if (focus == null || target == null) return KeyEventResult.ignored;
    final editor =
        target is StatefulElement && target.state is EditableTextState
        ? target.state as EditableTextState
        : target.findAncestorStateOfType<EditableTextState>();
    final field = editor?.widget;
    if (field == null ||
        field.maxLines != 1 ||
        !field.controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      // Dismissing the soft keyboard with Back can leave the field focused.
      if (event is KeyDownEvent) editor?.requestKeyboard();
      return KeyEventResult.handled;
    }
    // Leave left/right to the caret, and up/down to the IME while composing.
    final moved = focus.focusInDirection(
      key == LogicalKeyboardKey.arrowUp
          ? TraversalDirection.up
          : TraversalDirection.down,
    );
    return moved ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _trackFocus(Duration _) {
    if (!mounted) return;
    // Follow route transitions, scrolling and async layout changes. Registering
    // a post-frame callback does not request frames while the screen is idle.
    WidgetsBinding.instance.addPostFrameCallback(_trackFocus);
    final focus = _manager.primaryFocus;
    if (focus is FocusScopeNode) {
      _bounds.value = null;
      _enterScope(focus);
      return;
    }
    final box = focus?.context?.findRenderObject();
    final root = context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        root is! RenderBox ||
        !root.hasSize ||
        (box.size.width >= root.size.width * 0.95 &&
            box.size.height >= root.size.height * 0.90)) {
      _bounds.value = null;
      return;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
    final visible = rect
        .inflate(3)
        .intersect((Offset.zero & root.size).deflate(2));
    _bounds.value = visible.isFinite && !visible.isEmpty ? visible : null;
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      ValueListenableBuilder<Rect?>(
        valueListenable: _bounds,
        builder: (_, rect, _) => rect == null
            ? const SizedBox.shrink()
            : Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const ValueKey('tv-focus-ring'),
                    painter: const _FocusHighlight(),
                  ),
                ),
              ),
      ),
    ],
  );
}

/// A circular highlight for icons, a capsule for short buttons and softer
/// corners for cards. Keep the glow outside so text and artwork stay clear.
class _FocusHighlight extends CustomPainter {
  const _FocusHighlight();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 4) return;
    final bounds = (Offset.zero & size).deflate(1.2);
    final compact = size.height <= 64 && size.width < 3 * size.height;
    final shape = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(compact ? bounds.shortestSide / 2 : 16),
    );
    final stroke = Paint()..style = PaintingStyle.stroke;
    canvas.drawRRect(
      shape,
      stroke
        ..color = const Color(0x8809224B)
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawRRect(
      shape,
      stroke
        ..maskFilter = null
        ..strokeWidth = 2.4
        ..color = Colors.white
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF79E4FF), Color(0xFF81BBFF), Color(0xFFC0ADFF)],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_FocusHighlight oldDelegate) => false;
}
