import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_onlinecer/shared/widgets/ops_widgets.dart';

/// D28: the "Total wire used (m)" field must be typeable (Haider
/// 2026-12-03), not − / + only. The − / + buttons keep stepping from the
/// typed value.
void main() {
  group('WireStepper (D28)', () {
    late TextEditingController controller;

    setUp(() => controller = TextEditingController());
    tearDown(() => controller.dispose());

    /// Steps exactly like `CompleteInstallationFormState._stepWire`:
    /// step 1, floor at empty (never negative).
    String step(String text, num delta) {
      final current = num.tryParse(text.trim()) ?? 0;
      final next = current + delta;
      if (next <= 0) return '';
      final raw = next.toString();
      if (!raw.contains('.')) return raw;
      return raw
          .replaceAll(RegExp(r'0+$'), '')
          .replaceAll(RegExp(r'\.$'), '');
    }

    Future<void> pumpStepper(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WireStepper(
              controller: controller,
              unit: 'meters',
              onDecrement: () => controller.text = step(controller.text, -1),
              onIncrement: () => controller.text = step(controller.text, 1),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('typing a decimal value keeps it in the field',
        (tester) async {
      await pumpStepper(tester);
      await tester.enterText(find.byType(TextField), '25.5');
      await tester.pump();
      expect(controller.text, '25.5');
      // What the submit path reads from the same controller:
      expect(num.tryParse(controller.text.trim()), 25.5);
    });

    testWidgets('− / + step from the typed value', (tester) async {
      await pumpStepper(tester);
      await tester.enterText(find.byType(TextField), '25.5');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(controller.text, '26.5');
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(controller.text, '25.5');
      // Floor: stepping below zero empties the field, never negative.
      await tester.enterText(find.byType(TextField), '0.5');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(controller.text, '');
    });

    testWidgets('letters and a second decimal point are rejected',
        (tester) async {
      await pumpStepper(tester);
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.pump();
      expect(controller.text, '');
      await tester.enterText(find.byType(TextField), '25.5');
      await tester.pump();
      await tester.enterText(find.byType(TextField), '25.5.5');
      await tester.pump();
      // The rejected edit keeps the previous value (the field is not wiped).
      expect(controller.text, '25.5');
      // A rejected edit degrades safely: submit still reads 25.5.
      expect(num.tryParse(controller.text.trim()), 25.5);
    });

    testWidgets('empty field shows the 0 hint', (tester) async {
      await pumpStepper(tester);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('METERS'), findsOneWidget);
    });
  });
}
