import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyra/features/live/widgets/self_view_box.dart';

void main() {
  testWidgets('the camera box always says what is going on', (tester) async {
    var retries = 0;
    Future<void> show({Widget? preview, String? error, bool sees = false}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 96,
                height: 132,
                child: SelfViewBox(
                  preview: preview,
                  error: error,
                  seesYou: sees,
                  onRetry: () => retries++,
                ),
              ),
            ),
          ),
        ));
    await show();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await show(error: 'Camera permission is off');
    await tester.tap(find.textContaining('Tap to retry'));
    expect(retries, 1);
    await show(preview: const ColoredBox(color: Colors.black));
    expect(find.text('No face'), findsOneWidget);
    await show(preview: const ColoredBox(color: Colors.black), sees: true);
    expect(find.text('Sees you'), findsOneWidget);
  });

  testWidgets('the camera box survives very large text', (tester) async {
    for (final error in [null, 'Camera is busy or unavailable']) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
          child: Center(
            child: SizedBox(
              width: 96,
              height: 132,
              child: Material(
                child: SelfViewBox(
                  preview: error == null ? const SizedBox() : null,
                  error: error,
                  seesYou: true,
                  onRetry: () {},
                ),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    }
  });
}
