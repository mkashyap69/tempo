import 'dart:io';

import 'package:band_ble/band_ble.dart' show SettingsCommands;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:share_plus/share_plus.dart';

import '../core/background.dart' show runBackgroundSync;
import '../core/band_link.dart';
import '../core/battery.dart';
import '../core/data_source.dart';
import '../core/export.dart';
import '../core/format.dart';
import '../core/health_sync.dart' show rereadHealth;
import '../core/home_widgets.dart';
import '../core/background_guard.dart';
import '../core/key_store.dart';
import '../core/limit.dart';
import '../core/minutes.dart' show firstDataMinute;
import '../core/notifications.dart';
import '../core/pause.dart';
import '../core/profile.dart';
import '../core/coach_service.dart' show CoachService;
import '../core/score_service.dart';
import '../core/sync_service.dart';
import '../core/today.dart';
import '../core/weather.dart' show setWeather;
import '../design/air.dart' show AirHeadline;
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'backups.dart';
import 'band_explorer.dart';
import 'coach.dart' show CoachTab, openCoachAt;
import 'coach_settings.dart';
import 'food.dart';
import 'background_sync.dart' show backgroundSyncProvider;
import 'balance.dart' show BalanceScreen, SeasonsScreen, seasonsProvider;
import 'checkups.dart' show CheckupsScreen, checkupsProvider;
import '../core/checkups.dart' show dueCount;
import 'focus.dart' show FocusDetailScreen, FocusPickScreen, focusViewProvider;
import 'goal.dart' show goalTitle, goalViewProvider;
import 'journal.dart' show journalProvider;
import 'data_health.dart';
import 'data_sources.dart';
import 'health_check.dart';
import 'journal_customise.dart';
import 'feedback.dart';
import 'learn.dart';
import '../core/version.dart';
import 'nav.dart';
import 'privacy.dart';
import 'week_template.dart';
import 'onboarding.dart' show AvailabilityEditor, WorkoutsEditor;
import 'pairing.dart';
import 'score_check.dart';
import 'what_tempo_uses.dart';

final _bandInfoProvider = FutureProvider<Map<String, String?>>((ref) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  return {
    for (final k in [
      Keys.battery,
      Keys.firmware,
      Keys.lastSync,
      Keys.morningCall,
      Keys.bedtimeNudge,
      Keys.buzzCues,
      hrIntervalKey,
      deviceNameKey,
      deviceIdKey,
      Keys.sleepAssist,
      Keys.stressMonitor,
      Keys.healthExport,
      Keys.dataSource,
      Keys.healthFound,
    ])
      k: await db.setting(k),
  };
});

/// Things Profile shows that aren't plain settings.
final _profileExtrasProvider =
    FutureProvider<({double? batteryDays, bool batteryExempt, Pause? pause})>((
      ref,
    ) async {
      ref.watch(dbTickProvider);
      final db = ref.watch(dbProvider);
      return (
        batteryDays: batteryDaysLeft(await batteryLog(db)),
        batteryExempt: await BackgroundGuard.batteryExempt,
        pause: activePause(await loadPauses(db)),
      );
    });

/// Runs a band write behind a blocking dialog, then shows the result.
/// A snackbar was easy to miss, so writes looked like dead buttons.
Future<void> bandAction(
  BuildContext context,
  Future<String> Function() body,
) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                'Connecting to the band…',
                style: TempoType.body.c(c.c.text1),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  String message;
  try {
    message = await body();
  } catch (e) {
    message = e is BandBusyException
        ? 'The band is busy with a sync. Try again in a moment.'
        : 'Couldn’t reach the band: $e';
  }
  if (!context.mounted) return;
  Navigator.of(context).pop();
  showTempoToast(context, message);
}

Future<String> writeBandSettings(WidgetRef ref) async {
  final db = ref.read(dbProvider);
  final profile = await loadAppProfile(db);
  if (profile == null) return 'No profile saved yet.';
  final every = int.tryParse(await db.setting(hrIntervalKey) ?? '') ?? 1;
  final link = await BandLink.open(db);
  try {
    final failed = await link.band.configure(
      profile.band,
      hrEveryMinutes: every,
      sleepAssist: await db.setting(Keys.sleepAssist) != '0',
      stress: await db.setting(Keys.stressMonitor) != '0',
      wornLeft: profile.wornLeft,
    );
    return failed.isEmpty
        ? 'Band settings written.'
        : 'Not written: ${failed.join(', ')}';
  } finally {
    await link.close();
  }
}

/// One band write behind [bandAction]; [what] names it in the result.
Future<String> writeBandSetting(
  WidgetRef ref,
  String what,
  Future<void> Function(BandLink link) write,
) async {
  final link = await BandLink.open(ref.read(dbProvider));
  try {
    await write(link);
    return '$what written to the band.';
  } finally {
    await link.close();
  }
}

final _limitProvider = dbQuery((db, _) => limitOn(db, DateTime.now()));

Future<int?> editNumber(
  BuildContext context, {
  required String title,
  required int initial,
  required String suffix,
  required int min,
  required int max,
  String? note,
}) async {
  final ctl = TextEditingController(text: '$initial');
  final r = await showTempoSheet<int>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final v = int.tryParse(ctl.text);
        final ok = v != null && v >= min && v <= max;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: TempoType.titleM.c(ctx.c.text1)),
            const SizedBox(height: 12),
            TempoField(
              controller: ctl,
              suffix: suffix,
              autofocus: true,
              keyboardType: TextInputType.number,
              error: !ok,
              onChanged: (_) => set(() {}),
            ),
            const SizedBox(height: 6),
            Text(
              ok ? (note ?? '') : '⚠ Enter $min–$max.',
              style: TempoType.caption.c(ok ? ctx.c.text2 : ctx.s.recLow),
            ),
            const SizedBox(height: 16),
            TempoButton(
              'Save',
              expand: true,
              onTap: ok ? () => Navigator.pop(ctx, v) : null,
            ),
          ],
        );
      },
    ),
  );
  ctl.dispose();
  return r;
}

/// Profile → Advanced and Data health: replace stored band history with a
/// fresh download (see SyncService.redownload).
Future<void> redownloadHistory(BuildContext context, WidgetRef ref) async {
  final ok = await confirmSheet(
    context,
    title: 'Re-download band history?',
    body: 'Tempo fetches the activity your band still holds and replaces only the days it gets back. Use it if sleep or activity times look shifted. Anything the band doesn’t send again stays as it is.',
    action: 'Re-download',
  );
  if (!ok || !context.mounted) return;
  await bandAction(
    context,
    () => SyncService(ref.read(dbProvider)).redownload(),
  );
}

/// Which page of You: the main page, or one of its sub-pages.
enum YouSection {
  main,
  about,
  band,
  developer,
  goals,
  training,
  coach,
  data,
  privacy,
  help,
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.section = YouSection.main});

  /// v3 (0.20.0): About you, Band settings and Developer are sub-pages.
  final YouSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(profileProvider).value;
    final info = ref.watch(_bandInfoProvider).value;
    final extras = ref.watch(_profileExtrasProvider).value;
    final sync = ref.watch(syncProvider);
    final mode = ref.watch(settingProvider(Keys.theme)).value ?? 'dark';
    final weatherOn = ref.watch(settingProvider(Keys.weather)).value == '1';
    final dev = ref.watch(settingProvider(Keys.devMode)).value == '1';
    final c = context.c;
    if (p == null || info == null) return Scaffold(backgroundColor: c.bg);
    final db = ref.read(dbProvider);
    final source = resolveDataSource(info[Keys.dataSource]);
    final health = source.isHealth;
    final paired = (info[deviceIdKey] ?? '').isNotEmpty;
    final lastSync = info[Keys.lastSync] == null
        ? null
        : DateTime.tryParse(info[Keys.lastSync]!);
    final connected =
        (paired || health) &&
        sync.problem == SyncProblem.none &&
        lastSync != null &&
        DateTime.now().difference(lastSync).inHours < 12;
    final hrEvery = int.tryParse(info[hrIntervalKey] ?? '') ?? 1;
    final buzz = (info[Keys.buzzCues] ?? '1') == '1';
    final morning = info[Keys.morningCall] ?? '07:00';
    final nudge = info[Keys.bedtimeNudge] ?? '45';
    final sleepAssist = info[Keys.sleepAssist] != '0';
    final stressOn = info[Keys.stressMonitor] != '0';
    final pause = extras?.pause;
    final limit = ref.watch(_limitProvider).value ?? sc.TrainingLimit.none;
    // v3 (0.20.0) row values.
    final goal = ref.watch(goalViewProvider).value?.block;
    final focus = ref.watch(focusViewProvider).value;
    final seasons = ref.watch(seasonsProvider).value ?? const <sc.Season>[];
    final due = dueCount(ref.watch(checkupsProvider).value ?? const []);
    final bgRuns = ref.watch(backgroundSyncProvider).value?.runs;
    final bgLast = bgRuns == null || bgRuns.isEmpty ? null : bgRuns.first;
    final cap =
        int.tryParse(ref.watch(settingProvider(Keys.notifCap)).value ?? '') ??
        1;
    final quiet = parseQuietHours(
      ref.watch(settingProvider(Keys.quietHours)).value,
    );
    final asked = ref.watch(journalProvider).value?.config.asked.length;

    Future<void> save(Profile next) async {
      await saveAppProfile(db, next);
      ref.invalidate(profileProvider);
    }

    String height() => p.metric
        ? '${p.heightCm} cm'
        : '${(p.heightCm / 30.48).floor()}′${((p.heightCm / 2.54) % 12).round()}″';
    String weight() => p.metric
        ? '${p.weightKg.round()} kg'
        : '${(p.weightKg * 2.2046).round()} lb';

    Widget group(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Overline(title),
        ),
        const SizedBox(height: 8),
        CardList(children: rows),
      ],
    );

    // v3 (0.20.0): one profile card, then Training, Coach, Your data and
    // the rest; About you, Band settings and Developer are pages of their
    // own built from the same rows ([section]).
    switch (section) {
      case YouSection.about:
        return TempoPage(
          children: [
            const DetailHeader(title: 'About you'),
            CardList(
              children: [
                ListRow(
                  'Age',
                  value: '${p.age}',
                  onTap: () async {
                    final v = await editNumber(
                      context,
                      title: 'Age',
                      initial: p.age,
                      suffix: 'yrs',
                      min: 13,
                      max: 100,
                    );
                    if (v != null) await save(p.copyWith(age: v));
                  },
                ),
                ListRow(
                  'Height · weight',
                  value: '${height()} · ${weight()}',
                  onTap: () async {
                    final h = await editNumber(
                      context,
                      title: 'Height',
                      initial: p.heightCm,
                      suffix: 'cm',
                      min: 120,
                      max: 230,
                    );
                    if (h == null || !context.mounted) return;
                    final w = await editNumber(
                      context,
                      title: 'Weight',
                      initial: p.weightKg.round(),
                      suffix: 'kg',
                      min: 30,
                      max: 250,
                    );
                    if (w != null) {
                      await save(
                        p.copyWith(heightCm: h, weightKg: w.toDouble()),
                      );
                    }
                  },
                ),
                ListRow(
                  'Max heart rate',
                  value:
                      '${p.effectiveMaxHr} bpm${p.maxHrEstimated ? ' · est.' : ''}',
                  onTap: () async {
                    final v = await editNumber(
                      context,
                      title: 'Max heart rate',
                      initial: p.effectiveMaxHr,
                      suffix: 'bpm',
                      min: 120,
                      max: 230,
                      note:
                          'Estimated from age is ${sc.maxHrFromAge(p.age)}. If you’ve seen higher in a hard effort, use that.',
                    );
                    if (v == null) return;
                    await save(
                      p.copyWith(
                        maxHr: () => v == sc.maxHrFromAge(p.age) ? null : v,
                      ),
                    );
                    final first = await db.firstMinute();
                    if (first != null) {
                      await ScoreService(db).recomputeFrom(first);
                    }
                    if (context.mounted) {
                      showTempoToast(
                        context,
                        'Max HR set; zones and scores updated',
                      );
                    }
                  },
                ),
                ListRow(
                  'Heart-rate zones',
                  sub: p.zonesByReserve
                      ? 'From resting to max HR (Karvonen)'
                      : 'As a share of max HR',
                  value: p.zonesByReserve ? '% of reserve' : '% of max',
                  onTap: () async {
                    await save(p.copyWith(zonesByReserve: !p.zonesByReserve));
                    final first = await db.firstMinute();
                    if (first != null) {
                      await ScoreService(db).recomputeFrom(first);
                    }
                    if (context.mounted) {
                      showTempoToast(context, 'Zones updated');
                    }
                  },
                ),
                ListRow(
                  'Units',
                  value: p.metric ? 'Metric' : 'Imperial',
                  onTap: () => save(p.copyWith(metric: !p.metric)),
                ),
              ],
            ),
          ],
        );
      case YouSection.band:
        return TempoPage(
          children: [
            const DetailHeader(title: 'Band settings'),
            CardList(
              children: [
                ListRow(
                  'Heart rate',
                  value: hrEvery == 1 ? 'Every minute' : 'Every $hrEvery min',
                  onTap: !paired
                      ? null
                      : () async {
                          final m = await pickOption<int>(
                            context,
                            title: 'All-day heart rate',
                            options: SettingsCommands.hrIntervalChoices,
                            label: (m) => m == 1
                                ? 'Every minute (best scores)'
                                : 'Every $m min (longer battery)',
                            selected: hrEvery,
                          );
                          if (m == null || !context.mounted) return;
                          await db.putSetting(hrIntervalKey, '$m');
                          if (context.mounted) {
                            await bandAction(
                              context,
                              () => writeBandSettings(ref),
                            );
                          }
                        },
                ),
                ListRow(
                  'Sleep detection',
                  value: sleepAssist ? 'On · HR-assisted' : 'Motion only',
                  onTap: !paired
                      ? null
                      : () async {
                          final on = await pickOption<bool>(
                            context,
                            title: 'Sleep detection',
                            options: const [true, false],
                            label: (v) => v
                                ? 'HR-assisted · stages incl. REM (best)'
                                : 'Motion only · a little more battery',
                            selected: sleepAssist,
                          );
                          if (on == null ||
                              on == sleepAssist ||
                              !context.mounted) {
                            return;
                          }
                          await bandAction(context, () async {
                            final r = await writeBandSetting(
                              ref,
                              'Sleep detection',
                              (l) => l.band.setSleepAssist(on),
                            );
                            await db.putSetting(
                              Keys.sleepAssist,
                              on ? '1' : '0',
                            );
                            return r;
                          });
                        },
                ),
                ListRow(
                  'Stress monitoring',
                  chevron: false,
                  trailing: TempoSwitch(
                    label: 'Stress monitoring',
                    value: stressOn,
                    onChanged: !paired
                        ? null
                        : (v) => bandAction(context, () async {
                            final r = await writeBandSetting(
                              ref,
                              'Stress monitoring',
                              (l) => l.band.setStressMonitoring(v),
                            );
                            await db.putSetting(
                              Keys.stressMonitor,
                              v ? '1' : '0',
                            );
                            return r;
                          }),
                  ),
                ),
                ListRow(
                  'Worn on',
                  value: p.wornOn,
                  onTap: () async {
                    final w = await pickOption<String>(
                      context,
                      title: 'Worn on',
                      options: const ['Left wrist', 'Right wrist'],
                      label: (s) => s,
                      selected: p.wornOn,
                    );
                    if (w == null || w == p.wornOn) return;
                    await save(p.copyWith(wornOn: w));
                    if (paired && context.mounted) {
                      await bandAction(
                        context,
                        () => writeBandSetting(
                          ref,
                          'Wrist',
                          (l) =>
                              l.band.setWearLocation(left: w != 'Right wrist'),
                        ),
                      );
                    }
                  },
                ),
                ListRow(
                  'Workout buzz cues',
                  chevron: false,
                  trailing: TempoSwitch(
                    label: 'Workout buzz cues',
                    value: buzz,
                    onChanged: (v) =>
                        db.putSetting(Keys.buzzCues, v ? '1' : '0'),
                  ),
                ),
              ],
            ),
          ],
        );
      case YouSection.developer:
        return TempoPage(
          gap: 22,
          children: [
            const DetailHeader(title: 'Developer'),
            group('Advanced', [
              if (!health) ...[
                ListRow(
                  'Rewrite band settings',
                  sub: 'Time, profile, wrist, HR interval, sleep, stress',
                  onTap: !paired
                      ? null
                      : () => bandAction(context, () => writeBandSettings(ref)),
                ),
                ListRow(
                  'Re-download band history',
                  sub: 'Fixes sleep and activity stored at the wrong time',
                  onTap: !paired ? null : () => redownloadHistory(context, ref),
                ),
              ],
              ListRow(
                'Recompute all scores',
                onTap: () async {
                  final first = await firstDataMinute(db);
                  if (first == null) {
                    if (context.mounted) {
                      showTempoToast(context, 'No data yet.');
                    }
                    return;
                  }
                  final n = await ScoreService(db).recomputeFrom(first);
                  if (context.mounted) {
                    showTempoToast(context, 'Recomputed $n days');
                  }
                },
              ),
            ]),
            group('Tools', [
              ListRow(
                'Band explorer',
                sub: health
                    ? 'Needs the Mi Band as the data source'
                    : 'Read-only survey of what your band can share',
                onTap: health || !paired
                    ? null
                    : () => push(context, const BandExplorerScreen()),
              ),
              ListRow(
                'Score check',
                sub: 'How your scores spread and whether they track you',
                onTap: () => push(context, const ScoreCheckScreen()),
              ),
              ListRow(
                'Health data check',
                sub: health
                    ? 'Compares ${source.label} with what Tempo stored'
                    : 'Needs Apple Health or Health Connect as the source',
                onTap: health
                    ? () => push(context, const HealthCheckScreen())
                    : null,
              ),
              if (health)
                ListRow(
                  'Re-read last 90 days',
                  sub: 'Fills anything a read missed; nothing is deleted',
                  onTap: sync.running
                      ? null
                      : () async {
                          final ok = await confirmSheet(
                            context,
                            title: 'Re-read 90 days of ${source.label}?',
                            body: 'Reads everything again from 90 days back. Records Tempo already has are skipped, and every day it covers is rescored. Takes a minute or two.',
                            action: 'Re-read',
                          );
                          if (!ok) return;
                          await rereadHealth(db);
                          final r = await ref
                              .read(syncProvider.notifier)
                              .syncNow();
                          if (context.mounted) {
                            showTempoToast(
                              context,
                              r.message ?? 'Re-read didn’t finish',
                            );
                          }
                        },
                ),
              ListRow(
                'Clear sync error',
                sub: sync.problem == SyncProblem.none
                    ? 'No error showing'
                    : 'Hides the banner until a sync fails again',
                onTap: sync.problem == SyncProblem.none
                    ? null
                    : () => ref.read(syncProvider.notifier).clearProblem(),
              ),
              ListRow(
                'Run background sync now',
                sub: 'The overnight run, started from here',
                onTap: sync.running
                    ? null
                    : () async {
                        final ok = await runBackgroundSync(db);
                        ref.invalidate(backgroundSyncProvider);
                        if (!context.mounted) return;
                        showTempoToast(
                          context,
                          ok
                              ? 'Background run finished · see Sync health'
                              : 'Background run failed · see Sync health',
                        );
                      },
              ),
              ListRow(
                'Send a test notification',
                sub: 'Arrives in 5 seconds',
                onTap: () async {
                  await TempoNotifications.instance.requestPermission();
                  await TempoNotifications.instance.test();
                  if (context.mounted) showTempoToast(context, 'Sent');
                },
              ),
              ListRow(
                'Hide developer settings',
                chevron: false,
                onTap: () => db.putSetting(Keys.devMode, '0'),
              ),
            ]),
          ],
        );
      case YouSection.main:
      case YouSection.goals:
      case YouSection.training:
      case YouSection.coach:
      case YouSection.data:
      case YouSection.privacy:
      case YouSection.help:
        break;
    }

    // You v2 (0.23.0): every row once, then six categories, each a page
    // with its rows in small groups; search finds any row by name.
    final all = <Widget>[
      ListRow(
        'What you’re here for',
        sub: 'Shapes your workouts and how Tempo talks to you. Race goals are in Train → Goal.',
        value: goalLabel(p.goal),
        onTap: () async {
          final g = await pickOption<sc.Goal>(
            context,
            title: 'What brings you to Tempo?',
            options: sc.Goal.values,
            label: goalLabel,
            selected: p.goal,
          );
          if (g != null) await save(p.copyWith(goal: g));
        },
      ),
      ListRow(
        'Goal',
        value: goal == null ? 'Not set' : goalTitle(goal),
        onTap: () => openCoachAt(context, CoachTab.goal),
      ),
      ListRow(
        'Your focus',
        key: const ValueKey('you-focus'),
        value: focus == null
            ? 'Pick one'
            : focus.done
            ? 'time to review'
            : 'day ${focus.day + 1} of ${focus.plan.lengthDays}',
        onTap: () => push(
          context,
          focus == null ? const FocusPickScreen() : const FocusDetailScreen(),
        ),
      ),
      ListRow(
        'Seasons',
        value: seasonWord(seasons),
        onTap: () => push(
          context,
          seasons.isEmpty ? const BalanceScreen() : const SeasonsScreen(),
        ),
      ),
      ListRow(
        'Preferred workouts',
        value:
            [
                  for (final s in sportOrder)
                    if (p.likes.contains(s)) sportLabel(s).toLowerCase(),
                ]
                .join(', ')
                .replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
        onTap: () async {
          final next = await showTempoSheet<Profile>(
            context,
            builder: (ctx) => WorkoutsEditor(profile: p, sheet: true),
          );
          if (next != null) await save(next);
        },
      ),
      ListRow(
        'Daily step goal',
        sub: p.stepGoal == null ? 'Default for your age' : null,
        value: grouped(p.effectiveStepGoal),
        onTap: () async {
          final v = await editNumber(
            context,
            title: 'Daily step goal',
            initial: p.effectiveStepGoal,
            suffix: 'steps',
            min: 1000,
            max: 40000,
            note:
                'Tempo’s default is ${p.age >= 60 ? '6,000' : '8,000'} for your age. The steps tile and the journal’s “Step goal” use this.',
          );
          if (v == null) return;
          final def = p.age >= 60 ? 6000 : 8000;
          await save(p.copyWith(stepGoal: () => v == def ? null : v));
        },
      ),
      ListRow(
        'Availability',
        value: '${p.days.length} days · up to ${p.maxMinutes} min',
        onTap: () async {
          final next = await showTempoSheet<Profile>(
            context,
            builder: (ctx) => AvailabilityEditor(profile: p, sheet: true),
          );
          if (next != null) await save(next);
        },
      ),
      ListRow(
        'Week template',
        sub: 'Long day, lifting days, hard sessions, minutes per day',
        value: templateSummary(p),
        onTap: () async {
          final next = await showTempoSheet<Profile>(
            context,
            builder: (ctx) => WeekTemplateEditor(profile: p),
          );
          if (next == null) return;
          await save(next);
          await CoachService(db).ensureWeek(DateTime.now(), rebuild: true);
          ref.invalidate(todayProvider);
          if (context.mounted) {
            showTempoToast(context, 'This week is replanned from today');
          }
        },
      ),
      ListRow(
        'Race time for paces',
        sub: 'Paces for each zone on your runs',
        value: raceTimeSummary(p),
        onTap: () async {
          final r = await pickRaceTime(context, p);
          if (r == null) return;
          await save(p.copyWith(paceRace: () => r.$2 == 0 ? null : r));
          ref.invalidate(todayProvider);
        },
      ),
      ListRow(
        'Injury',
        sub: 'Train around it: no running, or upper body only',
        value: sc.limitName(limit),
        onTap: () async {
          final l = await pickLimit(context, limit);
          if (l == null || l == limit) return;
          await setLimit(db, l);
          await CoachService(db).ensureWeek(DateTime.now(), rebuild: true);
          ref.invalidate(todayProvider);
          ref.invalidate(_limitProvider);
          if (context.mounted) {
            showTempoToast(
              context,
              l == sc.TrainingLimit.none
                  ? 'Back to the full plan from today'
                  : 'Plan changed from today: ${sc.limitName(l).toLowerCase()}',
            );
          }
        },
      ),
      ListRow(
        'Pause',
        sub: pause == null
            ? 'Ill or travelling? Baselines and the plan hold still.'
            : 'Baselines and plan on hold',
        value: pause == null
            ? 'Off'
            : '${pauseLabel(pause.reason)} since ${dm(pause.from)}',
        onTap: () async {
          final v = await pickOption<String>(
            context,
            title: 'Pause training',
            options: ['ill', 'travel', if (pause != null) 'resume'],
            label: (o) => switch (o) {
              'ill' => 'Ill · rest, no plan changes',
              'travel' => 'Travelling · jet lag and odd sleep',
              _ => 'Resume · back to normal from today',
            },
            selected: pause?.reason.name,
          );
          if (v == null) return;
          if (v == 'resume') {
            await endPause(db);
          } else {
            await startPause(db, PauseReason.values.byName(v));
          }
          ref.invalidate(todayProvider);
          if (context.mounted) {
            showTempoToast(
              context,
              v == 'resume'
                  ? 'Welcome back. Baselines pick up from today.'
                  : 'Paused. Scores still show; baselines and the plan hold.',
            );
          }
        },
      ),
      ListRow(
        'Notifications and quiet hours',
        key: const ValueKey('you-notifications'),
        value: '$cap a day · ${quietLabel(quiet)}',
        onTap: () => push(context, const CoachSettingsScreen()),
      ),
      ListRow(
        'Morning call',
        value: morning == 'off' ? 'Off' : clock12(parseHm(morning)!),
        onTap: () async {
          final opts = [
            'off',
            '06:00',
            '06:30',
            '07:00',
            '07:30',
            '08:00',
            '08:30',
            '09:00',
          ];
          final v = await pickOption<String>(
            context,
            title: 'Morning call',
            options: opts,
            label: (o) => o == 'off' ? 'Off' : clock12(parseHm(o)!),
            selected: morning,
          );
          if (v == null) return;
          if (v != 'off') {
            await TempoNotifications.instance.requestPermission();
          }
          await db.putSetting(Keys.morningCall, v);
          await rescheduleNotifications(db, await loadToday(db));
        },
      ),
      ListRow(
        'Bedtime nudge',
        value: nudge == 'off' ? 'Off' : '$nudge min before target',
        onTap: () async {
          final v = await pickOption<String>(
            context,
            title: 'Bedtime nudge',
            options: const ['off', '15', '30', '45', '60'],
            label: (o) => o == 'off' ? 'Off' : '$o min before target',
            selected: nudge,
          );
          if (v == null) return;
          if (v != 'off') {
            await TempoNotifications.instance.requestPermission();
          }
          await db.putSetting(Keys.bedtimeNudge, v);
          await rescheduleNotifications(db, await loadToday(db));
        },
      ),
      ListRow(
        'Check-in questions',
        value: asked == null ? null : '$asked questions',
        onTap: () => push(context, const JournalCustomiseScreen()),
      ),
      ListRow(
        'What Tempo uses',
        sub: 'Every input behind the plan, and where it came from',
        onTap: () => push(context, const WhatTempoUsesScreen()),
      ),
      ListRow(
        'How Tempo plans',
        sub: 'The rules behind every change to your plan',
        onTap: () => push(context, const RulesScreen()),
      ),
      ListRow(
        'Food targets',
        sub: 'Protein and calories for your goal',
        onTap: () => push(context, const FoodScreen()),
      ),
      ListRow(
        'How Tempo works',
        sub: 'Recovery, strain, load and the plan, in six short cards',
        onTap: () => push(context, const LearnScreen()),
      ),
      ListRow(
        'Data source',
        value: !health && !paired ? 'Pair your band' : source.label,
        onTap: () => push(
          context,
          !health && !paired
              ? const PairingScreen()
              : const DataSourcesScreen(),
        ),
      ),
      ListRow(
        'Sync health',
        sub: 'Coverage, gaps and the sync log',
        value: sync.problem != SyncProblem.none
            ? 'needs a look'
            : lastSync == null
            ? 'not read yet'
            : '${connected ? 'all good' : 'behind'} · ${clockOf(lastSync)}',
        onTap: () => push(context, const DataHealthScreen()),
      ),
      if (!health)
        ListRow(
          'Band settings',
          key: const ValueKey('you-band'),
          value: info[Keys.battery] == null
              ? p.wornOn.toLowerCase()
              : '${p.wornOn.toLowerCase()} · ${info[Keys.battery]}%',
          onTap: () =>
              push(context, const SettingsScreen(section: YouSection.band)),
        ),
      ListRow(
        'Background sync',
        value: bgLast == null
            ? 'no runs yet'
            : 'last ran ${clockOf(bgLast.at)}',
        onTap: () => push(context, const DataHealthScreen()),
      ),
      ListRow(
        'Check-ups',
        key: const ValueKey('you-checkups'),
        value: due == 0 ? 'on track' : '$due due',
        onTap: () => push(context, const CheckupsScreen()),
      ),
      ListRow(
        'Privacy and network calls',
        sub: health
            ? 'No account, no cloud. Tempo reads ${source.label} and never writes back.'
            : 'No account, no cloud. Your band key stays in the keychain.',
        value: 'on device',
        onTap: () => push(context, const PrivacyScreen()),
      ),
      ListRow(
        'Backups',
        value: backupSummary(ref.watch(settingProvider(Keys.lastBackup)).value),
        onTap: () => push(context, const BackupsScreen()),
      ),
      ListRow(
        'Export',
        value: 'CSV or JSON',
        onTap: () async {
          final f = await pickOption<String>(
            context,
            title: 'Export all data',
            options: const ['csv', 'json'],
            label: (o) =>
                o == 'csv' ? 'CSV · one file per table' : 'JSON · one file',
          );
          if (f == null) return;
          final files = <XFile>[];
          if (f == 'csv') {
            final dir = await exportAll(db);
            files.addAll([
              for (final e in dir.listSync().whereType<File>())
                XFile(e.path, mimeType: 'text/csv'),
            ]);
          } else {
            files.add(
              XFile(
                (await exportAllJson(db)).path,
                mimeType: 'application/json',
              ),
            );
          }
          await SharePlus.instance.share(
            ShareParams(files: files, subject: 'Tempo export'),
          );
        },
      ),
      if (!health)
        ListRow(
          'Re-pair or change band',
          onTap: () async {
            final ok = await confirmSheet(
              context,
              title: 'Re-pair band?',
              body: 'Removes the paired band and its auth key from this phone, then starts pairing. Your data stays.',
              action: 'Continue',
            );
            if (!ok) return;
            await KeyStore().clear();
            await db.putSetting(deviceIdKey, '');
            if (context.mounted) await push(context, const PairingScreen());
          },
        ),
      ListRow(
        'Appearance',
        value: switch (mode) {
          'system' => 'System',
          'light' => 'Light',
          _ => 'Dark',
        },
        onTap: () async {
          final v = await pickOption<String>(
            context,
            title: 'Appearance',
            options: const ['system', 'dark', 'light'],
            label: (o) => switch (o) {
              'system' => 'Follow the phone',
              'light' => 'Light',
              _ => 'Dark',
            },
            selected: mode,
          );
          if (v != null) await db.putSetting(Keys.theme, v);
        },
      ),
      ListRow(
        'Weather on Today',
        sub:
            'The sky over you behind Today. Sends only a rough '
            'location (about 11 km) to Open-Meteo, at most every '
            '3 hours. No health data.',
        chevron: false,
        trailing: TempoSwitch(
          label: 'Weather on Today',
          value: weatherOn,
          onChanged: (v) async {
            final on = await setWeather(db, v);
            if (v && !on && context.mounted) {
              showTempoToast(
                context,
                'Needs location access, in Settings → Tempo',
              );
            }
          },
        ),
      ),
      ListRow(
        'Send feedback',
        sub: 'A bug, a score that looks off, an idea',
        onTap: () => push(context, const FeedbackScreen()),
      ),
      if (dev)
        ListRow(
          'Developer',
          key: const ValueKey('you-developer'),
          value: health ? 'Mi Band, logs' : 'band explorer, logs',
          color: context.c.text2,
          onTap: () => push(
            context,
            const SettingsScreen(section: YouSection.developer),
          ),
        ),
      ListRow(
        'Delete all data',
        color: context.s.recLow,
        onTap: () async {
          final ok = await confirmSheet(
            context,
            title: 'Delete all data?',
            body: 'Deletes every sample, score and workout on this phone. Backups in your backup folder are kept. Tempo closes; reopen it to start fresh.',
            action: 'Delete everything',
            danger: true,
          );
          if (!ok) return;
          await KeyStore().clear();
          await db.close();
          await deleteDatabaseFiles();
          if (!context.mounted) return;
          // Android closes the app; iOS can't, so say what to do.
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (c) => PopScope(
              canPop: false,
              child: AlertDialog(
                title: const Text('All data deleted'),
                content: const Text(
                  'Close Tempo from the app switcher and reopen it to start fresh.',
                ),
              ),
            ),
          );
          await SystemNavigator.pop();
        },
      ),
    ];
    ListRow? row(String k) =>
        all.whereType<ListRow>().where((x) => x.k == k).firstOrNull;
    final s = context.s;
    final aboutRow = ListRow(
      'About you',
      sub: 'Age, height, weight, max heart rate, zones, units',
      value: '${p.age} · ${weight()}',
      onTap: () =>
          push(context, const SettingsScreen(section: YouSection.about)),
    );
    final cats = <_YouCategory>[
      _YouCategory(
        YouSection.goals,
        'You and goals',
        TempoIcons.profile,
        s.recHigh,
        [
          goal == null ? goalLabel(p.goal) : goalTitle(goal),
          '${grouped(p.effectiveStepGoal)} steps',
        ].join(' · '),
        [
          ('You', [aboutRow]),
          ('Goals', ['What you’re here for', 'Goal', 'Your focus', 'Seasons']),
          ('Daily targets', ['Daily step goal', 'Food targets']),
        ],
      ),
      _YouCategory(
        YouSection.training,
        'Training',
        TempoIcons.run,
        s.strain[2],
        [
          '${p.days.length} days a week',
          if (limit != sc.TrainingLimit.none) sc.limitName(limit).toLowerCase(),
          if (pause != null) 'paused',
        ].join(' · '),
        [
          (
            'Your week',
            ['Preferred workouts', 'Availability', 'Week template'],
          ),
          ('Pace and limits', ['Race time for paces', 'Injury', 'Pause']),
        ],
      ),
      _YouCategory(
        YouSection.coach,
        'Coach and reminders',
        TempoIcons.bell,
        s.recMid,
        [
          if (morning != 'off') 'Morning call ${clock12(parseHm(morning)!)}',
          '$cap a day',
        ].join(' · '),
        [
          (
            'Notifications',
            ['Notifications and quiet hours', 'Morning call', 'Bedtime nudge'],
          ),
          ('Check-ins and Today', ['Check-in questions', 'Weather on Today']),
        ],
      ),
      _YouCategory(
        YouSection.data,
        'Health data',
        TempoIcons.sync,
        s.sleepChannel,
        sync.problem != SyncProblem.none
            ? 'Sync needs a look'
            : !health && !paired
            ? 'Pair your band'
            : lastSync == null
            ? '${source.label} · not read yet'
            : '${source.label} · read ${clockOf(lastSync)}',
        [
          (
            'Source',
            ['Data source', 'Sync health', 'Background sync', 'Band settings'],
          ),
          ('Check-ups', ['Check-ups']),
          ('Band', ['Re-pair or change band']),
        ],
      ),
      _YouCategory(
        YouSection.privacy,
        'Privacy and backups',
        TempoIcons.private,
        s.recHigh,
        'On this phone · backup ${backupSummary(ref.watch(settingProvider(Keys.lastBackup)).value).toLowerCase()}',
        [
          ('Privacy', ['Privacy and network calls']),
          ('Your copy', ['Backups', 'Export']),
          ('Start over', ['Delete all data']),
        ],
      ),
      _YouCategory(
        YouSection.help,
        'Help and app',
        TempoIcons.info,
        c.text2,
        'How Tempo works, feedback, appearance',
        [
          (
            'How Tempo works',
            ['How Tempo works', 'What Tempo uses', 'How Tempo plans'],
          ),
          ('Help', ['Send feedback']),
          ('App', ['Appearance']),
        ],
      ),
    ];

    List<Widget> groups(_YouCategory cat) => [
      for (final (title, rows) in cat.groups)
        if ([
              for (final r in rows)
                if (r is ListRow) r else ?row(r as String),
            ]
            case final list when list.isNotEmpty)
          group(title, list),
    ];
    int count(_YouCategory cat) => [
      for (final (_, rows) in cat.groups)
        for (final r in rows)
          if (r is ListRow || row(r as String) != null) r,
    ].length;

    final open = cats.where((x) => x.section == section).firstOrNull;
    if (open != null) {
      return TempoPage(
        key: ValueKey('you-${section.name}'),
        gap: 18,
        heroCount: 2,
        skyTint: open.color,
        children: [
          DetailHeader(title: open.title),
          AirHeadline(
            overline: 'You · ${count(open)} settings',
            value: open.title,
            big: false,
            line: open.sub,
            color: open.color,
          ),
          ...groups(open),
        ],
      );
    }

    // What needs a look, most pressing first.
    final (String, String, YouSection)? attention =
        sync.problem != SyncProblem.none
        ? ('Sync needs a look', 'Open Health data', YouSection.data)
        : pause != null
        ? (
            'Training is paused',
            '${pauseLabel(pause.reason)} since ${dm(pause.from)}',
            YouSection.training,
          )
        : limit != sc.TrainingLimit.none
        ? ('Injury mode is on', sc.limitName(limit), YouSection.training)
        : due > 0
        ? (
            '$due check-up${due == 1 ? '' : 's'} due',
            'Retests keep Tempo Age honest',
            YouSection.data,
          )
        : null;

    final searchable = [
      aboutRow,
      for (final w in all)
        if (w is ListRow && w.k != 'Developer') w,
    ];
    return TempoPage(
      key: const ValueKey('you-v2'),
      gap: 16,
      bottom: 100,
      heroCount: 2, // Tempo Air: you and your source on the sky
      children: [
        SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('You', style: TempoType.pageTitle.c(c.text1)),
          ),
        ),
        _ProfileCard(
          title: '${p.age} · ${weight()} · ${height()}',
          sub: health
              ? (lastSync == null
                    ? '${source.label} · not read yet'
                    : '${source.label} · read ${clockOf(lastSync)}')
              : !paired
              ? 'No band paired · pair to start'
              : '${info[deviceNameKey]?.isNotEmpty == true ? info[deviceNameKey]! : 'Mi Smart Band 6'} · ${connected ? 'connected' : 'not connected'}',
          health: health,
          onEdit: () =>
              push(context, const SettingsScreen(section: YouSection.about)),
        ),
        _YouSearch(
          rows: searchable,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (attention != null) ...[
                _Attention(
                  title: attention.$1,
                  sub: attention.$2,
                  onTap: () =>
                      push(context, SettingsScreen(section: attention.$3)),
                ),
                const SizedBox(height: 12),
              ],
              CardList(
                children: [
                  for (final (i, cat) in cats.indexed) ...[
                    if (i > 0) const Hair(),
                    _CategoryRow(
                      cat: cat,
                      count: count(cat),
                      onTap: () =>
                          push(context, SettingsScreen(section: cat.section)),
                    ),
                  ],
                ],
              ),
              if (row('Developer') case final d?) ...[
                const SizedBox(height: 12),
                CardList(children: [d]),
              ],
            ],
          ),
        ),
        _VersionLine(dev: dev),
      ],
    );
  }
}

/// One of You's six categories: a page of small groups of rows, named
/// by their titles (or a row itself).
final class _YouCategory {
  const _YouCategory(
    this.section,
    this.title,
    this.icon,
    this.color,
    this.sub,
    this.groups,
  );
  final YouSection section;
  final String title, icon, sub;
  final Color color;
  final List<(String, List<Object>)> groups;
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.cat,
    required this.count,
    required this.onTap,
  });
  final _YouCategory cat;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      key: ValueKey('you-cat-${cat.section.name}'),
      label: cat.title,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: cat.color.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Center(
                child: TempoIcon(cat.icon, size: 18, color: cat.color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cat.title, style: TempoType.label.c(c.text1)),
                  Text(
                    cat.sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TempoType.caption.c(c.text2).tnum,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('$count', style: TempoType.caption.c(c.text3).tnum),
            const SizedBox(width: 6),
            TempoIcon(TempoIcons.chevron, size: 14, color: c.text3),
          ],
        ),
      ),
    );
  }
}

/// The one thing on You that needs a look.
class _Attention extends StatelessWidget {
  const _Attention({
    required this.title,
    required this.sub,
    required this.onTap,
  });
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    return Pressable(
      key: const ValueKey('you-attention'),
      label: title,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: s.recMid.withValues(alpha: .12),
          border: Border.all(color: s.recMid.withValues(alpha: .35)),
          borderRadius: BorderRadius.circular(TempoRadii.lg),
        ),
        child: Row(
          children: [
            TempoIcon(TempoIcons.alert, size: 18, color: s.recMid),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TempoType.label.c(c.text1)),
                  Text(sub, style: TempoType.caption.c(c.text2)),
                ],
              ),
            ),
            Text('Review', style: TempoType.bodyS.c(c.text1)),
          ],
        ),
      ),
    );
  }
}

/// Search over every You row; with an empty query, [child].
class _YouSearch extends StatefulWidget {
  const _YouSearch({required this.rows, required this.child});
  final List<ListRow> rows;
  final Widget child;
  @override
  State<_YouSearch> createState() => _YouSearchState();
}

class _YouSearchState extends State<_YouSearch> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final q = _q.text.trim().toLowerCase();
    final hits = q.isEmpty
        ? const <ListRow>[]
        : [
            for (final r in widget.rows)
              if (r.k.toLowerCase().contains(q) ||
                  (r.sub?.toLowerCase().contains(q) ?? false))
                r,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: c.surface1,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              TempoIcon(TempoIcons.search, size: 18, color: c.text2),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('you-search'),
                  controller: _q,
                  onChanged: (_) => setState(() {}),
                  style: TempoType.body.c(c.text1),
                  cursorColor: c.text1,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Search settings',
                    hintStyle: TempoType.body.c(c.text3),
                  ),
                ),
              ),
              if (q.isNotEmpty)
                Pressable(
                  label: 'Clear search',
                  onTap: () => setState(_q.clear),
                  child: TempoIcon(TempoIcons.close, size: 16, color: c.text2),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (q.isEmpty)
          widget.child
        else if (hits.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Nothing called “${_q.text.trim()}”.',
              style: TempoType.bodyS.c(c.text2),
            ),
          )
        else
          CardList(
            children: [
              for (final (i, r) in hits.indexed) ...[
                if (i > 0) const Hair(),
                r,
              ],
            ],
          ),
      ],
    );
  }
}

/// The version line. Seven quick taps show Profile → Developer.
class _VersionLine extends ConsumerStatefulWidget {
  const _VersionLine({required this.dev});
  final bool dev;
  @override
  ConsumerState<_VersionLine> createState() => _VersionLineState();
}

class _VersionLineState extends ConsumerState<_VersionLine> {
  static const _taps = 7;
  int _count = 0;
  DateTime? _last;

  Future<void> _tap() async {
    final now = DateTime.now();
    if (_last == null || now.difference(_last!) > const Duration(seconds: 1)) {
      _count = 0;
    }
    _last = now;
    _count++;
    if (_count < _taps) return;
    _count = 0;
    if (widget.dev) {
      showTempoToast(context, 'Developer settings are already on');
      return;
    }
    await ref.read(dbProvider).putSetting(Keys.devMode, '1');
    if (mounted) showTempoToast(context, 'Developer settings on');
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _tap,
    child: Text(
      '$versionLabel\nA wellness tool, not a medical device.',
      key: const ValueKey('version-line'),
      textAlign: TextAlign.center,
      style: TempoType.caption.c(context.c.text3),
    ),
  );
}

/// The Seasons row: the one you're in, the next, or Off.
String seasonWord(List<sc.Season> seasons) {
  if (seasons.isEmpty) return 'Off';
  final now = DateTime.now();
  for (final x in seasons) {
    if (x.activeOn(now)) return sc.areaName(x.area).toLowerCase();
  }
  for (final x in seasons) {
    if (x.start.isAfter(now)) {
      return '${sc.areaName(x.area).toLowerCase()} from ${dm(x.start)}';
    }
  }
  return 'Done';
}

/// v3 You (0.20.0): you, your numbers and your source, with Edit.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.title,
    required this.sub,
    required this.health,
    required this.onEdit,
  });
  final String title, sub;
  final bool health;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TempoCard(
      key: const ValueKey('you-profile'),
      label: 'About you',
      onTap: onEdit,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: c.surface3,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: health
                ? TempoIcon(TempoIcons.heartRate, size: 20, color: c.text1)
                : Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: c.text1,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TempoType.label.c(c.text1).tnum),
                const SizedBox(height: 2),
                Text(sub, style: TempoType.caption.c(c.text2)),
              ],
            ),
          ),
          Text('Edit', style: TempoType.bodyS.c(c.text1)),
        ],
      ),
    );
  }
}
