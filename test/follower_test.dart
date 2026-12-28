import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/follower.dart';

void main() {
  late bool off;
  late int asked;
  Completer<void>? answer;
  late Follower follower;

  setUp(() {
    off = false;
    asked = 0;
    answer = null;
    follower = Follower(
      isOff: () => off,
      replan: () async {
        asked++;
        await answer?.future;
      },
    );
  });

  void tests(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        follower.stop();
      });

  tests('a new way is found once it is sure that he left', (tester) async {
    follower.check();
    await tester.pump(const Duration(minutes: 1));
    expect(asked, 0);
    off = true;
    follower.check();
    await tester.pump(const Duration(seconds: 2));
    follower.check();
    expect(asked, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(asked, 1);
  });

  tests('one who comes back at once keeps his way', (tester) async {
    off = true;
    follower.check();
    await tester.pump(const Duration(seconds: 2));
    off = false;
    follower.check();
    off = true;
    await tester.pump(const Duration(seconds: 2));
    expect(asked, 0);
    follower.check();
    off = false;
    await tester.pump(const Duration(seconds: 5));
    expect(asked, 0, reason: 'he was back when the time was over');
  });

  tests('the server gets a rest, then he is looked after again', (
    tester,
  ) async {
    off = true;
    answer = Completer();
    follower.check();
    await tester.pump(const Duration(seconds: 3));
    follower.check();
    await tester.pump(const Duration(minutes: 5));
    expect(asked, 1, reason: 'still waiting for the answer');
    answer!.complete();
    answer = null;
    await tester.pump(const Duration(seconds: 29));
    follower.check();
    await tester.pump(const Duration(seconds: 3));
    expect(asked, 1);
    // No new position is needed: he may stand still.
    await tester.pump(const Duration(seconds: 3));
    expect(asked, 2);
  });

  tests('stopped, it asks for nothing and starts anew', (tester) async {
    off = true;
    follower
      ..check()
      ..stop();
    await tester.pump(const Duration(minutes: 1));
    expect(asked, 0);
    answer = Completer();
    follower.check();
    await tester.pump(const Duration(seconds: 3));
    follower.stop();
    answer!.complete();
    await tester.pump(const Duration(minutes: 1));
    expect(asked, 1);
    follower.check();
    await tester.pump(const Duration(seconds: 3));
    expect(asked, 2);
  });
}
