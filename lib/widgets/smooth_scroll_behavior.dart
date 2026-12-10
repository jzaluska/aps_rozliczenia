import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Application-wide [ScrollBehavior] that upgrades choppy desktop mouse-wheel
/// jumps into frame-rate-independent smooth scrolling across every scrollable
/// widget (lists, tables, dialogs, dropdowns) while preserving native trackpad,
/// touch, keyboard, and scrollbar-drag interactions.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior({
    this.smoothnessSpeed = defaultSmoothnessSpeed,
  });

  /// Exponential decay rate (1/s) controlling smooth-scroll responsiveness.
  /// Higher values settle faster; 15.0 gives crisp ~220ms easing at any refresh rate.
  static const double defaultSmoothnessSpeed = 15.0;

  final double smoothnessSpeed;

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final indicator = super.buildOverscrollIndicator(context, child, details);
    return _SmoothMouseWheelScope(
      details: details,
      smoothnessSpeed: smoothnessSpeed,
      child: indicator,
    );
  }
}

class _SmoothMouseWheelScope extends StatefulWidget {
  const _SmoothMouseWheelScope({
    required this.details,
    required this.smoothnessSpeed,
    required this.child,
  });

  final ScrollableDetails details;
  final double smoothnessSpeed;
  final Widget child;

  @override
  State<_SmoothMouseWheelScope> createState() => _SmoothMouseWheelScopeState();
}

class _SmoothMouseWheelScopeState extends State<_SmoothMouseWheelScope>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration? _lastTickElapsed;
  ScrollPosition? _activePosition;
  double _targetPixels = 0.0;
  double _lastDrivenPixels = 0.0;
  bool _isSelfDriving = false;
  bool _isRevertingJump = false;

  // Ephemeral capture state valid only during one synchronous PointerScrollEvent dispatch.
  bool _mouseWheelPending = false;
  double _pendingRawWheelDelta = 0.0;
  double _preWheelPixels = 0.0;
  double _capturedJumpDelta = 0.0;
  ScrollPosition? _capturedPosition;

  @override
  void dispose() {
    _stopSmoothing();
    _ticker?.dispose();
    super.dispose();
  }

  double _computeRawWheelDelta(PointerScrollEvent event) {
    final flipAxes = HardwareKeyboard.instance.isShiftPressed &&
        event.kind == PointerDeviceKind.mouse;
    final axis = flipAxes
        ? flipAxis(axisDirectionToAxis(widget.details.direction))
        : axisDirectionToAxis(widget.details.direction);
    final raw = axis == Axis.horizontal
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    return axisDirectionIsReversed(widget.details.direction) ? -raw : raw;
  }

  void _clearPendingWheel() {
    _mouseWheelPending = false;
    _capturedPosition = null;
    _capturedJumpDelta = 0.0;
    _pendingRawWheelDelta = 0.0;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollInertiaCancelEvent) {
      _stopSmoothing();
      return;
    }

    if (event is! PointerScrollEvent || event.kind != PointerDeviceKind.mouse) {
      return;
    }

    // Respect OS/accessibility reduced-motion preference.
    if (MediaQuery.disableAnimationsOf(context)) {
      _stopSmoothing();
      return;
    }

    final rawDelta = _computeRawWheelDelta(event);
    if (rawDelta == 0.0) return;

    // Handle reverse wheel tick while actively gliding away from an edge before
    // the first frame has moved off the boundary.
    if (_ticker?.isActive == true && _activePosition != null) {
      final pos = _activePosition!;
      if (_isPositionValid(pos)) {
        final atMinReversing =
            pos.pixels <= pos.minScrollExtent && rawDelta < 0;
        final atMaxReversing =
            pos.pixels >= pos.maxScrollExtent && rawDelta > 0;
        if (atMinReversing || atMaxReversing) {
          _targetPixels = (_targetPixels + rawDelta)
              .clamp(pos.minScrollExtent, pos.maxScrollExtent);
          return;
        }
      }
    }

    _mouseWheelPending = true;
    _pendingRawWheelDelta = rawDelta;
    _capturedJumpDelta = 0.0;
    _capturedPosition = null;
    scheduleMicrotask(_clearPendingWheel);
  }

  void _onPointerDown(PointerDownEvent _) {
    // Immediately yield control when the user clicks or grabs a scrollbar.
    _stopSmoothing();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;

    if (_isRevertingJump) {
      // Absorb internal revert notifications so scrollbars only see smooth frames.
      return true;
    }

    if (_isSelfDriving) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _stopSmoothing();
        return false;
      }
      if (_mouseWheelPending) {
        // Absorb the un-smoothed initial jump start so scrollbars do not jitter.
        return true;
      }
      return false;
    }

    if (notification is ScrollUpdateNotification &&
        _mouseWheelPending &&
        notification.dragDetails == null) {
      final delta = notification.scrollDelta;
      final ctx = notification.context;
      final pos = ctx != null ? Scrollable.maybeOf(ctx)?.position : null;
      if (delta != null && delta != 0.0 && pos != null && pos.hasPixels) {
        _capturedPosition = pos;
        _capturedJumpDelta = delta;
        _preWheelPixels = pos.pixels - delta;
        return true;
      }
      return false;
    }

    if (notification is ScrollEndNotification &&
        _mouseWheelPending &&
        _capturedPosition != null) {
      final pos = _capturedPosition!;
      final preJump = _preWheelPixels;
      final jumpedDelta = _capturedJumpDelta;
      final rawDelta = _pendingRawWheelDelta;
      _clearPendingWheel();

      if (!_isPositionValid(pos)) return false;

      // Synchronously revert Scrollable's instant jump before drawFrame() runs
      // so the viewport never paints the jumped frame.
      _isRevertingJump = true;
      try {
        pos.jumpTo(preJump);
      } finally {
        _isRevertingJump = false;
      }

      final sameDirectionAsRaw =
          (rawDelta > 0 && jumpedDelta > 0) || (rawDelta < 0 && jumpedDelta < 0);
      final effectiveDelta =
          sameDirectionAsRaw && rawDelta.abs() > jumpedDelta.abs()
              ? rawDelta
              : jumpedDelta;

      final continuing = _ticker?.isActive == true &&
          _activePosition == pos &&
          (pos.pixels - _lastDrivenPixels).abs() <= 1.5;

      final base = continuing ? _targetPixels : preJump;
      _activePosition = pos;
      _targetPixels = (base + effectiveDelta)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
      _lastDrivenPixels = pos.pixels;
      _startTicker();

      return true;
    }

    return false;
  }

  bool _isPositionValid(ScrollPosition pos) {
    if (!pos.hasPixels || !pos.hasContentDimensions || !pos.hasViewportDimension) {
      return false;
    }
    final controller = widget.details.controller;
    if (controller != null && !controller.positions.contains(pos)) {
      return false;
    }
    return true;
  }

  void _startTicker() {
    _ticker ??= createTicker(_onTick);
    if (!_ticker!.isActive) {
      _lastTickElapsed = null;
      _ticker!.start();
    }
  }

  void _stopSmoothing() {
    _ticker?.stop();
    _lastTickElapsed = null;
    _activePosition = null;
  }

  void _onTick(Duration elapsed) {
    final pos = _activePosition;
    if (!mounted || pos == null || !_isPositionValid(pos)) {
      _stopSmoothing();
      return;
    }

    // Abort smoothing immediately if another source (keyboard, scrollbar, code)
    // moved the scroll position externally.
    if ((pos.pixels - _lastDrivenPixels).abs() > 1.5) {
      _stopSmoothing();
      return;
    }

    final minExtent = pos.minScrollExtent;
    final maxExtent = pos.maxScrollExtent;
    _targetPixels = _targetPixels.clamp(minExtent, maxExtent);

    final double dt;
    if (_lastTickElapsed == null) {
      dt = 1.0 / 60.0;
    } else {
      final elapsedSec =
          (elapsed - _lastTickElapsed!).inMicroseconds / 1000000.0;
      dt = elapsedSec.clamp(1.0 / 240.0, 1.0 / 20.0);
    }
    _lastTickElapsed = elapsed;

    final current = pos.pixels;
    final remaining = _targetPixels - current;

    final bool done;
    final double next;
    if (remaining.abs() <= 0.5) {
      next = _targetPixels;
      done = true;
    } else {
      final alpha = 1.0 - math.exp(-widget.smoothnessSpeed * dt);
      final candidate = current + remaining * alpha;
      if ((_targetPixels - candidate).abs() <= 0.5) {
        next = _targetPixels;
        done = true;
      } else {
        next = candidate;
        done = false;
      }
    }

    final clampedNext = next.clamp(minExtent, maxExtent);

    _isSelfDriving = true;
    try {
      pos.jumpTo(clampedNext);
      _lastDrivenPixels = pos.pixels;
    } finally {
      _isSelfDriving = false;
    }

    if (done || (pos.pixels - _targetPixels).abs() <= 0.5) {
      _stopSmoothing();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _onPointerSignal,
      onPointerDown: _onPointerDown,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: widget.child,
      ),
    );
  }
}
