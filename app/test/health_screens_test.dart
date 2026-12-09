import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:drift/native.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/coach_service.dart' show dayOf;
import 'package:tempo/src/core/profile.dart' show Keys;
import 'package:tempo/src/screens/onboarding.dart';
import 'package:tempo/src/screens/activity_detail.dart';
import 'package:tempo/src/screens/baselines.dart';
import 'package:tempo/src/screens/coach.dart';
import 'package:tempo/src/screens/data_health.dart';
import 'package:tempo/src/screens/day_timeline.dart';
import 'package:tempo/src/screens/live_workout.dart';
import 'package:tempo/src/screens/longevity.dart';
import 'package:tempo/src/screens/nav.dart' show openLive, showStartSheet;
import 'package:tempo/src/screens/night_detail.dart';
import 'package:tempo/src/screens/recovery.dart';
import 'package:tempo/src/screens/settings.dart';
import 'package:tempo/src/screens/sleep.dart';
import 'package:tempo/src/screens/strain.dart';
import 'package:tempo/src/screens/today.dart';
import 'package:tempo/src/screens/trends.dart';
import 'package:tempo/src/screens/workouts.dart';
import 'package:tempo/src/state/live_session.dart';
import 'package:tempo/src/state/providers.dart';

import 'support/harness.dart';
import 'support/health_fake.dart';
import 'support/seed.dart';

/// Every screen a Health user reaches builds from Health-derived data,
/// shows Health wording and none of the band's.
void main() {
  setUpAll(loadFonts);

  final screens = <String, (Widget Function(), List<String>, List<String>)>{
    'Today': (
      () => const TodayScreen(),
      ['Today'],
      ['No band paired', 'Bluetooth access needed', 'Band not connected'],
    ),
    'Recovery': (
      () => const RecoveryScreen(),
      ['HRV (RMSSD), overnight'],
      ['Stress index, overnight'],
    ),
    'Strain': (() => const StrainScreen(), ['Time in zones'], []),
    'Sleep': (() => const SleepScreen(), ['TONIGHT'], ['Smart alarm']),
    'Night detail': (
      () => NightDetailScreen(
        morning: dayOf(DateTime.now()).subtract(const Duration(days: 1)),
      ),
      ['Overnight heart rate'],
      [],
    ),
    'Trends': (() => const TrendsScreen(), ['HRV'], ['Stress index']),
    'Day timeline': (() => const DayTimelineScreen(), ['Heart rate'], []),
    'Workouts': (() => const WorkoutsScreen(), ['Last 7 days'], []),
    'Activity': (() => const ActivityDetailScreen(id: 1), ['Zones'], []),
    'Baselines': (() => const BaselinesScreen(), ['Resting heart rate'], []),
    'Longevity': (() => const LongevityScreen(), ['TEMPO AGE'], []),
    'Train': (() => const CoachScreen(standalone: true), ['THIS WEEK'], []),
    'Health': (
      () => const TrendsScreen(tab: true),
      ['Health', 'HRV'],
      ['Stress index'],
    ),
    'Data health': (
      () => const DataHealthScreen(),
      ['Wear and gaps', 'Health Connect'],
      ['Battery', 'Re-download band history', 'Band explorer'],
    ),
    'You': (
      () => const SettingsScreen(),
      // You v2: the source is in the profile card and Health data.
      ['Health Connect', 'Health data'],
      ['Band settings', 'Re-pair or change band', 'Rewrite band settings'],
    ),
  };

  for (final e in screens.entries) {
    testWidgets('${e.key} on Health Connect', (t) async {
      final db = (await t.runAsync(() => healthDb(nights: 20)))!;
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(harness(db, e.value.$1()));
      await settle(t);
      expect(t.takeException(), isNull);
      for (final s in e.value.$2) {
        expect(find.textContaining(s), findsWidgets, reason: s);
      }
      for (final s in e.value.$3) {
        expect(find.textContaining(s), findsNothing, reason: s);
      }
      await teardown(t, db);
    });
  }

  testWidgets('the + sheet opens at once while a sync holds the database', (
    t,
  ) async {
    final db = (await t.runAsync(() => healthDb(nights: 3)))!;
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      harness(
        db,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(todayProvider);
            ref.watch(pairedProvider);
            ref.watch(dataSourceProvider);
            return Center(
              child: TextButton(
                onPressed: () => showStartSheet(context, ref),
                child: const Text('Plus'),
              ),
            );
          },
        ),
      ),
    );
    await settle(t);
    // A sync writing in one long transaction: other queries wait on it.
    final release = Completer<void>();
    final busy = db.transaction(() => release.future);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    // A sync's writes make Today recompute, and that waits on the database.
    ProviderScope.containerOf(
      t.element(find.text('Plus')),
    ).invalidate(todayProvider);
    await t.tap(find.text('Plus'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Log strength'), findsOneWidget);
    // "Start a workout" opens the list of workouts, still mid-sync.
    await t.tap(find.text('Start a workout').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Other'), findsOneWidget);
    release.complete();
    await t.runAsync(() => busy);
    await settle(t, frames: 3);
    expect(t.takeException(), isNull);
    await teardown(t, db);
  });

  testWidgets('a workout started mid-sync opens full screen at once', (
    t,
  ) async {
    final db = (await t.runAsync(() => healthDb(nights: 3)))!;
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      harness(
        db,
        Consumer(
          builder: (context, ref, _) {
            ref.watch(pairedProvider);
            ref.watch(dataSourceProvider);
            return Center(
              child: TextButton(
                onPressed: () =>
                    openLive(context, ref, sport: sc.Sport.strength),
                child: const Text('Start'),
              ),
            );
          },
        ),
      ),
    );
    await settle(t);
    final release = Completer<void>();
    final busy = db.transaction(() => release.future);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.tap(find.text('Start'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(LiveWorkoutScreen), findsOneWidget);
    expect(find.text('Starting'), findsOneWidget);
    // The sync ends; the session starts and the screen stays.
    release.complete();
    await t.runAsync(() => busy);
    await settle(t, frames: 20);
    expect(find.byType(LiveWorkoutScreen), findsOneWidget);
    expect(find.text('Starting'), findsNothing);
    final container = ProviderScope.containerOf(
      t.element(find.byType(LiveWorkoutScreen)),
    );
    expect(container.read(liveSessionProvider)?.phase, LivePhase.live);
    await t.runAsync(() => container.read(liveSessionProvider.notifier).end());
    await settle(t, frames: 3);
    await teardown(t, db);
  });

  testWidgets('a live workout is a timer on Health', (t) async {
    final db = (await t.runAsync(() => healthDb(nights: 3)))!;
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(harness(db, const LiveWorkoutScreen()));
    await settle(t);
    final container = ProviderScope.containerOf(
      t.element(find.byType(LiveWorkoutScreen)),
    );
    await t.runAsync(
      () => container
          .read(liveSessionProvider.notifier)
          .start(sport: sc.Sport.running),
    );
    await settle(t, frames: 5);
    final s = container.read(liveSessionProvider)!;
    expect(s.timerOnly, isTrue);
    expect(s.phase, LivePhase.live);
    expect(find.textContaining('HR from Health later'), findsOneWidget);
    expect(t.takeException(), isNull);
    // Too short to keep; ending stops the clock.
    await t.runAsync(() => container.read(liveSessionProvider.notifier).end());
    await settle(t, frames: 3);
    await teardown(t, db);
  });

  testWidgets('onboarding: choosing Health Connect', (t) async {
    final db = (await t.runAsync(() async {
      final db = TempoDb(NativeDatabase.memory());
      return db;
    }))!;
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(harness(db, const OnboardingScreen()));
    await settle(t, frames: 5);
    // B1a: welcome → three numbers → connect (no source choice, no band).
    expect(find.text('Get started'), findsOneWidget);
    await t.tap(find.text('Get started'));
    await settle(t, frames: 5);
    expect(find.text('Three numbers, one clear call'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await settle(t, frames: 5);
    expect(find.text('Connect Health Connect'), findsWidgets);
    expect(find.text('Allow Bluetooth'), findsNothing);
    expect(find.textContaining('Mi Band'), findsNothing);
    // Not now skips the read and the source check.
    await t.tap(find.text('Not now'));
    await settle(t, frames: 5);
    expect(find.text('A little about you'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await settle(t, frames: 5);
    expect(find.text('What brings you to Tempo?'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await settle(t, frames: 5);
    expect(find.text('One message a morning'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await settle(t, frames: 10);
    expect(t.takeException(), isNull);
    expect(
      await t.runAsync(() => db.setting(Keys.dataSource)),
      'health_connect',
    );
    expect(await t.runAsync(() => db.setting(Keys.onboarded)), '1');
    await teardown(t, db);
  });
}
