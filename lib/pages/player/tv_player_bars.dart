import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';

/// Navigate the player's own buttons. The first tap takes effect immediately,
/// even when the panel has to be mounted before its buttons can take focus.
class TvPlayerBars {
  TvPlayerBars({required this.player, required this.show, required this.hide});

  final FocusNode player;
  final VoidCallback show;
  final VoidCallback hide;
  final skip = FocusNode(debugLabel: 'Skip intro');
  final danmaku = FocusNode(debugLabel: 'Toggle comments');
  final _top = FocusNode(canRequestFocus: false);
  final _bottom = FocusNode(canRequestFocus: false);
  Timer? _window;
  LogicalKeyboardKey? _first;
  FocusNode? _pending;

  Widget row({required bool top, required Widget child}) => Focus(
    focusNode: top ? _top : _bottom,
    onFocusChange: (focused) {
      if (focused) show();
    },
    child: TvMenuRegion(child: child),
  );

  FocusNode? get _active {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.skipTraversal) return null;
    for (final row in [_top, _bottom]) {
      // A menu's overlay has its own scope and handles its own arrow keys.
      if (row.hasFocus && row.enclosingScope == focus.enclosingScope) {
        return row;
      }
    }
    return null;
  }

  bool get browsing => _active != null || _pending != null;

  void _cancelDouble() {
    _window?.cancel();
    _first = null;
  }

  void reset() {
    _cancelDouble();
    _pending = null;
    if (_active != null) player.requestFocus();
  }

  void dismiss() {
    reset();
    hide();
  }

  List<FocusNode> _buttons(FocusNode row) =>
      row.traversalDescendants
          .where(
            (n) =>
                n.enclosingScope == row.enclosingScope &&
                n.context?.mounted == true,
          )
          .toList()
        ..sort((a, b) => a.rect.left.compareTo(b.rect.left));

  void _enter(FocusNode row) {
    show();
    final entry = row == _top ? skip : danmaku;
    _pending = row;
    void focus() {
      if (_pending != row) return;
      _pending = null;
      if (!player.hasFocus) return;
      if (entry.context != null && entry.canRequestFocus) {
        entry.requestFocus();
      } else {
        _buttons(row).firstOrNull?.requestFocus();
      }
    }

    if (entry.context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => focus());
    } else {
      focus();
    }
  }

  bool handle(KeyEvent event, void Function(String) invoke) {
    if (event is KeyUpEvent) return false;
    final row = _active;
    if (!player.hasPrimaryFocus && row == null) {
      _cancelDouble();
      return false;
    }
    final key = event.logicalKey;
    final up = key == LogicalKeyboardKey.arrowUp;
    if (up || key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) {
        if (_first == key) {
          dismiss();
          invoke(up ? 'episodes' : 'controls');
        } else {
          _cancelDouble();
          _first = key;
          _window = Timer(const Duration(milliseconds: 450), _cancelDouble);
          final target = up ? _top : _bottom;
          if (row != target) {
            _enter(target);
          } else {
            show();
          }
        }
      }
      return true;
    }
    _cancelDouble();
    if (!browsing) return false;
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.gameButtonB) {
      if (event is KeyDownEvent) dismiss();
      return true;
    }
    if (key == LogicalKeyboardKey.contextMenu) {
      if (event is KeyDownEvent) {
        dismiss();
        invoke('controls');
      }
      return true;
    }
    show();
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      if (row != null) {
        final buttons = _buttons(row);
        final index = buttons.indexOf(FocusManager.instance.primaryFocus!);
        final next = index + (key == LogicalKeyboardKey.arrowLeft ? -1 : 1);
        if (index >= 0 && next >= 0 && next < buttons.length) {
          buttons[next].requestFocus();
        }
      }
      return true;
    }
    // Let Material activate the focused button, never the underlying video.
    return row == null ||
        (event is KeyRepeatEvent &&
            (key == LogicalKeyboardKey.select ||
                key == LogicalKeyboardKey.enter));
  }

  void dispose() {
    _pending = null;
    _cancelDouble();
    for (final node in [_top, _bottom, skip, danmaku]) {
      node.dispose();
    }
  }
}
