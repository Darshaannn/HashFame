import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ggs_mobile/features/contact/presentation/widgets/contact_request_dialog.dart';

void main() {
  for (final width in [320.0, 360.0, 412.0]) {
    for (final textScale in [1.0, 1.3]) {
      testWidgets(
        'ContactRequestDialog renders without overflow at width=$width textScale=$textScale',
        (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: const Scaffold(
                  body: ContactRequestDialog(
                    isRegistered: true,
                    recipientDisplayName: 'Test Creator',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Brand Collaboration'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
