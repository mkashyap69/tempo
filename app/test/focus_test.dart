import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart';
import 'package:tempo/src/core/coach_service.dart' show dayOf;
import 'package:tempo/src/core/focus.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/screens/focus.dart';

import 'support/harness.dart';
import 'support/seed.dart' show loadFonts;

/// 0.15.0: the 90-day focus, from ranking to start, view and end.
void main() {
  setUpAll(loadFonts);
  final today = dayOf(DateTime.now());

  /// 14 nights whose bedtime wanders from 22:00 to 01:40; recovery is
  /// lower after the late ones.
  Future<TempoDb> wanderingDb() async {
    final db = TempoDb(NativeDatabase.memory());
    const beds = [1320, 1340, 1380, 1400, 20, 60, 100];
    for (var i = 13; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      final bed = beds[i % beds.length];
      final start = d
          .subtract(const Duration(days: 1))
          .add(Duration(minutes: bed < 720 ? bed + 1440 : bed));
      await db.upsertScore(
        DailyScoresCompanion.insert(
          date: dateKey(d),
          strain: 8,
          trimp: 60,
          hrMax: 190,
          calibrating: false,
          algoVersion: 13,
          sleepStart: Value(toTs(start)),
          sleepEnd: Value(toTs(start.add(const Duration(hours: 7)))),
          sleptHours: const Value(7),
          needHours: const Value(7.5),
          recovery: Value(bed < 720 || bed > 1390 ? 48 : 66),
        ),
      );
    }
    return db;
  }

  test('a wandering bedtime ranks first, with its recovery cost', () async {
    final db = await wanderingDb();
    addTearDown(db.close);
    final c = await focusCandidates(db);
    expect(c.first.kind, sc.FocusKind.sleepTiming);
    expect(c.first.why, contains('points lower'));
  });

  test('a sleep focus starts the sleep plan and ends it again', () async {
    final db = await wanderingDb();
    addTearDown(db.close);
    await db.putSetting(Keys.bedtimeNudge, 'off');
    final c = (await focusCandidates(db)).first;
    final plan = await startFocus(db, c);
    expect(plan.startedSleepPlan, isTrue);
    expect(await db.setting(Keys.sleepPlan), isNotNull);
    expect(await db.setting(Keys.bedtimeNudge), '45');

    final v = (await loadFocusView(db))!;
    expect(v.day, 0);
    expect(v.line, startsWith('Same bedtime: in bed by'));
    expect(v.nights, hasLength(7));
    expect(v.weeks.first.label, 'Before');
    expect(v.weeks.first.value, isNotNull); // the 14 nights before

    await endFocus(db);
    expect(await loadFocusPlan(db), isNull);
    expect(await db.setting(Keys.sleepPlan), isNull);
    expect(await db.setting(Keys.bedtimeNudge), '45');
  });

  test('a strength focus adds lift days and puts yours back', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await saveAppProfile(
      db,
      const Profile(days: {1, 2, 3, 4, 5, 6}, liftDays: {}),
    );
    const c = sc.FocusCandidate(
      kind: sc.FocusKind.strength,
      gap: 1,
      evidence: sc.FocusEvidence.fair,
      title: 'Add strength twice a week',
      why: '',
      actions: [],
    );
    await startFocus(db, c);
    expect((await loadAppProfile(db))!.liftDays, {2, 4});
    final v = (await loadFocusView(db))!;
    expect(v.line, 'Strength this week: 0 of 2');
    await endFocus(db);
    expect((await loadAppProfile(db))!.liftDays, isEmpty);
  });

  test('focusLiftDays keeps yours and skips the long day', () {
    expect(focusLiftDays({1, 2, 3, 4, 5, 6, 7}, {5}), {5, 2});
    expect(focusLiftDays({2, 4, 6}, {}, longDay: 2), {4, 6});
    expect(focusLiftDays({1, 2}, {1, 3}), {1, 3});
  });

  test('FocusPlan JSON round trip', () {
    final p = FocusPlan(
      kind: sc.FocusKind.blood,
      start: DateTime(2026, 12, 2),
      labKey: 'crp',
      prevLiftDays: const {1},
    );
    final back = FocusPlan.fromJson(
      '{"kind":"blood","start":"2026-12-02","lab":"crp","lifts":[1],"sleepPlan":false}',
    )!;
    expect(back.kind, p.kind);
    expect(back.start, p.start);
    expect(back.labKey, 'crp');
    expect(back.prevLiftDays, {1});
    expect(FocusPlan.fromJson('nope'), isNull);
  });

  testWidgets('pick a focus, then the card shows it', (t) async {
    final db = await t.runAsync(wanderingDb);
    await t.pumpWidget(harness(db!, const FocusPickScreen()));
    await settle(t);
    expect(find.text('One thing first'), findsOneWidget);
    expect(find.byKey(const ValueKey('focus-option-0')), findsOneWidget);
    expect(find.text('Go to bed at the same time'), findsOneWidget);

    await t.pumpWidget(
      harness(db, const Scaffold(body: Center(child: FocusCard(offer: true)))),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('focus-offer')), findsOneWidget);

    await t.runAsync(() async {
      await startFocus(db, (await focusCandidates(db)).first);
    });
    await t.pumpWidget(
      harness(db, const Scaffold(body: Center(child: FocusCard()))),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('focus-card')), findsOneWidget);
    expect(
      find.textContaining(RegExp('day 1 of 90', caseSensitive: false)),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('focus-strip')), findsOneWidget);

    await t.pumpWidget(harness(db, const FocusDetailScreen()));
    await settle(t);
    expect(find.byKey(const ValueKey('focus-chart')), findsOneWidget);
    expect(find.text('WHAT THE COACH DOES FOR THIS'), findsOneWidget);
    await t.dragUntilVisible(
      find.byKey(const ValueKey('focus-end')),
      find.byType(Scrollable).first,
      const Offset(0, -300),
    );
    expect(find.byKey(const ValueKey('focus-end')), findsOneWidget);
    await teardown(t, db);
  });
}
