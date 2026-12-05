import 'dart:convert';

import 'package:band_ble/band_ble.dart';
import 'package:scoring/scoring.dart';
import 'package:store/store.dart';

/// Setting keys. Settings are never secrets; the auth key lives in KeyStore.
abstract final class Keys {
  static const profile = 'profile_v2';
  static const legacyProfile = 'profile';
  static const onboarded = 'onboarded';
  static const theme = 'theme'; // system | dark | light
  static const morningCall = 'morning_call'; // HH:mm or off
  static const bedtimeNudge = 'bedtime_nudge'; // minutes before, or off
  static const wakeTime = 'wake_time'; // HH:mm, empty = from your usual
  static const buzzCues = 'buzz_cues'; // 1 | 0
  static const firmware = 'firmware';
  static const battery = 'battery';
  static const batteryAt = 'battery_at';
  static const lastSync = 'last_sync';
  static const lastAttempt = 'last_sync_attempt';
  static const lastError = 'last_sync_error'; // kind|detail
  static const carried = 'coach_carried';
  static const planAdapted = 'plan_adapted';
  static const reportCardTheme = 'report_card_theme';
  static const reportExact = 'report_exact';
  static const rangeHaptic = 'range_haptic_day'; // date of the last one
  static const batteryLog = 'battery_log'; // JSON [[unix s, pct], …]
  static const sleepAssist = 'band_sleep_assist'; // 1 | 0
  static const stressMonitor = 'band_stress'; // 1 | 0
  static const smartAlarm = 'smart_alarm'; // HH:mm or off
  static const healthExport = 'health_export'; // 1 | 0
  static const healthExportedTo = 'health_exported_to'; // ISO, last written
  static const pauses = 'pauses'; // JSON, see pause.dart
  static const batteryPrompted = 'battery_opt_prompted'; // 1 once asked
  // When it was last asked (ISO); asked again after 14 days, 3 times at most.
  static const batteryPromptedAt = 'battery_opt_prompted_at';
  static const batteryPromptCount = 'battery_opt_prompt_count';
  // JSON list of the last background runs, newest first (0.14.0).
  static const backgroundRuns = 'background_runs';
  static const bandDismissed = 'band_workouts_dismissed'; // JSON [start ts]
  static const bandConfigured = 'band_configured'; // signature last confirmed
  static const lastCharge = 'last_charge'; // ISO|level, from band 0x0006
  static const longevityInputs = 'longevity_inputs'; // JSON, ManualHealth
  static const longevityFocus = 'longevity_focus'; // JSON {lever,start,weeks}
  // Tempo Coach.
  static const coachSlot = 'coach_slot'; // am | pm | flex; unset = inferred
  static const coachSlotAm = 'coach_slot_am'; // HH:mm, default 07:00
  static const coachSlotPm = 'coach_slot_pm'; // HH:mm, default 18:00
  static const notifCats = 'notif_cats'; // JSON {kind: 0|1}
  // V7: kinds paused because they changed nothing, {kind: "date|n|followed"},
  // and kinds you turned back on, {kind: date} (not re-paused for 28 days).
  static const notifEffectPaused = 'notif_effect_paused';
  static const notifEffectKeep = 'notif_effect_keep';
  // Date reminders started being judged: reminders before it asked for the
  // pre-V1 bedtime, so they say nothing about the stepped one.
  static const notifEffectSince = 'notif_effect_since';
  static const notifCap = 'notif_cap'; // proactive nudges a day, 0–2
  // Quiet hours, "HH:mm-HH:mm"; unset = bedtime to wake (0.20.0).
  static const quietHours = 'quiet_hours';
  static const notifPrecise = 'notif_precise'; // 1 = exact alarms (Android)
  static const notifScheduled = 'notif_scheduled'; // JSON, what's pending
  static const notifV2 = 'notif_v2_migrated'; // 1 once legacy ids are gone
  static const liveZonesV2 = 'live_zones_v2'; // 1 once live zones are rebuilt
  static const stepsNow = 'steps_now'; // ISO|steps, band's own total
  /// Band's metres ÷ steps for the day, once it counted 1000+ steps.
  static const bandStride = 'band_stride';
  static const lastBackup = 'last_backup'; // ISO|folder label
  static const realignDismissed = 'coach_realign_dismissed'; // date
  static const slotHintDismissed = 'coach_slot_hint_dismissed'; // date
  static const coachBlock = 'coach_block'; // JSON TrainingBlock, or empty
  static const coachNext = 'coach_next'; // JSON {goal, event}, or empty
  static const coachPhaseSeen = 'coach_phase_seen'; // block start|week
  // Data source (see data_source.dart).
  static const dataSource =
      'data_source'; // band | apple_health | health_connect
  static const healthDeepRead = 'health_deep_read'; // ISO, last 10-day re-read
  static const healthFound = 'health_found'; // JSON, what the last read saw
  static const healthKinds = 'health_kinds'; // kinds read at least once, CSV
  /// JSON {source app id: display name}, from Health reads.
  static const healthSourceNames = 'health_source_names';

  /// Source app id whose sleep counts; unset = every app, merged.
  static const healthSleepSource = 'health_sleep_source';

  /// Source app ids whose heart rate, steps and HRV count; unset = every
  /// app (A9: data source per metric).
  static const healthHrSource = 'health_hr_source';
  static const healthStepsSource = 'health_steps_source';
  static const healthHrvSource = 'health_hrv_source';

  /// Journal v2: JSON list of entry keys switched on, and the user's own
  /// entries as JSON [{key, name}].
  static const journalEntries = 'journal_entries';
  static const journalCustom = 'journal_custom';

  /// Blood tests, JSON [{date, nine PhenoAge markers}] (Tempo Age v2).
  static const labs = 'labs';

  /// The running journal experiment, JSON {key, doIt, start, days}, and
  /// finished ones as a JSON list.
  static const experiment = 'journal_experiment';
  static const experimentsDone = 'journal_experiments_done';

  /// ISO|minutes: the last sync found the band's history cleared by
  /// another app; removed by the next sync without a gap.
  static const bandCleared = 'band_cleared';

  /// Profile → Developer shown: 1 after seven taps on the version line.
  static const devMode = 'dev_mode';

  /// Today's insights shown, newest last: JSON [[kind, key, date, title]].
  static const highlightLog = 'highlight_log';

  /// When Tempo was last brought to the front (ISO), for the come-back
  /// notification and to skip an insight already seen on Today.
  static const lastOpened = 'last_opened';

  /// Date (yyyy-mm-dd) the week review card was put away on Today.
  static const weekCardDone = 'week_card_done';

  /// Monday (yyyy-mm-dd) of the week whose plan was confirmed in review.
  static const weekPlanOk = 'week_plan_ok';

  /// 1 once the night-14 card has been seen.
  static const graduated = 'graduated_seen';

  /// The 21-day sleep plan: JSON {focus, start, wake, bed}; absent = none.
  static const sleepPlan = 'sleep_plan';
  // The 90-day focus (0.15.0), JSON core/focus.dart FocusPlan.
  static const focus = 'focus_v1';
  // The balance check's mobility rating 1–10, and the seasons (0.16.0).
  static const mobilitySelf = 'mobility_self';
  static const seasons = 'seasons_v1';
  // Check-ups marked done, {kind: yyyy-mm-dd} (0.18.0).
  static const checkups = 'checkups_v1';
  // 0.19.0: 'auto_late_meal' switched on once for saved journal lists.
  static const journalLateMealAdded = 'journal_late_meal_added';

  /// Habits ticked by hand in the sleep plan: JSON {yyyy-mm-dd: [ids]}.
  static const sleepPlanTicks = 'sleep_plan_ticks';

  /// Today's number tiles in order, hidden ones prefixed with '-'.
  static const todayTiles = 'today_tiles';

  /// '1' = Today shows every tile, not only the unusual ones (calm mode).
  static const todayTilesAll = 'today_tiles_all';

  /// Quick tags for Today's timeline: JSON {yyyy-mm-dd: [[tag, minute]]}.
  /// The Journal entries they mean are written to `journal` as well.
  static const dayTags = 'day_tags';

  /// Why sessions were skipped or moved: JSON {yyyy-mm-dd: reason name}.
  static const skipReasons = 'skip_reasons';

  /// The moment card dismissed on Today: "yyyy-mm-dd|win kind".
  static const momentSeen = 'moment_seen';

  /// Food targets you accepted or adjusted (D2): JSON {kcal, protein,
  /// set}; kcal may be null. Absent = only suggested.
  static const foodTargets = 'food_targets';

  /// Workout notes and reflections (D3): JSON {routine: {name: text},
  /// exercise: {id: text}, session: {yyyy-mm-dd: text}, reflect: {start
  /// ms: {t, tags, title}}, handled: [start ms]}.
  static const workoutNotes = 'workout_notes';

  /// Weather on Today (D3): '1' when on; the last lookup as JSON
  /// {at, code, day}. Off by default.
  static const weather = 'weather_on';
  static const weatherLast = 'weather_last';

  /// Today's message cards put away (D5): JSON {date, ids}; only today's
  /// date counts, so they come back with tomorrow's messages.
  static const dismissedToday = 'today_dismissed';
}

/// Everything the user tells Tempo in onboarding and Profile.
final class Profile {
  const Profile({
    this.age = 31,
    this.heightCm = 176,
    this.weightKg = 74,
    this.maxHr,
    this.metric = true,
    this.male = true,
    this.goal = Goal.fitness,
    this.likes = const {
      Sport.strength,
      Sport.running,
      Sport.cycling,
      Sport.yoga,
    },
    this.days = const {1, 2, 4, 5, 6, 7},
    this.maxMinutes = 75,
    this.wornOn = 'Left wrist',
    this.games = const {},
    this.zonesByReserve = false,
    this.stepGoal,
    this.dayMinutes = const {},
    this.longDay,
    this.liftDays = const {},
    this.hardSessions,
    this.paceMetres,
    this.paceSeconds,
  });

  final int age, heightCm;
  final double weightKg;

  /// null = estimated from age.
  final int? maxHr;
  final bool metric, male;
  final Goal goal;
  final Set<Sport> likes;
  final Set<int> days;
  final int maxMinutes;
  final String wornOn;

  /// Games and sports you play (badminton, table tennis…), for today's
  /// picks.
  final Set<Game> games;

  /// Heart-rate zones as a share of heart-rate reserve (Karvonen) instead
  /// of max HR (algo 10).
  final bool zonesByReserve;

  /// Daily step goal; null = the default for your age (U1).
  final int? stepGoal;

  /// Your own goal, else Tempo's default: 8,000 a day, 6,000 from 60.
  /// Minutes per weekday where they differ from [maxMinutes] (U3).
  final Map<int, int> dayMinutes;

  /// Week template (U3): the long session's day, the lifting days and the
  /// hard sessions a week; null / empty = Tempo's choice.
  final int? longDay;
  final Set<int> liftDays;
  final int? hardSessions;

  /// A recent race or time trial for running paces (U5): distance, metres,
  /// and time, seconds. Null = no paces shown.
  final double? paceMetres;
  final int? paceSeconds;

  /// Daniels' VDOT from that race, or null.
  double? get vdot => paceMetres == null || paceSeconds == null
      ? null
      : vdotFromRace(paceMetres!, paceSeconds!.toDouble());

  int get effectiveStepGoal => stepGoal ?? (age >= 60 ? 6000 : 8000);

  int get effectiveMaxHr => maxHr ?? maxHrFromAge(age);
  bool get wornLeft => wornOn != 'Right wrist';
  bool get maxHrEstimated => maxHr == null;

  CoachPrefs get prefs => CoachPrefs(
    goal: goal,
    likes: likes,
    days: days,
    maxMinutes: maxMinutes,
    dayMinutes: dayMinutes,
    longDay: longDay,
    liftDays: liftDays,
    hardSessions: hardSessions,
  );

  UserProfile get band => UserProfile(
    birthDate: DateTime(DateTime.now().year - age, 1, 1),
    heightCm: heightCm,
    weightKg: weightKg,
    male: male,
  );

  Profile copyWith({
    int? age,
    int? heightCm,
    double? weightKg,
    int? Function()? maxHr,
    bool? metric,
    bool? male,
    Goal? goal,
    Set<Sport>? likes,
    Set<int>? days,
    int? maxMinutes,
    String? wornOn,
    Set<Game>? games,
    bool? zonesByReserve,
    int? Function()? stepGoal,
    Map<int, int>? dayMinutes,
    int? Function()? longDay,
    Set<int>? liftDays,
    int? Function()? hardSessions,
    (double, int)? Function()? paceRace,
  }) => Profile(
    age: age ?? this.age,
    heightCm: heightCm ?? this.heightCm,
    weightKg: weightKg ?? this.weightKg,
    maxHr: maxHr == null ? this.maxHr : maxHr(),
    metric: metric ?? this.metric,
    male: male ?? this.male,
    goal: goal ?? this.goal,
    likes: likes ?? this.likes,
    days: days ?? this.days,
    maxMinutes: maxMinutes ?? this.maxMinutes,
    wornOn: wornOn ?? this.wornOn,
    games: games ?? this.games,
    zonesByReserve: zonesByReserve ?? this.zonesByReserve,
    stepGoal: stepGoal == null ? this.stepGoal : stepGoal(),
    dayMinutes: dayMinutes ?? this.dayMinutes,
    longDay: longDay == null ? this.longDay : longDay(),
    liftDays: liftDays ?? this.liftDays,
    hardSessions: hardSessions == null ? this.hardSessions : hardSessions(),
    paceMetres: paceRace == null ? paceMetres : paceRace()?.$1,
    paceSeconds: paceRace == null ? paceSeconds : paceRace()?.$2,
  );

  Map<String, Object?> toJson() => {
    'age': age,
    'height': heightCm,
    'weight': weightKg,
    'maxHr': maxHr,
    'metric': metric,
    'male': male,
    'goal': goal.name,
    'likes': [for (final s in likes) s.name],
    'days': days.toList()..sort(),
    'maxMinutes': maxMinutes,
    'wornOn': wornOn,
    'games': [for (final g in games) g.name],
    'zonesByReserve': zonesByReserve,
    'stepGoal': stepGoal,
    'dayMinutes': {for (final e in dayMinutes.entries) '${e.key}': e.value},
    'longDay': longDay,
    'liftDays': liftDays.toList()..sort(),
    'hardSessions': hardSessions,
    'paceMetres': paceMetres,
    'paceSeconds': paceSeconds,
  };

  static Profile fromJson(Map<String, dynamic> j) => Profile(
    age: j['age'] as int? ?? 31,
    heightCm: j['height'] as int? ?? 176,
    weightKg: (j['weight'] as num?)?.toDouble() ?? 74,
    maxHr: j['maxHr'] as int?,
    metric: j['metric'] as bool? ?? true,
    male: j['male'] as bool? ?? true,
    goal: Goal.values.asNameMap()[j['goal']] ?? Goal.fitness,
    likes: {
      for (final s in (j['likes'] as List? ?? const []))
        if (Sport.values.asNameMap()[s] != null)
          Sport.values.byName(s as String),
    },
    days: {for (final d in (j['days'] as List? ?? const [])) d as int},
    maxMinutes: j['maxMinutes'] as int? ?? 75,
    wornOn: j['wornOn'] as String? ?? 'Left wrist',
    games: {
      for (final g in (j['games'] as List? ?? const []))
        if (Game.values.asNameMap()[g] != null) Game.values.byName(g as String),
    },
    zonesByReserve: j['zonesByReserve'] as bool? ?? false,
    stepGoal: j['stepGoal'] as int?,
    dayMinutes: {
      for (final e in ((j['dayMinutes'] as Map?) ?? const {}).entries)
        int.parse(e.key as String): e.value as int,
    },
    longDay: j['longDay'] as int?,
    liftDays: {for (final d in (j['liftDays'] as List? ?? const [])) d as int},
    hardSessions: j['hardSessions'] as int?,
    paceMetres: (j['paceMetres'] as num?)?.toDouble(),
    paceSeconds: j['paceSeconds'] as int?,
  );
}

Future<Profile?> loadAppProfile(TempoDb db) async {
  final raw = await db.setting(Keys.profile);
  if (raw != null) {
    return Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }
  // Phase 0–4 builds stored only the band profile.
  final legacy = await db.setting(Keys.legacyProfile);
  if (legacy == null) return null;
  final j = jsonDecode(legacy) as Map<String, dynamic>;
  final birth = DateTime.parse(j['birth'] as String);
  return Profile(
    age: DateTime.now().year - birth.year,
    heightCm: j['height'] as int,
    weightKg: (j['weight'] as num).toDouble(),
    male: j['male'] as bool,
  );
}

/// Saves the profile and keeps the scoring HR max in step with it.
Future<void> saveAppProfile(TempoDb db, Profile p) async {
  await db.putSetting(Keys.profile, jsonEncode(p.toJson()));
  await db.putSetting('hr_max', '${p.effectiveMaxHr}');
}

/// Band profile for configure(); used by Settings → rewrite.
Future<UserProfile?> loadProfile(TempoDb db) async =>
    (await loadAppProfile(db))?.band;

String goalLabel(Goal g) => switch (g) {
  Goal.fitness => 'Build fitness',
  Goal.fatLoss => 'Lose fat',
  Goal.performance => 'Perform at a sport',
  Goal.wellbeing => 'Feel better',
};

String goalSub(Goal g) => switch (g) {
  Goal.fitness => 'More aerobic engine, week on week',
  Goal.fatLoss => 'Steady daily movement, protected sleep',
  Goal.performance => 'Peak for sessions and match days',
  Goal.wellbeing => 'Energy, sleep and less stress first',
};

String sportLabel(Sport? s) => switch (s) {
  Sport.strength => 'Strength',
  Sport.running => 'Running',
  Sport.cycling => 'Cycling',
  Sport.walking => 'Walking',
  Sport.hiit => 'HIIT',
  Sport.yoga => 'Yoga',
  Sport.sport => 'Sport',
  null => 'Workout',
};

/// [sportLabel] for a stored sport name (null or unknown → "Workout").
String sportLabelFor(String? name) =>
    sportLabel(Sport.values.asNameMap()[name]);

/// Onboarding chip order.
const sportOrder = [
  Sport.strength,
  Sport.running,
  Sport.cycling,
  Sport.walking,
  Sport.hiit,
  Sport.yoga,
  Sport.sport,
];

/// Quiet hours from their setting ("22:30-06:30"), minutes of day, or null
/// for the default (bedtime to wake).
(int, int)? parseQuietHours(String? raw) {
  final parts = (raw ?? '').split('-');
  if (parts.length != 2) return null;
  int? hm(String s) {
    final p = s.split(':');
    if (p.length != 2) return null;
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
    if (h == null || m == null || h > 23 || m > 59) return null;
    return h * 60 + m;
  }

  final a = hm(parts[0]), b = hm(parts[1]);
  return a == null || b == null || a == b ? null : (a, b);
}
