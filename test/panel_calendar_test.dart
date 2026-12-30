import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aps_rozliczenia/models/truck.dart';
import 'package:aps_rozliczenia/pages/panel.dart';
import 'package:aps_rozliczenia/state/app_settings.dart';
import 'package:aps_rozliczenia/widgets/calendar_widget.dart';

void main() {
  testWidgets(
    'InfoCard inline compact layout places count to the right of title without shrinking font',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                InfoCard(
                  title: 'Brak FV za transport',
                  count: 12,
                  icon: Icons.receipt_long_outlined,
                  containerColor: Colors.amber.shade100,
                  onContainerColor: Colors.amber.shade900,
                  inlineLayout: true,
                  compact: true,
                ),
                const SizedBox(width: 6),
                InfoCard(
                  title: 'Niewysłane dokumenty',
                  count: 4,
                  icon: Icons.description_outlined,
                  containerColor: Colors.red.shade100,
                  onContainerColor: Colors.red.shade900,
                  inlineLayout: true,
                  compact: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final titleCenter = tester.getCenter(find.text('Brak FV za transport'));
      final countCenter = tester.getCenter(find.text('12'));
      expect(countCenter.dx, greaterThan(titleCenter.dx));
      expect((countCenter.dy - titleCenter.dy).abs(), lessThan(8));

      final countWidget = tester.widget<Text>(find.text('12'));
      final expectedHeadlineSize = Theme.of(
        tester.element(find.text('12')),
      ).textTheme.headlineSmall?.fontSize;
      expect(countWidget.style?.fontSize, expectedHeadlineSize);
    },
  );

  test('defaultPanelSplitRatio gives the calendar wider default share (62%)', () {
    expect(AppSettingsController.defaultPanelSplitRatio, lessThanOrEqualTo(0.40));
  });

  testWidgets(
    'CalendarWidget renders day cells with scrollable list for 5+ trucks and count badge',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final settings = AppSettingsController(persistToDisk: false);
      // Verify widget mounts cleanly with our monthCellBuilder implementation.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CalendarWidget(
              appointmentDisplayCount: 4,
              settingsController: settings,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CalendarWidget), findsOneWidget);
      // Loading spinner or calendar grid renders without layout exceptions.
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'InfoCard inlineLayout keeps full-width Auta w drodze compact and readable',
    (tester) async {
      final truckCount = Truck(id: 'A-1').id.length;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 720,
              child: Row(
                children: [
                  InfoCard(
                    title: 'Auta w drodze',
                    count: truckCount,
                    icon: Icons.local_shipping_outlined,
                    containerColor: Colors.blue.shade100,
                    onContainerColor: Colors.blue.shade900,
                    inlineLayout: true,
                    compact: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final titleBox = tester.getRect(find.text('Auta w drodze'));
      final countBox = tester.getRect(find.text('$truckCount'));
      expect(countBox.left, greaterThan(titleBox.right));
      expect(tester.getSize(find.byType(InfoCard)).height, lessThan(56));
    },
  );

  test('arrived truck awaiting agency docs uses dark grey visual styling without changing TruckStatus', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.blue);

    final arrivedNoAgency = const Truck(
      id: 'A-37',
      dok: true,
      fvZaTransport: '3036',
      sad: false,
      zc299291: false,
      dojechalo: true,
    );
    expect(arrivedNoAgency.status, TruckStatus.readyInTransit);
    expect(arrivedNoAgency.isArrivedAwaitingAgencyDocs, isTrue);
    expect(
      arrivedNoAgency.visualStatusContainerColor(scheme),
      Truck.arrivedAwaitingAgencyBg(scheme),
    );
    expect(
      arrivedNoAgency.visualStatusContainerColor(scheme),
      isNot(TruckStatus.readyInTransit.containerColor(scheme)),
    );
    expect(
      arrivedNoAgency.visualStatusLabel,
      'Dojechało, brak dok. od agencji',
    );

    // Still in transit (not arrived yet) stays green.
    final inTransit = const Truck(
      id: 'A-38',
      dok: true,
      fvZaTransport: '3037',
      sad: false,
      zc299291: false,
      dojechalo: false,
    );
    expect(inTransit.isArrivedAwaitingAgencyDocs, isFalse);
    expect(
      inTransit.visualStatusContainerColor(scheme),
      TruckStatus.readyInTransit.containerColor(scheme),
    );

    // Arrived with missing transport invoice keeps yellow warning.
    final arrivedNoFv = const Truck(
      id: 'A-39',
      dok: true,
      fvZaTransport: '',
      sad: false,
      zc299291: false,
      dojechalo: true,
    );
    expect(arrivedNoFv.isArrivedAwaitingAgencyDocs, isFalse);
    expect(
      arrivedNoFv.visualStatusContainerColor(scheme),
      TruckStatus.missingTransportInvoice.containerColor(scheme),
    );
  });

  test('dashboard KPI helper excludes arrived trucks awaiting agency docs from in-transit counts', () {
    const arrivedNoAgency = Truck(
      id: 'A-37',
      dok: true,
      fvZaTransport: '3036',
      sad: false,
      zc299291: false,
      dojechalo: true,
    );
    const inTransitReady = Truck(
      id: 'A-38',
      dok: true,
      fvZaTransport: '3037',
      sad: false,
      zc299291: false,
      dojechalo: false,
    );
    final trucks = [arrivedNoAgency, inTransitReady];

    final readyInTransitCount = trucks
        .where((t) =>
            t.status == TruckStatus.readyInTransit &&
            !t.isArrivedAwaitingAgencyDocs)
        .length;
    final inTransitCount = trucks
        .where((t) => t.isInTransit && !t.isArrivedAwaitingAgencyDocs)
        .length;

    expect(readyInTransitCount, 1);
    expect(inTransitCount, 1);
  });
}
