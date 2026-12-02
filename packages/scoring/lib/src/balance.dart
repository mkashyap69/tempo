/// The balance check and seasons (0.16.0). Five kinds of fitness, scored
/// 1–10 from what Tempo can see; most people train the one or two they're
/// already good at. A season pushes one area for 12 weeks while the rest
/// tick over, by changing the week's lift days, hard sessions and sports.
library;

import 'dart:math';

import 'coach.dart';
import 'longevity.dart' show vo2Norm;

enum FitnessArea { aerobic, speed, muscularEndurance, strength, mobility }

String areaName(FitnessArea a) => switch (a) {
  FitnessArea.aerobic => 'Aerobic endurance',
  FitnessArea.speed => 'Speed',
  FitnessArea.muscularEndurance => 'Muscular endurance',
  FitnessArea.strength => 'Strength',
  FitnessArea.mobility => 'Mobility',
};

/// What the check reads, over the last 6 weeks.
final class BalanceInputs {
  const BalanceInputs({
    this.weeks = 6,
    this.strength = 0,
    this.circuits = 0,
    this.hard = 0,
    this.moderateMinutesWeek,
    this.vo2max,
    this.vo2Measured = false,
    this.age = 35,
    this.male = true,
    this.mobilitySelf,
  });
  final int weeks;

  /// Sessions in the window: strength, HIIT or circuits, and any with 5+
  /// minutes in zones 4–5.
  final int strength, circuits, hard;
  final double? moderateMinutesWeek;
  final double? vo2max;
  final bool vo2Measured;
  final int age;
  final bool male;

  /// Your own 1–10 rating; no watch measures mobility.
  final int? mobilitySelf;
}

final class AreaScore {
  const AreaScore(this.area, this.score, this.from, {this.self = false});
  final FitnessArea area;

  /// 1–10, or null (not rated yet).
  final int? score;
  final String from;
  final bool self;
}

int _clamp(double x) => x.round().clamp(1, 10);

String _per(int n, int weeks, String what) =>
    n == 0 ? 'No $what in $weeks weeks' : '$n $what in $weeks weeks';

/// The five areas. Rules, so each score can be explained: 1 + 3 per
/// weekly strength session; muscular endurance 1 + 3 per weekly circuit
/// plus 1 per weekly strength session; speed 1 + 3.5 per weekly hard
/// session; aerobic from VO₂ max against your age's typical (typical = 5,
/// each 4 ml/kg/min a point), else from moderate minutes (150 a week = 5,
/// 300 = 9); mobility as you rate it.
List<AreaScore> balanceScores(BalanceInputs i) {
  final w = max(1, i.weeks);
  double perWeek(int n) => n / w;
  final AreaScore aerobic;
  final vo2 = i.vo2max;
  if (vo2 != null) {
    final norm = vo2Norm(i.age, i.male);
    aerobic = AreaScore(
      FitnessArea.aerobic,
      _clamp(5 + (vo2 - norm) / 4),
      'VO₂ max ${vo2.toStringAsFixed(0)}${i.vo2Measured ? '' : ' (estimated)'}, typical for your age ${norm.toStringAsFixed(0)}',
    );
  } else if (i.moderateMinutesWeek != null) {
    final m = i.moderateMinutesWeek!;
    aerobic = AreaScore(
      FitnessArea.aerobic,
      _clamp(1 + min(8.0, m / 300 * 8)),
      '${m.round()} moderate minutes a week',
    );
  } else {
    aerobic = const AreaScore(
      FitnessArea.aerobic,
      null,
      'Not enough workouts yet',
    );
  }
  return [
    aerobic,
    AreaScore(
      FitnessArea.speed,
      _clamp(1 + perWeek(i.hard) * 3.5),
      _per(i.hard, w, 'hard sessions'),
    ),
    AreaScore(
      FitnessArea.muscularEndurance,
      _clamp(1 + perWeek(i.circuits) * 3 + perWeek(i.strength)),
      i.circuits == 0
          ? 'No circuits or HIIT in $w weeks'
          : _per(i.circuits, w, 'circuits or HIIT sessions'),
    ),
    AreaScore(
      FitnessArea.strength,
      _clamp(1 + perWeek(i.strength) * 3),
      _per(i.strength, w, 'strength sessions'),
    ),
    AreaScore(
      FitnessArea.mobility,
      i.mobilitySelf?.clamp(1, 10),
      i.mobilitySelf == null ? 'Rate it yourself' : 'You rated this',
      self: true,
    ),
  ];
}

/// The lowest scored area, or null with none scored.
AreaScore? lowestArea(List<AreaScore> s) {
  AreaScore? low;
  for (final a in s) {
    if (a.score == null) continue;
    if (low == null || a.score! < low.score!) low = a;
  }
  return low;
}

/// Areas a season can push (mobility is kept every season instead).
const seasonAreas = [
  FitnessArea.strength,
  FitnessArea.speed,
  FitnessArea.muscularEndurance,
  FitnessArea.aerobic,
];

/// Weeks in a season, then the next starts.
const seasonWeeks = 12;

final class Season {
  const Season(this.area, this.start);
  final FitnessArea area;

  /// A Monday.
  final DateTime start;
  DateTime get end => start.add(const Duration(days: 7 * seasonWeeks));

  bool activeOn(DateTime day) => !day.isBefore(start) && day.isBefore(end);

  /// 0-based week of the season [day] is in.
  int weekOf(DateTime day) =>
      DateTime.utc(
        day.year,
        day.month,
        day.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays ~/
      7;
}

/// Four seasons back to back from [firstMonday], lowest area first
/// (unscored areas last), each area once.
List<Season> planSeasons(List<AreaScore> scores, DateTime firstMonday) {
  final byScore = {for (final s in scores) s.area: s.score};
  final order = [...seasonAreas]
    ..sort((a, b) => (byScore[a] ?? 11).compareTo(byScore[b] ?? 11));
  return [
    for (final (k, a) in order.indexed)
      Season(a, firstMonday.add(Duration(days: 7 * seasonWeeks * k))),
  ];
}

/// [n] days a day apart among [avail], [mine] first, never [longDay].
Set<int> spreadDays(Set<int> avail, Set<int> mine, int n, {int? longDay}) {
  final out = {...mine};
  for (final d in [2, 4, 6, 1, 3, 5, 7]) {
    if (out.length >= n) break;
    if (!avail.contains(d) || d == longDay || out.contains(d)) continue;
    if (out.every((x) => (x - d).abs() >= 2)) out.add(d);
  }
  return out;
}

/// [p] for a week in a season pushing [a]: strength takes three lift
/// days and one hard session; speed two hard sessions and two lifts;
/// muscular endurance HIIT in your sports, two lifts and one hard session;
/// aerobic one hard session and one lift (the easy volume is the point).
CoachPrefs prefsForSeason(CoachPrefs p, FitnessArea a) {
  Set<int> lifts(int n) =>
      spreadDays(p.days, p.liftDays, n, longDay: p.longDay);
  final (Set<int> l, int hard, Set<Sport> likes) = switch (a) {
    FitnessArea.strength => (lifts(3), 1, {...p.likes, Sport.strength}),
    FitnessArea.speed => (lifts(2), 2, p.likes),
    FitnessArea.muscularEndurance => (lifts(2), 1, {...p.likes, Sport.hiit}),
    FitnessArea.aerobic => (
      p.liftDays.isEmpty ? lifts(1) : p.liftDays,
      1,
      p.likes,
    ),
    FitnessArea.mobility => (
      p.liftDays,
      p.hardPerWeek,
      {...p.likes, Sport.yoga},
    ),
  };
  return CoachPrefs(
    goal: p.goal,
    likes: likes,
    days: p.days,
    maxMinutes: p.maxMinutes,
    dayMinutes: p.dayMinutes,
    longDay: p.longDay,
    liftDays: l,
    hardSessions: hard,
  );
}

/// One line on what a season does to your week.
String seasonLine(FitnessArea a) => switch (a) {
  FitnessArea.strength =>
    'Three lifts a week; one harder session and easy work keep your fitness.',
  FitnessArea.speed =>
    'Two short, fast sessions a week; two lifts keep your strength.',
  FitnessArea.muscularEndurance =>
    'Circuits and HIIT in your week, two lifts and one hard session.',
  FitnessArea.aerobic =>
    'Mostly easy volume with one harder session; one lift keeps strength.',
  FitnessArea.mobility => 'A yoga session in your week.',
};
