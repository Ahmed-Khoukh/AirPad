import 'package:air_pad/services/connection_service.dart';
import 'package:air_pad/widgets/touchpad_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingConnectionService extends ConnectionService {
  _RecordingConnectionService() : super.forTesting();

  final List<Offset> moves = [];
  final List<bool> clicks = [];
  final List<Offset> scrolls = [];
  final List<bool> drags = [];
  final List<String> gestures = [];
  int middleClicks = 0;

  @override
  bool get hapticsEnabled => false;

  @override
  void sendMove(double dx, double dy) => moves.add(Offset(dx, dy));

  @override
  void sendClick({required bool left}) => clicks.add(left);

  @override
  void sendMiddleClick() => middleClicks++;

  @override
  void sendScroll(double dx, double dy) => scrolls.add(Offset(dx, dy));

  @override
  void sendDrag({required bool start}) => drags.add(start);

  @override
  void sendGesture(String gesture) => gestures.add(gesture);
}

void main() {
  Widget wrapCanvas(_RecordingConnectionService service) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 400,
          child: TouchpadCanvas(connectionService: service),
        ),
      ),
    );
  }

  testWidgets('single-finger tap sends left click', (tester) async {
    final service = _RecordingConnectionService();
    await tester.pumpWidget(wrapCanvas(service));

    final g = await tester.startGesture(const Offset(200, 200), pointer: 1);
    await g.up();
    await tester.pump();

    expect(service.clicks, [true]);
    expect(service.moves, isEmpty);
    service.dispose();
  });

  testWidgets('two-finger scroll then lifting one finger does not move or click',
      (tester) async {
    final service = _RecordingConnectionService();
    await tester.pumpWidget(wrapCanvas(service));

    final g1 = await tester.startGesture(const Offset(180, 200), pointer: 1);
    final g2 = await tester.startGesture(const Offset(220, 200), pointer: 2);

    // Scroll vertically past deadzone
    await g1.moveBy(const Offset(0, 10));
    await g2.moveBy(const Offset(0, 10));
    await g1.moveBy(const Offset(0, 15));
    await g2.moveBy(const Offset(0, 15));

    // Lift finger 1 while finger 2 remains and moves slightly
    await g1.up();
    await g2.moveBy(const Offset(12, 0));
    await g2.up();
    await tester.pump();

    expect(service.scrolls, isNotEmpty);
    expect(service.moves, isEmpty);
    expect(service.clicks, isEmpty);
    service.dispose();
  });

  testWidgets('hold-to-drag followed by cancel releases drag without tap click',
      (tester) async {
    final service = _RecordingConnectionService();
    await tester.pumpWidget(wrapCanvas(service));

    final g = await tester.startGesture(const Offset(200, 200), pointer: 1);
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.drags, [true]);

    await g.moveBy(const Offset(20, 10));
    await g.cancel();
    await tester.pump();

    expect(service.drags, [true, false]);
    expect(service.clicks, isEmpty);
    service.dispose();
  });

  testWidgets('three-finger tap sends middle click', (tester) async {
    final service = _RecordingConnectionService();
    await tester.pumpWidget(wrapCanvas(service));

    final g1 = await tester.startGesture(const Offset(160, 200), pointer: 1);
    final g2 = await tester.startGesture(const Offset(200, 200), pointer: 2);
    final g3 = await tester.startGesture(const Offset(240, 200), pointer: 3);
    await g1.up();
    await g2.up();
    await g3.up();
    await tester.pump();

    expect(service.middleClicks, 1);
    expect(service.clicks, isEmpty);
    expect(service.gestures, isEmpty);
    service.dispose();
  });

  testWidgets('three-finger swipe up sends task_view gesture', (tester) async {
    final service = _RecordingConnectionService();
    await tester.pumpWidget(wrapCanvas(service));

    final g1 = await tester.startGesture(const Offset(160, 220), pointer: 1);
    final g2 = await tester.startGesture(const Offset(200, 220), pointer: 2);
    final g3 = await tester.startGesture(const Offset(240, 220), pointer: 3);

    await g1.moveBy(const Offset(0, -60));
    await g2.moveBy(const Offset(0, -60));
    await g3.moveBy(const Offset(0, -60));
    await g1.up();
    await g2.up();
    await g3.up();
    await tester.pump();

    expect(service.gestures, ['task_view']);
    expect(service.middleClicks, 0);
    service.dispose();
  });
}
