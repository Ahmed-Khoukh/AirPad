import 'package:air_pad/services/connection_service.dart';
import 'package:air_pad/widgets/latency_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('LatencyBadge renders initial 0 ms and updates when ping changes',
      (WidgetTester tester) async {
    final service = ConnectionService.forTesting();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LatencyBadge(connectionService: service),
        ),
      ),
    );

    expect(find.text('0 ms'), findsOneWidget);

    service.setPingForTesting(28);
    await tester.pump();

    expect(find.text('28 ms'), findsOneWidget);

    service.setPingForTesting(60);
    await tester.pump();

    expect(find.text('60 ms'), findsOneWidget);

    service.dispose();
  });
}
