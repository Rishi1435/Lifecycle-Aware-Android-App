import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lifecycle/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Test state retention after simulated device rotation', (WidgetTester tester) async {
    // Start the application
    app.main();
    await Future.delayed(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    // 1. Locate the text field and enter text
    final textInputFinder = find.byKey(const Key('form-text-input'));
    expect(textInputFinder, findsOneWidget);
    await tester.enterText(textInputFinder, 'Rotation Test String');
    await tester.pumpAndSettle();

    // 2. Locate the timeline list view and verify it exists
    final scrollFinder = find.byKey(const Key('scrollable-list'));
    expect(scrollFinder, findsOneWidget);

    // 3. Simulate configuration change: Rotate screen to landscape
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpAndSettle();

    // 4. Verify text input value is retained after rotation
    final TextField textWidget = tester.widget(textInputFinder);
    expect(textWidget.controller?.text, 'Rotation Test String');

    // Restore original window sizes
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await tester.pumpAndSettle();
  });
}
