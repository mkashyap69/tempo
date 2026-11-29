import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:store/store.dart' show TempoDb;
import 'package:workmanager/workmanager.dart';

import '../screens/highlight.dart' show todayHighlightProvider;
import '../state/providers.dart' show dbProvider;
import 'band_link.dart';
import 'coach_notifier.dart';
import 'data_source.dart';
import 'db.dart';
import 'health_sync.dart';
import 'profile.dart' show Keys;
import 'home_widgets.dart';
import 'sync_service.dart';

const _syncTask = 'tempo.sync';

/// How often the OS is asked to run the sync. Android keeps to it within
/// its idle rules; iOS treats it as "no sooner than" and decides itself.
const backgroundEvery = Duration(hours: 1);

/// Entry point for WorkManager (Android) / BGTaskScheduler (iOS) runs.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, _) => _headless(BackgroundTrigger.schedule));
}

/// Entry point for iOS HealthKit background delivery: Apple Health has new
/// data (ios/Runner/HealthDelivery.swift starts a headless engine here and
/// waits for "done", 25 s at most).
@pragma('vm:entry-point')
Future<void> healthDeliveryMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await _headless(BackgroundTrigger.health);
  } finally {
    try {
      await const MethodChannel('tempo/health_delivery_run')
          .invokeMethod<void>('done');
    } catch (_) {}
  }
}

Future<bool> _headless(BackgroundTrigger trigger) async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = openDb();
  // Today's insight for the quiet insight notification (N2): the same
  // pick Today would show, from a provider container on this database.
  final container = ProviderContainer(
    overrides: [dbProvider.overrideWithValue(db)],
  );
  CoachNotifier.insightPicker = (_) async {
    final h = await container
        .read(todayHighlightProvider.future)
        .timeout(const Duration(seconds: 20));
    return h == null ? null : (h.title, h.body);
  };
  try {
    return await runBackgroundSync(db, trigger: trigger);
  } finally {
    CoachNotifier.insightPicker = null;
    container.dispose();
    await db.close();
  }
}

/// What started a background run.
enum BackgroundTrigger { schedule, health, manual }

/// How a background run ended, for You → Sync health.
enum BackgroundOutcome { ok, skipped, locked, busy, noAccess, failed }

class BackgroundRun {
  const BackgroundRun(this.at, this.trigger, this.outcome);
  final DateTime at;
  final BackgroundTrigger trigger;
  final BackgroundOutcome outcome;

  Map<String, Object> toJson() => {
    'at': at.toIso8601String(),
    't': trigger.name,
    'o': outcome.name,
  };

  static BackgroundRun? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final t = BackgroundTrigger.values.where((v) => v.name == j['t']);
    final o = BackgroundOutcome.values.where((v) => v.name == j['o']);
    if (at == null || t.isEmpty || o.isEmpty) return null;
    return BackgroundRun(at, t.first, o.first);
  }
}

/// The last background runs, newest first.
Future<List<BackgroundRun>> loadBackgroundRuns(TempoDb db) async {
  try {
    final j = jsonDecode(await db.setting(Keys.backgroundRuns) ?? '[]');
    return [
      for (final e in j as List)
        ?BackgroundRun.fromJson(e),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> _record(TempoDb db, BackgroundRun r) async {
  try {
    final runs = [r, ...await loadBackgroundRuns(db)].take(40);
    await db.putSetting(
      Keys.backgroundRuns,
      jsonEncode([for (final x in runs) x.toJson()]),
    );
  } catch (_) {}
}

/// One background run: what the OS calls every hour or so, what Apple
/// Health's new-data wake-up calls (iOS), and what You → Developer runs on
/// demand. False asks WorkManager to retry. Every run is recorded, and the
/// widgets are rebuilt even when nothing was read, so a new day shows.
Future<bool> runBackgroundSync(
  TempoDb db, {
  BackgroundTrigger trigger = BackgroundTrigger.manual,
  Duration bandRetryAfter = const Duration(seconds: 8),
}) async {
  var outcome = BackgroundOutcome.failed;
  var synced = false;
  try {
    if ((await loadDataSource(db)).isHealth) {
      final r = await HealthSyncService(db, background: true).run();
      if (r.skipped) {
        outcome = BackgroundOutcome.skipped;
      } else {
        await afterSync(db);
        synced = true;
        outcome = BackgroundOutcome.ok;
      }
      return true;
    }
    await _bandSync(db, bandRetryAfter);
    await afterSync(db);
    synced = true;
    outcome = BackgroundOutcome.ok;
    return true;
  } on BandBusyException {
    outcome = BackgroundOutcome.busy;
    return true; // a foreground sync holds the band; do not stack retries
  } on HealthBusyException {
    outcome = BackgroundOutcome.busy;
    return true;
  } on HealthAccessException {
    outcome = BackgroundOutcome.noAccess;
    return true; // needs the user; retrying won't help
  } on HealthUnreadableException {
    outcome = BackgroundOutcome.locked;
    return true; // phone locked (iOS); the next unlock or open reads it
  } catch (e) {
    debugPrint('background sync failed: $e');
    return false; // WorkManager retries with backoff
  } finally {
    await _record(db, BackgroundRun(DateTime.now(), trigger, outcome));
    if (!synced) {
      try {
        await refreshWidgets(db);
      } catch (e) {
        debugPrint('widgets: $e');
      }
    }
  }
}

/// The band in the background: one more try when it couldn't be reached
/// (out of range for a moment, or another app holding it), on Android
/// only, where the run isn't cut off at 30 s.
Future<void> _bandSync(TempoDb db, Duration retryAfter) async {
  try {
    await SyncService(db).run(wait: const Duration(seconds: 2));
  } on BandBusyException {
    rethrow;
  } catch (_) {
    final err = await db.setting(Keys.lastError) ?? '';
    if (!Platform.isAndroid || !err.startsWith('disconnected')) rethrow;
    await Future<void>.delayed(retryAfter);
    await SyncService(db).run(wait: const Duration(seconds: 2));
  }
}

/// Registers the periodic sync (band or Health, whichever is the source).
/// Android: WorkManager every hour; `update` moves installs that had the
/// old 3-hour schedule onto this one. iOS: a background-refresh task no
/// sooner than an hour apart (iOS decides when, if ever, it runs), plus
/// Apple Health's new-data wake-up (HealthDelivery).
Future<void> scheduleBackgroundSync() async {
  await Workmanager().initialize(backgroundDispatcher);
  if (Platform.isAndroid) {
    await Workmanager().registerPeriodicTask(
      _syncTask,
      _syncTask,
      frequency: backgroundEvery,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.notRequired),
    );
  } else if (Platform.isIOS) {
    await Workmanager().registerPeriodicTask(
      _syncTask,
      _syncTask,
      frequency: backgroundEvery,
    );
  }
}
