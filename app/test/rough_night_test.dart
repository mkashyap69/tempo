import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/coach_service.dart' show dayOf;
import 'package:tempo/src/core/rough_night.dart';
import 'package:tempo/src/core/today.dart';
import 'package:tempo/src/screens/rough_night.dart';

import 'support/harness.dart';
import 'support/seed.dart' show loadFonts;

/// 0.17.0: the rough-night plan on Today.
void main() {
  setUpAll(loadFonts);
  final today = dayOf(DateTime.now());

  Future<TempoDb> db({required double slept}) async {
    final d = TempoDb(NativeDatabase.memory());
    for (var i = 20; i >= 0; i--) {
      final day = today.subtract(Duration(days: i));
      final start = day.subtract(const Duration(minutes: 60)); // 23:00
      final h = i == 0 ? slept : 7.5;
      await d.upsertScore(
        DailyScoresCompanion.insert(
          date: dateKey(day),
          strain: 8,
          trimp: 60,
          hrMax: 190,
          calibrating: false,
          algoVersion: 13,
          recovery: const Value(60),
          sleepStart: Value(toTs(start)),
          sleepEnd: Value(
            toTs(start.add(Duration(minutes: (h * 60).round() + 20))),
          ),
          sleptHours: Value(h),
          needHours: const Value(7.5),
        ),
      );
    }
    return d;
  }

  test('only after a rough night', () async {
    final ok = await db(slept: 7.4);
    addTearDown(ok.close);
    final t = await loadToday(ok);
    expect(roughNightFor(t), isFalse);
    expect(napAtFor(t), isNull);

    final rough = await db(slept: 5);
    addTearDown(rough.close);
    final r = await loadToday(rough);
    expect(roughNightFor(r), isTrue);
    expect(roughPlanFor(r), hasLength(5));
    expect(napAtFor(r)!.hour, inInclusiveRange(12, 14));
  });

  testWidgets('the card ticks a step', (t) async {
    final d = await t.runAsync(() => db(slept: 5));
    final data = await t.runAsync(() => loadToday(d!));
    await t.pumpWidget(
      harness(
        d!,
        Scaffold(
          body: SingleChildScrollView(child: RoughNightCard(t: data!)),
        ),
      ),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('rough-night')), findsOneWidget);
    expect(find.text('A lighter day'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rough-daylight')));
    await settle(t);
    expect(
      await t.runAsync(() => loadRoughTicks(d, data.day)),
      contains('daylight'),
    );
    await teardown(t, d);
  });
}
