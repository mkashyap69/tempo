import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart';
import 'package:tempo/src/core/block_service.dart';
import 'package:tempo/src/core/coach_service.dart';
import 'package:tempo/src/core/longevity_service.dart';
import 'package:tempo/src/core/today.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/design/theme.dart';
import 'package:tempo/src/screens/health_v2.dart';
import 'package:tempo/src/screens/activity_detail.dart';
import 'package:tempo/src/screens/baselines.dart';
import 'package:tempo/src/screens/biomarker.dart';
import 'package:tempo/src/screens/labs.dart';
import 'package:tempo/src/screens/calendar.dart';
import 'package:tempo/src/screens/cardio_load.dart';
import 'package:tempo/src/screens/coach.dart';
import 'package:tempo/src/screens/coach_parts.dart';
import 'package:tempo/src/screens/coach_settings.dart';
import 'package:tempo/src/screens/data_health.dart';
import 'package:tempo/src/screens/feel.dart';
import 'package:tempo/src/screens/goal.dart';
import 'package:tempo/src/screens/goal_setup.dart';
import 'package:tempo/src/screens/nav.dart' show present;
import 'package:tempo/src/core/format.dart' show dayShort, nightLabel;
import 'package:tempo/src/design/components.dart' show Pressable, TempoPage;
import 'package:tempo/src/screens/day_timeline.dart';
import 'package:tempo/src/screens/insight_detail.dart';
import 'package:tempo/src/screens/journal.dart';
import 'package:tempo/src/screens/journal_customise.dart';
import 'package:tempo/src/screens/learn.dart';
import 'package:tempo/src/screens/live_workout.dart';
import 'package:tempo/src/screens/longevity.dart';
import 'package:tempo/src/screens/night_detail.dart';
import 'package:tempo/src/screens/onboarding.dart';
import 'package:tempo/src/screens/recovery.dart';
import 'package:tempo/src/screens/settings.dart';
import 'package:tempo/src/screens/sleep.dart';
import 'package:tempo/src/screens/strain.dart';
import 'package:tempo/src/screens/stress.dart';
import 'package:tempo/src/screens/today.dart';
import 'package:tempo/src/screens/today_parts.dart' show MorningCheckIn;
import 'package:tempo/src/screens/trends.dart';
import 'package:tempo/src/screens/weekly_plan.dart';
import 'package:tempo/src/screens/weekly_report.dart';
import 'package:tempo/src/screens/weekly_review.dart';
import 'package:tempo/src/screens/workouts.dart';
import 'package:tempo/src/screens/band_explorer.dart';
import 'package:tempo/src/screens/workout_detail.dart';
import 'package:tempo/src/core/route_tracker.dart' show DistanceSource;
import 'package:tempo/src/state/live_session.dart';
import 'package:tempo/src/state/providers.dart';

import 'support/harness.dart';
import 'support/seed.dart';

/// Every screen builds with real derived data, in both themes, without
/// layout overflows or exceptions.
void main() {
  setUpAll(loadFonts);

  Future<void> render(
    WidgetTester t,
    TempoDb db,
    Widget w, {
    double h = 1600,
    Brightness b = Brightness.dark,
    SyncStatus sync = const SyncStatus(),
    BluetoothAdapterState adapter = BluetoothAdapterState.on,
  }) async {
    t.view.physicalSize = Size(390, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(harness(db, w, b: b, sync: sync, adapter: adapter));
    await settle(t);
    expect(t.takeException(), isNull);
  }

  final screens = <String, (Widget Function(), String)>{
    'Today': (() => const TodayScreen(), 'Today'),
    'Train': (() => const CoachScreen(standalone: true), 'THIS WEEK'),
    'Cardio load': (() => const CardioLoadScreen(), 'WHAT TO DO THIS WEEK'),
    'Workout detail': (() => const WorkoutDetailScreen(), 'WHY THIS, TODAY'),
    'Weekly plan': (
      () => const TempoPage(children: [WeekPlanBody()]),
      'PLANNED VS ACTUAL STRAIN',
    ),
    'Learn': (() => const LearnScreen(), 'How Tempo thinks'),
    'Learn cards': (() => const LearnCardsScreen(), '1 / 6 · RECOVERY'),
    'Recovery': (
      () => const RecoveryScreen(),
      'WHAT DROVE IT · VS YOUR 30-DAY BASELINE',
    ),
    'Strain': (() => const StrainScreen(), 'Time in zones'),
    'Sleep': (() => const SleepScreen(), 'TONIGHT'),
    'Night detail': (
      () => NightDetailScreen(morning: dayOf(DateTime.now())),
      'Overnight heart rate',
    ),
    'Trends': (() => const TrendsScreen(), 'Sleep score'),
    'Health': (() => const TrendsScreen(tab: true), 'Health'),
    'Longevity': (() => const LongevityScreen(), 'TEMPO AGE'),
    'Biomarker': (() => const BiomarkerScreen(sc.Lever.steps), 'Daily steps'),
    'Blood tests': (() => const LabsScreen(), 'Add a blood test'),
    'Weekly review': (() => const WeeklyReviewScreen(), 'Week in review'),
    'Coach notifications': (() => const CoachSettingsScreen(), 'TRAINING TIME'),
    'Day timeline': (() => const DayTimelineScreen(), 'Heart rate'),
    'Activity': (() => const ActivityDetailScreen(id: 1), 'Zones'),
    'Stress': (() => const StressScreen(), 'Through the day'),
    'Baselines': (() => const BaselinesScreen(), 'Resting heart rate'),
    'Calendar': (() => const CalendarScreen(), 'Calendar'),
    'Insight': (
      () => const InsightDetailScreen(tag: 'alcohol'),
      'Every outcome',
    ),
    'Data health': (() => const DataHealthScreen(), 'Wear and gaps'),
    'Workouts': (() => const WorkoutsScreen(), 'Last 7 days'),
    'Band explorer': (() => const BandExplorerScreen(), 'Run explorer'),
    'Journal': (() => const JournalScreen(), 'Yesterday, quickly'),
    'Customise journal': (
      () => const JournalCustomiseScreen(),
      'Customise journal',
    ),
    'Weekly report': (
      () => const WeeklyReportScreen(),
      'YOUR WEEK IN THREE LINES',
    ),
    'You': (() => const SettingsScreen(), 'You'),
    'Onboarding': (
      () => const OnboardingScreen(),
      'Know how ready you are, every morning.',
    ),
  };

  for (final b in Brightness.values) {
    for (final e in screens.entries) {
      testWidgets('${e.key} renders (${b.name})', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 30)))!;
        await render(t, db, e.value.$1(), b: b, h: 2000);
        expect(find.text(e.value.$2), findsWidgets);
        await teardown(t, db);
      });
    }
  }

  testWidgets('Sleep: arrows step through earlier nights', (t) async {
    final db = (await t.runAsync(() => seededDb(days: 30)))!;
    await render(t, db, const SleepScreen(), h: 2600);
    final today = dayOf(DateTime.now());
    expect(find.text(nightLabel(today)), findsOneWidget);
    expect(find.text('TONIGHT'), findsWidgets);
    await t.tap(find.bySemanticsLabel('Previous night'));
    await settle(t);
    final y = today.subtract(const Duration(days: 1));
    expect(find.text(nightLabel(y)), findsOneWidget);
    expect(find.text('sleep score', findRichText: true), findsNothing);
    expect(
      find.textContaining('sleep score', findRichText: true),
      findsOneWidget,
    );
    // Tonight belongs to the latest night only.
    expect(find.text('TONIGHT'), findsNothing);
    await t.tap(find.bySemanticsLabel('Next night'));
    await settle(t);
    expect(find.text(nightLabel(today)), findsOneWidget);
    expect(t.takeException(), isNull);
    await teardown(t, db);
  });

  group('Sleep type, sleep plan, your numbers', () {
    testWidgets('Sleep shows the type and starts a plan', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      await render(t, db, const SleepScreen(), h: 4200);
      expect(find.text('YOUR SLEEP TYPE'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp(r'^(Steady|Wandering|Restless) (lark|dove|owl)$'),
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Start a 21-day sleep plan'));
      await settle(t);
      expect(find.text('21 days, one habit a week'), findsOneWidget);
      expect(find.text('Your weakest area'), findsOneWidget);
      await t.tap(find.text('Start the plan'));
      await settle(t);
      expect(find.textContaining('Week 1: '), findsOneWidget);
      expect(find.text('THE THREE WEEKS'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      // A hand-ticked habit appears from week 2; week 1's is automatic.
      expect(find.text('Auto'), findsWidgets);
      await t.tap(find.text('End the plan'));
      await settle(t);
      await t.tap(find.text('End plan'));
      await settle(t);
      expect(find.text('21 days, one habit a week'), findsOneWidget);
      expect(t.takeException(), isNull);
      await teardown(t, db);
    });

    testWidgets('Health: at a glance, edited', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      // Health v2: the tiles live one tap under Health.
      await render(t, db, const AllNumbersScreen(), h: 6000);
      expect(find.text('At a glance'), findsOneWidget);
      // Every tile by default, minus what the rings already show.
      for (final n in ['Resting HR', 'Steps', 'Brisk minutes']) {
        expect(find.text(n), findsWidgets, reason: n);
      }
      // ("Sleep" also names the sleep plan row, so it isn't checked here.)
      for (final n in ['Recovery', 'Strain']) {
        expect(find.text(n), findsNothing, reason: n);
      }
      // Calm: steps and strain never stand out on their own.
      await t.tap(find.text('Calm'));
      await settle(t);
      expect(await t.runAsync(() => db.setting(Keys.todayTilesAll)), '0');
      expect(find.textContaining('others normal'), findsOneWidget);
      await t.tap(find.text('Show all'));
      await settle(t);
      expect(await t.runAsync(() => db.setting(Keys.todayTilesAll)), '1');
      await t.tap(find.text('Edit'));
      await settle(t);
      await t.tap(find.bySemanticsLabel('Show Steps'));
      await settle(t);
      await t.tap(find.bySemanticsLabel('Move Brisk minutes up'));
      await settle(t);
      await t.tap(find.text('Done'));
      await settle(t);
      final raw = await t.runAsync(() => db.setting(Keys.todayTiles));
      expect(raw, contains('-steps'));
      // Brisk minutes moved up one place, ahead of steps.
      final order = raw!.split(',');
      expect(order.indexOf('brisk'), lessThan(order.indexOf('-steps')));
      expect(find.text('Steps'), findsNothing);
      expect(t.takeException(), isNull);
      await teardown(t, db);
    });
  });

  testWidgets('Health: a tile opens in place with its trend', (t) async {
    final db = (await t.runAsync(() async {
      final d = await seededDb(days: 30);
      await d.putSetting(Keys.todayTilesAll, '1');
      return d;
    }))!;
    await render(t, db, const AllNumbersScreen(), h: 6000);
    await t.tap(find.bySemanticsLabel(RegExp(r'^Resting HR .*')).first);
    await settle(t);
    expect(find.text('How it’s worked out'), findsOneWidget);
    expect(find.text('6 months'), findsOneWidget);
    expect(find.textContaining('usual range'), findsOneWidget);
    await t.tap(find.text('7 days'));
    await settle(t);
    expect(find.textContaining('· 7 days'), findsOneWidget);
    await t.tap(find.text('Close'));
    await settle(t);
    expect(find.text('How it’s worked out'), findsNothing);
    expect(t.takeException(), isNull);
    await teardown(t, db);
  });

  testWidgets('Today: no day timeline, at any time of day', (t) async {
    addTearDown(() => testHour = 9);
    final db = (await t.runAsync(() => seededDb(days: 30)))!;
    for (final h in [9, 14, 16, 22]) {
      testHour = h;
      await render(t, db, const TodayScreen(), h: 5200);
      expect(find.text('YOUR DAY'), findsNothing, reason: '$h:00');
      expect(find.text('+ Coffee'), findsNothing, reason: '$h:00');
    }
    expect(t.takeException(), isNull);
    await teardown(t, db);
  });

  group('Training goal', () {
    Future<void> half(TempoDb db) => saveBlock(
      db,
      sc.BlockGoal.half,
      event: mondayOf(DateTime.now()).add(const Duration(days: 7 * 11 + 6)),
    );

    for (final b in Brightness.values) {
      testWidgets('card: no goal, then a half marathon (${b.name})', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 30)))!;
        await render(t, db, const GoalCard(), b: b);
        expect(find.text('No training goal'), findsOneWidget);
        await t.runAsync(() => half(db));
        await settle(t);
        expect(find.textContaining('Half marathon'), findsOneWidget);
        expect(find.textContaining('Week 1 of 12 · Base'), findsOneWidget);
        expect(find.textContaining('to go'), findsOneWidget);
        await teardown(t, db);
      });

      testWidgets('goal screen (${b.name})', (t) async {
        final db = (await t.runAsync(() async {
          final db = await seededDb(days: 30);
          await half(db);
          final b = (await loadBlock(db))!;
          await addTuneUp(
            db,
            sc.TuneUp(
              goal: sc.BlockGoal.run10k,
              date: b.start.add(const Duration(days: 7 * 5 + 6)),
            ),
          );
          return db;
        }))!;
        await render(t, db, const GoalScreen(), b: b, h: 3200);
        expect(
          find.text(
            'Half marathon · ${dayShort(mondayOf(DateTime.now()).add(const Duration(days: 7 * 11 + 6)))}',
          ),
          findsOneWidget,
        );
        expect(find.text('THE 12 WEEKS'), findsOneWidget);
        expect(find.text('Week 1 · Build the base'), findsOneWidget);
        expect(find.text('Now'), findsOneWidget);
        expect(find.text('HOW NEXT WEEK IS SET'), findsOneWidget);
        expect(find.text('Sessions done'), findsOneWidget);
        expect(find.text('Next week grows about 5%'), findsOneWidget);
        // The old gauges and phase card are gone.
        expect(find.text('Base starts'), findsNothing);
        expect(find.textContaining('Step up at'), findsNothing);
        expect(find.text('ALSO ON YOUR PLAN'), findsOneWidget);
        expect(
          find.textContaining('10K tune-up'),
          findsNWidgets(2),
        ); // its week, and Also
        await t.tap(find.text('How the plan grows'));
        await settle(t);
        expect(
          find.text('You earn each step.', findRichText: true),
          findsNothing,
        );
        expect(
          find.textContaining('You earn each step.', findRichText: true),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await teardown(t, db);
      });

      testWidgets('setting a goal in three steps (${b.name})', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 30)))!;
        await render(
          t,
          db,
          Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => present<GoalSetupResult>(
                  context,
                  const GoalSetupScreen(mode: SetupMode.newGoal),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          b: b,
          h: 1400,
        );
        await t.tap(find.text('open'));
        await settle(t);
        expect(find.text('What are you training for?'), findsOneWidget);
        await t.tap(find.text('10K'));
        await settle(t);
        await t.tap(find.text('Choose race day'));
        await settle(t);
        expect(find.text('When is the race?'), findsOneWidget);
        final race = mondayOf(
          DateTime.now(),
        ).add(Duration(days: 7 * sc.recommendedWeeks(sc.BlockGoal.run10k) - 1));
        await t.tap(
          find.byWidgetPredicate(
            (w) => w is Pressable && w.label == dayShort(race),
          ),
        );
        await settle(t);
        expect(find.textContaining('8 weeks. Enough time'), findsOneWidget);
        await t.tap(find.text('Preview plan'));
        await settle(t);
        expect(find.text('Your 8-week plan'), findsOneWidget);
        await t.tap(find.text('Start plan'));
        await settle(t);
        expect(find.text('open'), findsOneWidget);
        final saved = (await t.runAsync(() => loadBlock(db)))!;
        expect(saved.goal, sc.BlockGoal.run10k);
        expect(saved.weeks, 8);
        expect(t.takeException(), isNull);
        await teardown(t, db);
      });
    }
  });

  group('Morning feel', () {
    for (final b in Brightness.values) {
      testWidgets('check-in card writes the rating (${b.name})', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 3)))!;
        final day = DateTime(2026, 10, 6);
        await render(t, db, MorningCheckIn(day: day, askFeel: true), b: b);
        expect(find.text('How do you feel?'), findsOneWidget);
        expect(find.text('Drained'), findsOneWidget);
        await t.tap(find.text('Good'));
        await settle(t, frames: 5);
        final rated = await t.runAsync(() => db.feelSince(day));
        expect(rated!.single.feel, 4);
        await teardown(t, db);
      });
    }

    for (final (fit, word) in [
      (sc.FeelFit.learning, 'Learning'),
      (sc.FeelFit.tracks, 'Tracks'),
      (sc.FeelFit.off, 'Doesn’t match'),
    ]) {
      testWidgets('comparison card: ${fit.name}', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 3)))!;
        await render(
          t,
          db,
          FeelVsRecoveryCard(
            cmp: sc.FeelComparison(
              n: fit == sc.FeelFit.learning ? 5 : 20,
              agree: 12,
              rho: .6,
              fit: fit,
              recoveryHigh: 2,
            ),
          ),
          b: Brightness.light,
        );
        expect(find.text(word), findsOneWidget);
        expect(find.textContaining('Same colour on 12 of'), findsOneWidget);
        await teardown(t, db);
      });
    }
  });

  group('Tempo Coach', () {
    for (final b in Brightness.values) {
      testWidgets('missed morning: rescue card (${b.name})', (t) async {
        final now = DateTime.now();
        final (db, data) = (await t.runAsync(() async {
          final d = await seededDb(days: 30);
          await CoachService(d).swapToday(sc.sessionTemplate('easy_run'), 'x');
          await d.putSetting(Keys.coachSlot, 'am');
          final td = await loadToday(
            d,
            at: DateTime(now.year, now.month, now.day, 11),
          );
          return (d, td);
        }))!;
        expect(data.status, anyOf(sc.DayStatus.missedSlot, sc.DayStatus.done));
        await render(
          t,
          db,
          Scaffold(
            body: ListView(children: [RescueCard(data), SessionActions(data)]),
          ),
          b: b,
        );
        if (data.status == sc.DayStatus.missedSlot && data.rescue.offered) {
          expect(find.text('STILL TIME TODAY'), findsOneWidget);
          expect(find.text('Plan it'), findsOneWidget);
        } else if (data.state == sc.DayState.rest) {
          expect(find.textContaining('rest day now'), findsOneWidget);
        }
        await teardown(t, db);
      });
    }

    testWidgets('rescue offered: Plan it / Skip today', (t) async {
      final now = DateTime.now();
      final (db, data) = (await t.runAsync(() async {
        final d = TempoDb(NativeDatabase.memory());
        await saveAppProfile(d, const Profile());
        await CoachService(d).swapToday(sc.sessionTemplate('easy_run'), 'x');
        await d.putSetting(Keys.coachSlot, 'am');
        final td = await loadToday(
          d,
          at: DateTime(now.year, now.month, now.day, 11),
        );
        return (d, td);
      }))!;
      expect(data.rescue.offered, isTrue);
      await render(
        t,
        db,
        Scaffold(body: ListView(children: [RescueCard(data)])),
      );
      expect(find.text('STILL TIME TODAY'), findsOneWidget);
      expect(find.text('Plan it'), findsOneWidget);
      await teardown(t, db);
    });

    test('D4: the same session later today folds into the plan card', () async {
      final now = DateTime.now();
      final d = TempoDb(NativeDatabase.memory());
      await saveAppProfile(d, const Profile());
      await CoachService(d).swapToday(sc.sessionTemplate('easy_run'), 'x');
      await d.putSetting(Keys.coachSlot, 'am');
      final data = await loadToday(
        d,
        at: DateTime(now.year, now.month, now.day, 11),
      );
      final r = data.rescue;
      expect(
        rescueFolds(data),
        r.tier == sc.RescueTier.full &&
            r.session?.key == data.plan!.key &&
            r.session?.minutes == data.plan!.minutes,
      );
      expect(statusLabel(data), 'Not done yet');
      expect(paceWord(1), 'Easy pace you can talk at');
      await d.close();
    });

    testWidgets('walk instead of strength: credited, strength stands', (
      t,
    ) async {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      final (db, data) = (await t.runAsync(() async {
        final d = TempoDb(NativeDatabase.memory());
        await saveAppProfile(d, const Profile());
        await CoachService(d)
            .swapToday(sc.sessionTemplate('strength_full'), 'x');
        await d.addWorkout(
          WorkoutsCompanion.insert(
            start: toTs(day.add(const Duration(hours: 7))),
            end: toTs(day.add(const Duration(hours: 8))),
            sport: const Value('walking'),
            title: 'Walk',
            source: 'band',
            strain: 5,
            trimp: 30,
            zones: '[10,50,0,0,0]',
          ),
        );
        return (d, await loadToday(d, at: day.add(const Duration(hours: 9))));
      }))!;
      expect(data.swap.kind, sc.SwapKind.stands);
      await render(t, db, Scaffold(body: ListView(children: [SwapNote(data)])));
      expect(find.textContaining('Strength is still today'), findsOneWidget);
      expect(find.text('That was my strength session'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('Today in the day: what else today asks for', (t) async {
      testHour = 14;
      addTearDown(() => testHour = 9);
      final db = (await t.runAsync(() async {
        final db = await seededDb(days: 30);
        // Not the seeded rest day, and nothing seeded matches it.
        await planToday(db, 'strength_full');
        return db;
      }))!;
      await render(t, db, const TodayScreen(), h: 3600);
      // v3 (0.4.0): rings lead, then the call; no "Also today" (the
      // one-line bedtime went with 0.4.0).
      expect(find.text('ALSO TODAY'), findsNothing);
      expect(find.byKey(const ValueKey('call-word')), findsOneWidget);
      final ringsY = t.getTopLeft(find.text('RECOVERY')).dy;
      expect(ringsY, lessThan(t.getTopLeft(find.text('TODAY’S PLAN')).dy));
      // D2: why and move-or-skip sit under Start; More unfolds the rest.
      expect(find.text('Why this session'), findsOneWidget);
      expect(find.text('Move or skip'), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(WorkoutCard),
          matching: find.text('More'),
        ),
      );
      await settle(t);
      expect(find.text('Move or skip'), findsOneWidget);
      expect(t.takeException(), isNull);
      await teardown(t, db);
    });

    for (final b in Brightness.values) {
      testWidgets('Plan: today, the week, the goal (${b.name})', (t) async {
        final db = (await t.runAsync(() => seededDb(days: 30)))!;
        await render(t, db, const CoachScreen(standalone: true), b: b, h: 3600);
        expect(find.text('THIS WEEK'), findsOneWidget);
        expect(find.text('YOUR GOAL'), findsOneWidget);
        expect(find.text('No training goal'), findsOneWidget);
        expect(find.text('Set a goal'), findsOneWidget); // the header pill
        expect(find.text('Week in review'), findsOneWidget);
        // v3 (0.13.0): the canvas switcher is back as links to Goal,
        // Fitness and History (not tabs within the page); no gauges.
        expect(find.byKey(const ValueKey('train-switcher')), findsOneWidget);
        expect(find.text('Sessions'), findsNothing);
        await t.tap(find.text('Strain by day'));
        await settle(t);
        expect(find.text('PLANNED VS ACTUAL STRAIN'), findsOneWidget);
        expect(t.takeException(), isNull);
        await teardown(t, db);
      });
    }

    testWidgets('Plan with a goal: the pill, the stages, the week rule', (
      t,
    ) async {
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 30);
        await saveBlock(
          d,
          sc.BlockGoal.half,
          event: mondayOf(DateTime.now()).add(const Duration(days: 7 * 11 + 6)),
        );
        return d;
      }))!;
      await render(t, db, const CoachScreen(standalone: true), h: 3600);
      expect(find.textContaining('Half marathon in '), findsOneWidget);
      expect(find.text('Week 1 of 12: build the base.'), findsOneWidget);
      expect(find.text('See the whole plan →'), findsOneWidget);
      expect(find.textContaining('THIS WEEK ·'), findsNothing);
      await t.tap(find.text('See the whole plan →'));
      await settle(t);
      expect(find.text('THE 12 WEEKS'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('Plan: Move, Skip and Undo, missed sessions let go', (t) async {
      final today = dayOf(DateTime.now());
      final mon = mondayOf(today);
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 30);
        final coach = CoachService(d);
        // Strength: no seeded workout matches it, so it stays to do.
        await coach.swapToday(sc.sessionTemplate('strength_full'), 'test');
        // A strength day earlier this week that nothing matches: missed.
        if (today.isAfter(mon)) {
          await d.putPlanDay(
            PlanDaysCompanion.insert(
              date: dateKey(mon),
              session: jsonEncode(sc.sessionTemplate('strength_full').toJson()),
              general: false,
            ),
          );
        }
        return d;
      }))!;
      await render(t, db, const CoachScreen(standalone: true), h: 3600);
      expect(find.text('Strength'), findsOneWidget);
      expect(find.textContaining('How: '), findsWidgets);
      expect(find.textContaining('Why: '), findsWidgets);

      // Move or skip opens one sheet; Keep it closes it.
      await t.tap(find.text('Move or skip').first);
      await settle(t);
      expect(find.text('Move or skip strength'), findsOneWidget);
      await t.tap(find.text('Keep it'));
      await settle(t);

      // A reason changes the coach's note and the options.
      await t.tap(find.text('Move or skip').first);
      await settle(t);
      await t.tap(find.text('Sore'));
      await settle(t);
      expect(find.textContaining('Soreness is the body'), findsOneWidget);
      expect(find.text('Skip and ease the week'), findsOneWidget);
      await t.tap(find.text('Ill'));
      await settle(t);
      expect(find.text('Pause the plan · ill'), findsOneWidget);
      expect(find.text('MOVE TO'), findsNothing);
      await t.tap(find.text('Ill')); // picked again: no reason
      await settle(t);

      // Skip, then Undo on the card.
      await t.tap(find.text('Skip today'));
      await settle(t);
      expect(find.text('Skipped. Nothing to make up.'), findsWidgets);
      await t.tap(find.text('Undo').first);
      await settle(t);
      expect(find.text('Start'), findsOneWidget);

      if (today.isAfter(mon)) {
        expect(find.textContaining('missed. '), findsOneWidget);
        await t.tap(find.text('Options ›'));
        await settle(t);
        expect(find.text('Let them go'), findsOneWidget);
        await t.tap(find.text('Let them go'));
        await settle(t);
        expect(find.textContaining('missed. '), findsNothing);
        expect(find.text('Let go'), findsWidgets);
      }
      expect(t.takeException(), isNull);
      await teardown(t, db);
    });

    testWidgets('the goal line opens Plan at the goal', (t) async {
      addTearDown(() => coachTab.value = CoachTab.week);
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      // v3 (0.4.0) took the line off Today; the widget itself still works.
      await render(
        t,
        db,
        const Scaffold(body: Center(child: TodayGoalLine())),
        h: 2600,
      );
      final line = find.text('Training for something? Set a goal');
      expect(line, findsOneWidget);
      await t.tap(line);
      await settle(t);
      expect(coachTab.value, CoachTab.goal);
      expect(find.text('Set a goal'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('Health: Tempo Age first, four areas, the week, the rest', (
      t,
    ) async {
      final db = (await t.runAsync(() async {
        final db = await seededDb(days: 30);
        await updateLongevity(db);
        return db;
      }))!;
      await render(t, db, const TrendsScreen(tab: true), h: 9000);
      expect(find.text('Health'), findsOneWidget);
      expect(find.byKey(const ValueKey('tempo-age-hero')), findsOneWidget);
      expect(find.text('YOUR TEMPO AGE'), findsOneWidget);
      expect(find.byKey(const ValueKey('health-areas')), findsOneWidget);
      expect(find.byKey(const ValueKey('health-connect')), findsOneWidget);
      expect(find.byKey(const ValueKey('health-week')), findsOneWidget);
      expect(find.text('WHAT MOVES YOUR NUMBERS'), findsOneWidget);
      // v3: the charts, zones and load are one level down, under Trends.
      expect(find.text('Time in zones'), findsNothing);
      for (final s in [
        'All your numbers',
        'Long trends',
        'Calendar',
        'Baselines',
        'Blood tests',
      ]) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.byTooltip('Back'), findsNothing);
      await teardown(t, db);
    });

    testWidgets('Coach at large text: no overflow', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      t.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await render(t, db, const CoachScreen(standalone: true), h: 3600);
      await teardown(t, db);
    });
  });

  group('Longevity', () {
    for (final b in Brightness.values) {
      testWidgets('hero, levers and contributors (${b.name})', (t) async {
        final db = (await t.runAsync(() async {
          final d = await seededDb(days: 30);
          await updateLongevity(d);
          return d;
        }))!;
        await render(t, db, const LongevityScreen(), b: b, h: 3200);
        expect(find.text('WHAT SHAPES IT'), findsOneWidget);
        expect(find.text('HEALTH DETAILS'), findsOneWidget);
        expect(find.textContaining('% confidence'), findsOneWidget);
        expect(find.textContaining('Likely '), findsOneWidget);
        expect(find.text('Activity'), findsOneWidget);
        expect(find.text('Blood tests'), findsOneWidget);
        // Trends has its own tab now.
        expect(find.text('Trends'), findsNothing);
        await teardown(t, db);
      });
    }

    testWidgets('since last week card', (t) async {
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 40);
        await updateLongevity(d);
        final last = (await d.longevitySince(DateTime(2000))).last;
        final ago = DateTime.now().subtract(const Duration(days: 7));
        await d.putLongevity(
          LongevityCompanion.insert(
            date: dateKey(ago),
            tempoAge: last.tempoAge + .8,
            realAge: last.realAge,
            calibrating: false,
            contributors: '[]',
            algoVersion: longevityAlgo,
          ),
        );
        return d;
      }))!;
      await render(t, db, const LongevityScreen(), h: 3600);
      expect(find.text('SINCE LAST WEEK'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('focus card shows the week and progress', (t) async {
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 30);
        await updateLongevity(d);
        await setFocus(d, sc.Lever.strength);
        return d;
      }))!;
      await render(t, db, const LongevityScreen(), h: 3200);
      expect(find.text('YOUR FOCUS'), findsOneWidget);
      expect(find.text('Week 1 of 8'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('large text: no overflow', (t) async {
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 30);
        await updateLongevity(d);
        return d;
      }))!;
      t.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await render(t, db, const LongevityScreen(), h: 4000);
      await teardown(t, db);
    });
  });

  group('Today states', () {
    testWidgets('morning: check-in, the call, rings and the plan', (t) async {
      final db = (await t.runAsync(() async {
        final db = await seededDb(days: 30);
        // Still to do: the seeded 08:05 walk would complete some plans.
        await planToday(db, 'strength_full');
        return db;
      }))!;
      await render(t, db, const TodayScreen(), h: 2600);
      expect(find.text('MORNING CHECK-IN'), findsOneWidget);
      expect(find.text('RECOVERY'), findsOneWidget);
      expect(find.text('STRAIN'), findsOneWidget);
      expect(find.text('SLEEP'), findsOneWidget);
      // Charts moved to Health; Today leads with the decision.
      expect(find.text('Time in zones'), findsNothing);
      // v3 (0.4.0): the call under the rings; tonight's bedtime moved to
      // the evening's Tonight card.
      expect(find.text('TODAY’S CALL'), findsOneWidget);
      expect(find.byKey(const ValueKey('call-word')), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('day: progress against the target', (t) async {
      testHour = 14;
      addTearDown(() => testHour = 9);
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      await render(t, db, const TodayScreen(), h: 2600);
      // Strain against its target lives under the rings; the day-so-far
      // timeline left Today in 0.6.1 (too crowded).
      expect(find.text('YOUR DAY SO FAR'), findsNothing);
      expect(find.text('STRAIN'), findsOneWidget);
      expect(find.text('EFFORT'), findsNothing);
      // How you feel is a morning question; the journal can still wait.
      expect(find.text('How do you feel?'), findsNothing);
      await teardown(t, db);
    });

    testWidgets('evening: tonight leads', (t) async {
      testHour = 22;
      addTearDown(() => testHour = 9);
      final db = (await t.runAsync(() => seededDb(days: 30)))!;
      await render(t, db, const TodayScreen(), h: 2600);
      // The title stays "Today"; v3 keeps the rings on top and tonight
      // right under them.
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('TONIGHT'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('TONIGHT')).dy,
        greaterThan(t.getTopLeft(find.text('RECOVERY')).dy),
      );
      expect(find.text('YOUR DAY'), findsNothing);
      await teardown(t, db);
    });

    testWidgets('first day: welcome line and what Tempo is learning', (
      t,
    ) async {
      final fresh = (await t.runAsync(emptyPaired))!;
      await render(t, fresh, const TodayScreen());
      expect(find.text('WHAT TEMPO IS LEARNING'), findsOneWidget);
      expect(find.textContaining('Welcome to Tempo.'), findsOneWidget);
      await teardown(t, fresh);
    });

    testWidgets('calibrating: n of 14', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 5)))!;
      await render(t, db, const TodayScreen());
      expect(find.textContaining('of 14'), findsWidgets);
      // Said once, in the ring; the legend says "Learning", not 5/14 again.
      expect(find.text('Learning'), findsOneWidget);
      expect(find.textContaining('to go'), findsWidgets);
      await teardown(t, db);
    });

    testWidgets('not paired: connect line and pair banner', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3, paired: false)))!;
      await render(t, db, const TodayScreen());
      expect(find.text('No band paired'), findsOneWidget);
      expect(find.textContaining('Connect your band'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('no permission: allow banner', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3)))!;
      await render(
        t,
        db,
        const TodayScreen(),
        adapter: BluetoothAdapterState.unauthorized,
      );
      expect(find.text('Bluetooth access needed'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('sync failed: says where it stopped, one action', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3)))!;
      await render(
        t,
        db,
        const TodayScreen(),
        sync: const SyncStatus(problem: SyncProblem.failed, failedPct: 41),
      );
      expect(find.text('Sync didn’t finish'), findsOneWidget);
      expect(find.textContaining('41%'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await teardown(t, db);
    });

    testWidgets('syncing: only the header pill says so', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3)))!;
      await render(
        t,
        db,
        const TodayScreen(),
        sync: const SyncStatus(running: true, read: 312, total: 504),
      );
      expect(find.text('Syncing…'), findsOneWidget);
      expect(find.textContaining('Reading band'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await teardown(t, db);
    });

    testWidgets('stale: hedges and offers Sync', (t) async {
      final db = (await t.runAsync(() async {
        final d = await seededDb(days: 20);
        await d.putSetting(
          Keys.lastSync,
          DateTime.now().subtract(const Duration(hours: 14)).toIso8601String(),
        );
        return d;
      }))!;
      await render(t, db, const TodayScreen());
      expect(find.text('Scores are 14 hours old'), findsOneWidget);
      expect(find.textContaining('Yesterday’s data'), findsOneWidget);
      await teardown(t, db);
    });
  });

  testWidgets('cardio load while learning says how many worn days', (t) async {
    final db = (await t.runAsync(() => seededDb(days: 8)))!;
    await render(t, db, const CardioLoadScreen());
    expect(find.textContaining('You have '), findsOneWidget);
    expect(find.textContaining('So far: '), findsOneWidget);
    await teardown(t, db);
  });

  group('Live workout', () {
    LiveState state(
      LivePhase p, {
      bool guided = true,
      sc.Sport sport = sc.Sport.running,
    }) => LiveState(
      phase: p,
      sport: sport,
      title: guided ? 'Threshold intervals' : 'Running · open session',
      plan: guided ? sc.sessionTemplate('threshold_run') : null,
      bpm: 158,
      elapsed: const Duration(minutes: 16, seconds: 48),
      trimp: 40,
      zoneSeconds: const [240, 540, 180, 60, 0],
      noSignalSeconds: 90,
      trace: [for (var t = 0; t < 600; t++) (408 + t, 120 + t ~/ 15)],
      hrMax: 186,
      dayTrimpBefore: 60,
      target: const sc.StrainTarget(13, 16),
      startedAt: DateTime.now(),
      workoutId: 1,
      avgHr: 142,
      maxHr: 171,
    );

    for (final (name, s, expectText) in [
      ('guided', state(LivePhase.live), 'Rep 2 of 5'),
      (
        'open session',
        state(LivePhase.live, guided: false),
        'Z4 149–167 · Z5 at 168',
      ),
      // Rides keep the card stack with the zone split and the trace.
      (
        'no-signal column',
        state(LivePhase.live, guided: false, sport: sc.Sport.cycling),
        'No HR',
      ),
      (
        'heart-rate trace',
        state(LivePhase.live, guided: false, sport: sc.Sport.cycling),
        'Heart rate · last 15′'.toUpperCase(),
      ),
      ('paused', state(LivePhase.paused), 'Paused · 16:48'),
      (
        'open walk: route first, steps and the strain row',
        state(
          LivePhase.live,
          guided: false,
          sport: sc.Sport.walking,
        ).copyWith(steps: 3052, distanceM: 2080, gps: GpsState.on),
        'Steps',
      ),
      (
        'open walk: strain against the target',
        state(LivePhase.live, guided: false, sport: sc.Sport.walking),
        'Strain',
      ),
      (
        'guided run: the rep counts down',
        state(LivePhase.live),
        'left of 3:00',
      ),
      (
        'guided walk: brisk blocks',
        state(LivePhase.live, sport: sc.Sport.walking),
        'Brisk 2 of 5',
      ),
      (
        'strength logs in place',
        state(LivePhase.live, guided: false, sport: sc.Sport.strength),
        'Add exercise',
      ),
      ('summary', state(LivePhase.ended), 'How hard did that feel?'),
      (
        'distance and pace on a run',
        state(LivePhase.live, guided: false).copyWith(
          distanceM: 3420,
          distanceSource: DistanceSource.gps,
          paceNow: () => 372,
          paceAvg: () => 390,
          splits: const [395, 380, 388],
          gps: GpsState.on,
          gpsAccuracyM: 6,
          elevationGainM: 42,
          route: [
            for (var i = 0; i < 60; i++) (x: i * 20.0, y: (i % 10) * 15.0),
          ],
        ),
        'Pace now',
      ),
      (
        'walk with location off in Health mode',
        LiveState(
          phase: LivePhase.live,
          sport: sc.Sport.walking,
          title: 'Walking · open session',
          timerOnly: true,
          gps: GpsState.denied,
          startedAt: DateTime.now(),
        ),
        'Allow location for Tempo in Settings to see distance and pace.',
      ),
      (
        'summary with distance',
        state(LivePhase.ended)
            .copyWith(distanceM: 5000, paceAvg: () => 360, steps: 5400),
        'Avg pace',
      ),
    ]) {
      testWidgets(name, (t) async {
        final db = (await t.runAsync(() => seededDb(days: 3)))!;
        // Tall enough that a run's route card doesn't push the heart-rate
        // card out of the list's built range.
        t.view.physicalSize = const Size(390, 1600);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              dbProvider.overrideWithValue(db),
              liveSessionProvider.overrideWith(() => _FixedLive(s)),
            ],
            child: MaterialApp(
              theme: tempoTheme(Brightness.dark),
              home: const LiveWorkoutScreen(),
            ),
          ),
        );
        await settle(t, frames: 10);
        expect(t.takeException(), isNull);
        expect(find.text(expectText), findsOneWidget);
        await teardown(t, db);
      });
    }

    testWidgets('dragging the sheet down grows the route with it', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3)))!;
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = state(LivePhase.live, guided: false).copyWith(
        distanceM: 3420,
        gps: GpsState.on,
        route: [for (var i = 0; i < 60; i++) (x: i * 20.0, y: (i % 10) * 15.0)],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(db),
            liveSessionProvider.overrideWith(() => _FixedLive(s)),
          ],
          child: MaterialApp(
            theme: tempoTheme(Brightness.dark),
            home: const LiveWorkoutScreen(),
          ),
        ),
      );
      await settle(t, frames: 10);
      final map = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is RoutePainter,
      );
      final before = t.getSize(map).height;
      final chipBefore = t.getTopLeft(find.byType(GpsChip)).dy;
      // Mid-drag: the route has already grown, not jumped at the end.
      final g = await t.startGesture(t.getCenter(find.text('Distance')));
      await g.moveBy(const Offset(0, 60));
      await t.pump();
      await g.moveBy(const Offset(0, 60));
      await t.pump();
      final mid = t.getSize(map).height;
      expect(mid, greaterThan(before + 80));
      expect(t.getTopLeft(find.byType(GpsChip)).dy, greaterThan(chipBefore));
      await g.up();
      await settle(t, frames: 30);
      expect(t.takeException(), isNull);
      await teardown(t, db);
    });

    testWidgets('End needs a hold; a tap only shows the hint', (t) async {
      final db = (await t.runAsync(() => seededDb(days: 3)))!;
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final live = _CountingLive(state(LivePhase.live, guided: false));
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(db),
            liveSessionProvider.overrideWith(() => live),
          ],
          child: MaterialApp(
            theme: tempoTheme(Brightness.dark),
            home: const LiveWorkoutScreen(),
          ),
        ),
      );
      await settle(t, frames: 5);
      await t.tap(find.text('Hold to end'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Hold a second'), findsOneWidget);
      expect(live.ends, 0);

      final g = await t.startGesture(t.getCenter(find.text('Hold a second')));
      await t.pump(); // the ticker's first frame sets its start time
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Keep holding'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 700));
      await g.up();
      await t.pump();
      expect(live.ends, 1);
      await t.pump(const Duration(seconds: 3));
      await teardown(t, db);
    });
  });
}

class _FixedLive extends LiveSession {
  _FixedLive(this.s);
  final LiveState s;
  @override
  LiveState? build() => s;
}

class _CountingLive extends _FixedLive {
  _CountingLive(super.s);
  int ends = 0;
  @override
  Future<int?> end() async {
    ends++;
    return null;
  }
}
