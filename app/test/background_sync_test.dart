import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/background.dart';
import 'package:tempo/src/core/background_guard.dart';
import 'package:tempo/src/core/data_source.dart';
import 'package:tempo/src/core/profile.dart' show Keys;
import 'package:tempo/src/screens/background_sync.dart';

import 'support/harness.dart';

/// 0.14.0: background runs are recorded, the widgets refresh after every
/// run, the battery ask comes back, and Sync health shows it all.
void main() {
  final now = DateTime(2026, 11, 29, 9);
  BackgroundRun run(
    int hoursAgo,
    BackgroundOutcome o, [
    BackgroundTrigger? t,
  ]) => BackgroundRun(
    now.subtract(Duration(hours: hoursAgo)),
    t ?? BackgroundTrigger.schedule,
    o,
  );

  group('batteryAskDue', () {
    test('first time', () {
      expect(batteryAskDue(asked: false, now: now), isTrue);
    });
    test('asked before 0.14.0 (no date): due once more', () {
      expect(batteryAskDue(asked: true, now: now), isTrue);
    });
    test('14 days apart', () {
      final at = now.subtract(const Duration(days: 13));
      expect(batteryAskDue(asked: true, count: 1, at: at, now: now), isFalse);
      expect(
        batteryAskDue(
          asked: true,
          count: 2,
          at: now.subtract(const Duration(days: 14)),
          now: now,
        ),
        isTrue,
      );
    });
    test('three asks at most', () {
      expect(
        batteryAskDue(
          asked: true,
          count: 3,
          at: now.subtract(const Duration(days: 60)),
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('backgroundSummary', () {
    test('no runs', () {
      expect(backgroundSummary(const [], now).$1, 'No background runs yet');
    });
    test('recent runs count the last 24 h', () {
      final (title, sub) = backgroundSummary([
        run(1, BackgroundOutcome.ok, BackgroundTrigger.health),
        run(2, BackgroundOutcome.locked),
        run(30, BackgroundOutcome.ok),
      ], now);
      expect(title, contains('synced'));
      expect(sub, contains('2 runs in the last 24 h, 1 synced'));
      expect(sub, contains('Health had new data'));
    });
    test('a long quiet spell points at the checks', () {
      final (_, sub) = backgroundSummary([run(9, BackgroundOutcome.ok)], now);
      expect(sub, contains('checks below'));
    });
  });

  test('BackgroundRun JSON round trip, junk skipped', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await db.putSetting(
      Keys.backgroundRuns,
      jsonEncode([
        run(1, BackgroundOutcome.busy).toJson(),
        {'at': 'nope'},
        42,
      ]),
    );
    final runs = await loadBackgroundRuns(db);
    expect(runs, hasLength(1));
    expect(runs.single.outcome, BackgroundOutcome.busy);
    expect(runs.single.trigger, BackgroundTrigger.schedule);
  });

  test('a failed band run is recorded and still returns', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await saveDataSource(db, DataSource.band);
    // No band paired: the sync fails before touching the radio.
    final ok = await runBackgroundSync(
      db,
      trigger: BackgroundTrigger.schedule,
      bandRetryAfter: Duration.zero,
    );
    expect(ok, isFalse);
    final runs = await loadBackgroundRuns(db);
    expect(runs.single.outcome, BackgroundOutcome.failed);
    expect(runs.single.trigger, BackgroundTrigger.schedule);
  });

  testWidgets('Sync health card: last run and the Android checks', (t) async {
    final db = TempoDb(NativeDatabase.memory());
    await t.pumpWidget(
      harness(
        db,
        ProviderScope(
          overrides: [
            backgroundSyncProvider.overrideWith(
              (ref) async => BackgroundSyncState(
                runs: [
                  BackgroundRun(
                    DateTime.now().subtract(const Duration(minutes: 20)),
                    BackgroundTrigger.schedule,
                    BackgroundOutcome.ok,
                  ),
                ],
                source: DataSource.healthConnect,
                android: true,
                batteryExempt: false,
                healthConnectBackground: false,
              ),
            ),
          ],
          child: Scaffold(
            body: ListView(children: const [BackgroundSyncCard()]),
          ),
        ),
      ),
    );
    await settle(t, frames: 5);
    expect(find.byKey(const ValueKey('background-sync')), findsOneWidget);
    expect(find.textContaining('Last ran'), findsOneWidget);
    expect(find.text('Battery optimisation'), findsOneWidget);
    expect(find.text('Restricted'), findsOneWidget);
    expect(find.text('Health Connect background reads'), findsOneWidget);
    expect(find.text('Background App Refresh'), findsNothing);
    await teardown(t, db);
  });
}
