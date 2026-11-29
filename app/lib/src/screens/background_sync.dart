import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/background.dart';
import '../core/background_guard.dart';
import '../core/data_source.dart';
import '../core/demo.dart' show healthReader;
import '../core/format.dart';
import '../core/health_delivery.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';

/// What the Background sync card shows (0.14.0).
class BackgroundSyncState {
  const BackgroundSyncState({
    required this.runs,
    required this.source,
    this.android = false,
    this.ios = false,
    this.batteryExempt = true,
    this.healthConnectBackground,
    this.refresh,
    this.healthWake = false,
  });
  final List<BackgroundRun> runs;
  final DataSource source;
  final bool android, ios;

  /// Android battery optimisation left off for Tempo.
  final bool batteryExempt;

  /// Health Connect's "read in the background" permission; null when it
  /// doesn't apply.
  final bool? healthConnectBackground;

  /// iOS Background App Refresh; null when it doesn't apply.
  final bool? refresh;

  /// iOS: Apple Health wakes Tempo when it has new data.
  final bool healthWake;
}

final backgroundSyncProvider = FutureProvider<BackgroundSyncState>((ref) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  final source = await loadDataSource(db);
  bool? hc;
  if (source == DataSource.healthConnect) {
    try {
      hc = await healthReader().canReadInBackground();
    } catch (_) {}
  }
  return BackgroundSyncState(
    runs: await loadBackgroundRuns(db),
    source: source,
    android: Platform.isAndroid,
    ios: Platform.isIOS,
    batteryExempt: await BackgroundGuard.batteryExempt,
    healthConnectBackground: hc,
    refresh: await HealthDelivery.backgroundRefresh(),
    healthWake: await HealthDelivery.enabled,
  );
});

String outcomeWord(BackgroundOutcome o) => switch (o) {
  BackgroundOutcome.ok => 'synced',
  BackgroundOutcome.skipped => 'background reads not allowed',
  BackgroundOutcome.locked => 'phone was locked',
  BackgroundOutcome.busy => 'another sync was running',
  BackgroundOutcome.noAccess => 'no access to Health',
  BackgroundOutcome.failed => 'didn’t finish',
};

String triggerWord(BackgroundTrigger t) => switch (t) {
  BackgroundTrigger.schedule => 'hourly run',
  BackgroundTrigger.health => 'Health had new data',
  BackgroundTrigger.manual => 'run by hand',
};

/// The card's headline and line under it, from the recorded runs.
(String, String) backgroundSummary(List<BackgroundRun> runs, DateTime now) {
  if (runs.isEmpty) {
    return (
      'No background runs yet',
      'The first one comes within a few hours, when the phone allows it.',
    );
  }
  final last = runs.first;
  final day = now.subtract(const Duration(hours: 24));
  final inDay = runs.where((r) => r.at.isAfter(day)).toList();
  final ok = inDay.where((r) => r.outcome == BackgroundOutcome.ok).length;
  final when = now.difference(last.at) < const Duration(hours: 20)
      ? clockOf(last.at)
      : '${dm(last.at)} ${clockOf(last.at)}';
  final title = 'Last ran $when · ${outcomeWord(last.outcome)}';
  final count = inDay.isEmpty
      ? 'None in the last 24 h'
      : '${inDay.length} ${inDay.length == 1 ? 'run' : 'runs'} in the last 24 h, $ok synced';
  final stale = now.difference(last.at) > const Duration(hours: 6);
  return (
    title,
    stale
        ? '$count. The phone hasn’t let Tempo run for a while; the checks below help.'
        : '$count · ${triggerWord(last.trigger)}.',
  );
}

/// You → Sync health: when Tempo last synced in the background, and each
/// setting that stops it, with a tap to fix.
class BackgroundSyncCard extends ConsumerWidget {
  const BackgroundSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(backgroundSyncProvider).value;
    if (b == null) return const SizedBox.shrink();
    final c = context.c;
    final (title, sub) = backgroundSummary(b.runs, DateTime.now());
    void again() => ref.invalidate(backgroundSyncProvider);
    final rows = <Widget>[
      ListRow(title, sub: sub, chevron: false),
      if (b.android && b.source != DataSource.appleHealth)
        ListRow(
          'Battery optimisation',
          sub: b.batteryExempt
              ? 'Tempo may run in the background'
              : 'Can stop background syncs. Tap to allow.',
          value: b.batteryExempt ? 'Allowed' : 'Restricted',
          chevron: !b.batteryExempt,
          onTap: b.batteryExempt
              ? null
              : () async {
                  await BackgroundGuard.requestBatteryExemption();
                  again();
                },
        ),
      if (b.healthConnectBackground != null)
        ListRow(
          'Health Connect background reads',
          sub: b.healthConnectBackground! ? 'Allowed' : 'Without it, Health Connect is read only while Tempo is open. Tap to allow.',
          value: b.healthConnectBackground! ? 'On' : 'Off',
          chevron: !b.healthConnectBackground!,
          onTap: b.healthConnectBackground!
              ? null
              : () async {
                  try {
                    await healthReader().connect();
                  } catch (_) {}
                  again();
                },
        ),
      if (b.refresh != null)
        ListRow(
          'Background App Refresh',
          sub: b.refresh!
              ? 'iOS may run Tempo about hourly; it decides when'
              : 'Off, or Low Power Mode is on. Tap for Settings.',
          value: b.refresh! ? 'On' : 'Off',
          chevron: !b.refresh!,
          onTap: b.refresh!
              ? null
              : () => launchUrl(Uri.parse('app-settings:')),
        ),
      if (b.ios && b.source == DataSource.appleHealth)
        ListRow(
          'Wake on new Health data',
          sub: b.healthWake
              ? 'Apple Health wakes Tempo when your watch adds sleep, workouts or heart rate'
              : 'Tap to turn on',
          value: b.healthWake ? 'On' : 'Off',
          chevron: !b.healthWake,
          onTap: b.healthWake
              ? null
              : () async {
                  await HealthDelivery.setEnabled(true);
                  again();
                },
        ),
    ];
    return Section(
      title: 'Background sync',
      child: Column(
        key: const ValueKey('background-sync'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardList(children: rows),
          const SizedBox(height: 8),
          Text(
            b.ios
                ? 'Tempo asks iOS to sync about every hour, and Apple Health wakes it when there’s new data. Health can’t be read while the phone is locked, so a night’s data often lands when you first unlock. Swiping Tempo away stops background runs until you open it.'
                : 'Tempo asks Android to sync every hour. Power saving and some phone makers’ own app killers can hold it back; widgets refresh after every run.',
            style: TempoType.caption.c(c.text3),
          ),
        ],
      ),
    );
  }
}
