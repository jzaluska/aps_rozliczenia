import 'package:aps_rozliczenia/widgets/smooth_scroll_behavior.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> sendMouseWheel(
    WidgetTester tester,
    Offset position,
    Offset scrollDelta, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final pointer = TestPointer(1, kind);
    await tester.sendEventToBinding(pointer.hover(position));
    await tester.sendEventToBinding(pointer.scroll(scrollDelta));
  }

  group('AppScrollBehavior smooth mouse-wheel scrolling', () {
    testWidgets('interpolates mouse-wheel scroll smoothly across frames instead of jumping', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: 80,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('Pozycja $index'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, 0.0);

      // Single mouse-wheel notch (+120px)
      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 120));

      // Immediately after dispatch (before any animation frames), viewport has NOT jumped.
      expect(controller.offset, 0.0);

      // After 1 frame (16ms), it should have moved partway smoothly (not jumped straight to 120).
      await tester.pump(const Duration(milliseconds: 16));
      final afterOneFrame = controller.offset;
      expect(afterOneFrame, greaterThan(5.0));
      expect(afterOneFrame, lessThan(80.0));

      // After another frame, it progresses further smoothly.
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, greaterThan(afterOneFrame));
      expect(controller.offset, lessThan(115.0));

      // Settles cleanly at the exact target with no leaked tickers.
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(120.0, 0.6));
    });

    testWidgets('accumulates rapid consecutive mouse-wheel ticks into one continuous glide', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: 80,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('Wiersz $index'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 3 rapid wheel notches 16ms apart -> total target 300px
      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 16));
      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 16));
      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 16));

      // Mid-glide should still be well below 300, then settle at 300
      expect(controller.offset, greaterThan(20.0));
      expect(controller.offset, lessThan(260.0));

      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(300.0, 0.6));
    });

    testWidgets('preserves nested scrollable priority and boundary bubbling', (tester) async {
      final outerController = ScrollController();
      final innerController = ScrollController();
      addTearDown(outerController.dispose);
      addTearDown(innerController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: ListView(
              controller: outerController,
              children: [
                SizedBox(
                  height: 200,
                  child: ListView.builder(
                    controller: innerController,
                    itemCount: 8,
                    itemExtent: 50, // total 400 -> maxScrollExtent = 200
                    itemBuilder: (_, index) => Text('Inner $index'),
                  ),
                ),
                const SizedBox(height: 1500),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wheel over inner list scrolls ONLY inner smoothly
      await sendMouseWheel(tester, const Offset(100, 100), const Offset(0, 250));
      await tester.pumpAndSettle();
      expect(innerController.offset, closeTo(200.0, 0.6));
      expect(outerController.offset, 0.0);

      // Now that inner is at its bottom boundary, next wheel bubbles to outer smoothly
      await sendMouseWheel(tester, const Offset(100, 100), const Offset(0, 120));
      await tester.pump(const Duration(milliseconds: 16));
      expect(outerController.offset, greaterThan(5.0));
      expect(outerController.offset, lessThan(80.0));

      await tester.pumpAndSettle();
      expect(outerController.offset, closeTo(120.0, 0.6));
    });

    testWidgets('leaves trackpad scrolling native and stops smoothing on pointer down', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              itemCount: 80,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('Item $index'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Trackpad scroll applies immediately without mouse-wheel interception
      await sendMouseWheel(
        tester,
        const Offset(200, 200),
        const Offset(0, 80),
        kind: PointerDeviceKind.trackpad,
      );
      expect(controller.offset, closeTo(80.0, 0.1));

      // Mouse-wheel scroll starts gliding, then pointer down cancels momentum immediately
      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 300));
      await tester.pump(const Duration(milliseconds: 16));
      final midOffset = controller.offset;
      expect(midOffset, greaterThan(85.0));
      expect(midOffset, lessThan(250.0));

      await tester.tapAt(const Offset(200, 200));
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(midOffset, 1.0));
    });

    testWidgets('respects MediaQuery disableAnimations accessibility setting', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            scrollBehavior: const AppScrollBehavior(),
            home: Scaffold(
              body: ListView.builder(
                controller: controller,
                itemCount: 80,
                itemExtent: 50,
                itemBuilder: (_, index) => Text('Item $index'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await sendMouseWheel(tester, const Offset(200, 200), const Offset(0, 120));
      // Instant scroll when animations are disabled
      expect(controller.offset, closeTo(120.0, 0.1));
    });
  });
}
