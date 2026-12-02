import 'dart:convert';

import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import 'block_service.dart' show loadBlock;
import 'coach_service.dart' show dayOf, mondayOf;
import 'longevity_service.dart' show longevityInputs;
import 'profile.dart';

/// Minutes in zones 2–5 of [w], and whether 5+ of them were in 4–5.
(double, bool) _zones(st.Workout w) {
  try {
    final z = (jsonDecode(w.zones) as List).cast<num>();
    var mod = 0.0;
    for (var i = 1; i < z.length; i++) {
      mod += z[i].toDouble();
    }
    return (mod, z.length == 5 && z[3] + z[4] >= 5);
  } on Object {
    return (0, false);
  }
}

/// The balance check's inputs: 6 weeks of workouts, VO₂ max as Tempo Age
/// reads it, and your mobility rating.
Future<sc.BalanceInputs> loadBalanceInputs(
  st.TempoDb db, {
  DateTime? now,
}) async {
  final today = dayOf(now ?? DateTime.now());
  final ws = await db.workoutsBetween(
    today.subtract(const Duration(days: 42)),
    today.add(const Duration(days: 1)),
  );
  final recent = today.subtract(const Duration(days: 28));
  var strength = 0, circuits = 0, hard = 0;
  var mod = 0.0;
  for (final w in ws) {
    if (w.sport == sc.Sport.strength.name) strength++;
    if (w.sport == sc.Sport.hiit.name) circuits++;
    final (m, h) = _zones(w);
    if (h) hard++;
    if (st.fromTs(w.start).isAfter(recent)) mod += m;
  }
  final p = await loadAppProfile(db) ?? const Profile();
  double? vo2;
  var measured = false;
  try {
    final l = await longevityInputs(db, end: now);
    vo2 = l.vo2max;
    measured = l.vo2maxMeasured;
  } on Object {
    vo2 = null;
  }
  return sc.BalanceInputs(
    strength: strength,
    circuits: circuits,
    hard: hard,
    moderateMinutesWeek: ws.isEmpty ? null : mod / 4,
    vo2max: vo2,
    vo2Measured: measured,
    age: p.age,
    male: p.male,
    mobilitySelf: int.tryParse(await db.setting(Keys.mobilitySelf) ?? ''),
  );
}

Future<List<sc.AreaScore>> loadBalance(st.TempoDb db, {DateTime? now}) async =>
    sc.balanceScores(await loadBalanceInputs(db, now: now));

Future<List<sc.Season>> loadSeasons(st.TempoDb db) async {
  try {
    final raw = await db.setting(Keys.seasons);
    if (raw == null || raw.isEmpty) return const [];
    return [
      for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
        sc.Season(
          sc.FitnessArea.values.byName(j['area'] as String),
          DateTime.parse(j['start'] as String),
        ),
    ];
  } on Object {
    return const [];
  }
}

Future<void> saveSeasons(st.TempoDb db, List<sc.Season> s) => db.putSetting(
  Keys.seasons,
  jsonEncode([
    for (final x in s) {'area': x.area.name, 'start': st.dateKey(x.start)},
  ]),
);

Future<void> endSeasons(st.TempoDb db) => db.deleteSetting(Keys.seasons);

/// The first season's Monday: next Monday, or with a race ahead the
/// Monday a week after it (a recovery week first).
Future<DateTime> firstSeasonMonday(st.TempoDb db, {DateTime? now}) async {
  final today = dayOf(now ?? DateTime.now());
  final next = mondayOf(today).add(const Duration(days: 7));
  final block = await loadBlock(db, now: now);
  final event = block?.isEvent == true ? block!.event : null;
  if (event != null && !event.isBefore(today)) {
    return mondayOf(event).add(const Duration(days: 14));
  }
  return next;
}

/// The race block that keeps seasons waiting, if any: (goal, race day).
Future<(sc.BlockGoal, DateTime)?> raceAhead(
  st.TempoDb db, {
  DateTime? now,
}) async {
  final today = dayOf(now ?? DateTime.now());
  final b = await loadBlock(db, now: now);
  if (b == null || !b.isEvent || b.event!.isBefore(today)) return null;
  return (b.goal, b.event!);
}

/// The season the week of [monday] is in, unless a race block runs then.
Future<sc.Season?> seasonFor(st.TempoDb db, DateTime monday) async {
  final seasons = await loadSeasons(db);
  if (seasons.isEmpty) return null;
  final race = await raceAhead(db, now: monday);
  if (race != null) return null;
  for (final s in seasons) {
    if (s.activeOn(monday)) return s;
  }
  return null;
}
