import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart';
import 'package:tempo/src/core/coach_service.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/core/seasons.dart';
import 'package:tempo/src/screens/balance.dart';

import 'support/harness.dart';
import 'support/seed.dart' show loadFonts;

/// 0.16.0: the balance check and seasons.
void main() {
  setUpAll(loadFonts);

  test('a strength season puts three lift days in the week', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await saveAppProfile(
      db,
      const Profile(
        days: {1, 2, 3, 4, 5, 6, 7},
        likes: {sc.Sport.running},
        longDay: 7,
      ),
    );
    final mon = mondayOf(dayOf(DateTime.now()));
    final before = (await CoachService(db).buildWeek(mon)).$1;
    int lifts(List<sc.Session> w) =>
        w.where((s) => s.sport == sc.Sport.strength).length;

    await saveSeasons(db, [sc.Season(sc.FitnessArea.strength, mon)]);
    expect((await seasonFor(db, mon))!.area, sc.FitnessArea.strength);
    final during = (await CoachService(db).buildWeek(mon)).$1;
    expect(lifts(during), greaterThan(lifts(before)));
    expect(lifts(during), greaterThanOrEqualTo(3));

    // Next season's week isn't this one.
    expect(await seasonFor(db, mon.add(const Duration(days: 7 * 12))), isNull);
    await endSeasons(db);
    expect(await seasonFor(db, mon), isNull);
  });

  test('balance from workouts; mobility as rated', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await db.putSetting(Keys.mobilitySelf, '4');
    final s = await loadBalance(db);
    expect(s.firstWhere((a) => a.area == sc.FitnessArea.mobility).score, 4);
    expect(
      s.firstWhere((a) => a.area == sc.FitnessArea.strength).from,
      'No strength sessions in 6 weeks',
    );
  });

  test('first season: next Monday with no race', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime(2026, 12, 2);
    expect(await firstSeasonMonday(db, now: now), DateTime(2026, 12, 7));
  });

  testWidgets('balance check, then plan and save seasons', (t) async {
    final db = TempoDb(NativeDatabase.memory());
    await t.pumpWidget(harness(db, const BalanceScreen()));
    await settle(t);
    expect(find.byKey(const ValueKey('balance-areas')), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('mobility-6')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('mobility-6')));
    await settle(t);
    expect(await t.runAsync(() => db.setting(Keys.mobilitySelf)), '6');

    await t.pumpWidget(harness(db, const SeasonsScreen()));
    await settle(t);
    expect(find.text('Train in seasons'), findsOneWidget);
    expect(find.byKey(const ValueKey('season-3')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('season-1')));
    await settle(t);
    await t.dragUntilVisible(
      find.byKey(const ValueKey('season-week')),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    expect(find.byKey(const ValueKey('season-week')), findsOneWidget);
    await t.dragUntilVisible(
      find.byKey(const ValueKey('seasons-save')),
      find.byType(Scrollable).first,
      const Offset(0, -300),
    );
    await t.tap(find.byKey(const ValueKey('seasons-save')));
    await settle(t);
    final saved = await t.runAsync(() => loadSeasons(db));
    expect(saved, hasLength(4));

    await t.pumpWidget(
      harness(db, const Scaffold(body: Center(child: SeasonCard()))),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('season-card')), findsOneWidget);
    expect(find.textContaining('starts'), findsOneWidget);
    await teardown(t, db);
  });
}
