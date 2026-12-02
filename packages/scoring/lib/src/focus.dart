/// Your focus for 90 days (0.15.0): the one thing holding you back most,
/// ranked from data Tempo already has. One focus at a time; at day 90 you
/// retest and pick the next. From the "find the bottleneck" idea: fixing
/// everything at once fixes nothing.
library;

import 'dart:math';

/// What a focus works on.
enum FocusKind { sleepTiming, sleepLength, strength, aerobic, blood }

/// How sure Tempo is that this is a real gap.
enum FocusEvidence { clear, fair, oneTest }

/// How long a focus runs before its retest.
const focusDays = 90;

/// What Tempo knows, for ranking. Null = not known (no data).
final class FocusInputs {
  const FocusInputs({
    this.bedtimes = const [],
    this.recoveryAfterLate,
    this.sleptHours,
    this.needHours,
    this.strengthSessions6w,
    this.moderateMinutesWeek,
    this.labsOut = const [],
    this.goalIsStrength = false,
    this.bedTarget,
  });

  /// Tempo's bedtime tonight (minute of day), the target a sleep focus
  /// keeps; null = your usual bedtime.
  final int? bedTarget;

  /// Lights-out, minutes after midnight, last 14 nights.
  final List<int> bedtimes;

  /// Recovery after late nights minus after on-time ones (negative = worse).
  final double? recoveryAfterLate;

  /// Average hours asleep and needed, last 14 nights.
  final double? sleptHours, needHours;

  /// Strength sessions in the last 6 weeks (null: no workouts at all).
  final int? strengthSessions6w;

  /// Moderate-or-harder minutes a week, last 4 weeks (zones 2–5).
  final double? moderateMinutesWeek;

  /// Blood markers outside the usual range: (key, name, note).
  final List<(String, String, String)> labsOut;

  /// A strength block or Get stronger is the goal (strength is already it).
  final bool goalIsStrength;
}

/// One thing Tempo could work on, with how big the gap is (1 = clear).
final class FocusCandidate {
  const FocusCandidate({
    required this.kind,
    required this.gap,
    required this.evidence,
    required this.title,
    required this.why,
    required this.actions,
    this.labKey,
  });
  final FocusKind kind;
  final double gap;
  final FocusEvidence evidence;
  final String title, why;

  /// What the coach does differently for 90 days.
  final List<String> actions;

  /// The marker, for a blood focus.
  final String? labKey;
}

/// Night clock with times after midnight kept after the evening ones
/// (00:30 → 24:30), so a spread across midnight reads right.
int nightClock(int minute) => minute < 12 * 60 ? minute + 1440 : minute;

/// The spread of bedtimes: the 90th minus the 10th percentile, minutes.
/// Two outliers don't make it; a week that wanders does. Null under 5.
int? bedtimeSpread(List<int> bedtimes) {
  if (bedtimes.length < 5) return null;
  final x = [for (final b in bedtimes) nightClock(b)]..sort();
  int at(double q) => x[(q * (x.length - 1)).round()];
  return at(.9) - at(.1);
}

/// The middle bedtime (minute of day), for targets. Null when empty.
int? usualBedtime(List<int> bedtimes) {
  if (bedtimes.isEmpty) return null;
  final x = [for (final b in bedtimes) nightClock(b)]..sort();
  return x[x.length ~/ 2] % 1440;
}

/// The healthy spread a sleep-timing focus aims for.
const targetSpreadMin = 45;

String _hm(int m) =>
    m >= 60 ? '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} m'}' : '$m m';

String _clock(int m) {
  final x = ((m % 1440) + 1440) % 1440;
  return '${(x ~/ 60).toString().padLeft(2, '0')}:${(x % 60).toString().padLeft(2, '0')}';
}

/// The candidates with a real gap, biggest first, three at most.
///
/// Gaps are scaled so 1 is a clear one: a bedtime spread 45 min over the
/// target, 45 min a night under your need, six weeks without strength,
/// half of the 150 moderate minutes a week (WHO), a marker to ask a doctor
/// about. A blood marker is never more than "worth a doctor's view":
/// Tempo doesn't diagnose.
List<FocusCandidate> rankFocus(FocusInputs i) {
  final out = <FocusCandidate>[];

  final spread = bedtimeSpread(i.bedtimes);
  if (spread != null && spread > targetSpreadMin) {
    final hit = i.recoveryAfterLate;
    final bonus = hit != null && hit <= -5 ? .3 : 0.0;
    final bed = i.bedTarget ?? usualBedtime(i.bedtimes)!;
    out.add(
      FocusCandidate(
        kind: FocusKind.sleepTiming,
        gap: (spread - targetSpreadMin) / 45 + bonus,
        evidence: hit != null && hit <= -5
            ? FocusEvidence.clear
            : FocusEvidence.fair,
        title: 'Go to bed at the same time',
        why:
            'Your bedtime swings ${_hm(spread)} across the week.'
            '${hit != null && hit <= -5 ? ' After late nights your recovery is ${hit.abs().round()} points lower.' : ''}',
        actions: [
          'A bedtime target: in bed by ${_clock(bed)}, ±30 min',
          'The 21-day sleep plan for a steady rhythm: one habit a week',
          'A wind-down nudge before bed, every night',
          'A count of nights in the window on Today',
        ],
      ),
    );
  }

  final slept = i.sleptHours, need = i.needHours;
  if (slept != null && need != null && need - slept > .25) {
    final short = need - slept;
    out.add(
      FocusCandidate(
        kind: FocusKind.sleepLength,
        gap: short / .75,
        evidence: FocusEvidence.clear,
        title: 'Sleep longer',
        why:
            'You sleep ${_hm((slept * 60).round())} a night against a need of ${_hm((need * 60).round())}.',
        actions: [
          'The 21-day sleep plan for more sleep: bedtime steps earlier, 15 minutes a week',
          'A wind-down nudge before bed, every night',
          'Your average hours against your need, week by week',
        ],
      ),
    );
  }

  final lifts = i.strengthSessions6w;
  if (lifts != null && !i.goalIsStrength && lifts < 6) {
    out.add(
      FocusCandidate(
        kind: FocusKind.strength,
        gap: lifts == 0 ? 1.0 : (6 - lifts) / 6,
        evidence: FocusEvidence.fair,
        title: 'Add strength twice a week',
        why: lifts == 0
            ? 'No strength session in 6 weeks.'
            : 'Only $lifts strength ${lifts == 1 ? 'session' : 'sessions'} in 6 weeks.',
        actions: [
          'Two strength days in your week, a day apart',
          'A count of strength sessions on Today',
          'Back to your own lift days when the focus ends',
        ],
      ),
    );
  }

  final mod = i.moderateMinutesWeek;
  if (mod != null && mod < 150) {
    out.add(
      FocusCandidate(
        kind: FocusKind.aerobic,
        gap: (150 - mod) / 75,
        evidence: FocusEvidence.fair,
        title: 'Move more, a little harder',
        why:
            '${mod.round()} minutes a week at moderate effort or harder; 150 is the usual minimum.',
        actions: [
          'A weekly count toward 150 moderate minutes on Today',
          'Brisk walks count, and so do your sessions',
          'Your minutes week by week against the 150',
        ],
      ),
    );
  }

  for (final (key, name, note) in i.labsOut.take(1)) {
    out.add(
      FocusCandidate(
        kind: FocusKind.blood,
        gap: .9,
        evidence: FocusEvidence.oneTest,
        labKey: key,
        title: '$name: worth a doctor’s view',
        why:
            '$name was $note at your last test. Tempo doesn’t diagnose; a doctor can say what it means for you.',
        actions: [
          'A reminder to show your results to a doctor',
          'A retest date in your check-ups',
          'Nothing in your plan changes until a doctor says so',
        ],
      ),
    );
  }

  out.sort((a, b) => b.gap.compareTo(a.gap));
  return [
    for (final c in out)
      if (c.gap > .2) c,
  ].take(3).toList();
}

/// A focus measure over the last days, as the focus screen charts it.
/// Sleep timing: bedtime spread (lower is better). Sleep length: hours.
/// Strength: sessions in 2 weeks. Aerobic: moderate minutes a week.
/// Blood: none (its measure is the retest).
final class FocusMeasure {
  const FocusMeasure(this.label, this.unit, this.target, {this.lower = false});
  final String label, unit;
  final double? target;

  /// True when lower is better.
  final bool lower;
}

FocusMeasure? focusMeasure(FocusKind k, {double? needHours}) => switch (k) {
  FocusKind.sleepTiming => const FocusMeasure(
    'Bedtime spread',
    'min',
    targetSpreadMin + 0.0,
    lower: true,
  ),
  FocusKind.sleepLength => FocusMeasure('Hours asleep', 'h', needHours),
  FocusKind.strength => const FocusMeasure('Strength sessions', 'a week', 2),
  FocusKind.aerobic => const FocusMeasure('Moderate minutes', 'a week', 150),
  FocusKind.blood => null,
};

/// Whether [value] meets the measure's target.
bool focusMet(FocusMeasure m, double value) => m.target == null
    ? false
    : m.lower
    ? value <= m.target!
    : value >= m.target! - 1e-9;

/// Whether a night counts for a sleep-timing focus: lights-out within
/// [tolerance] minutes of [target].
bool inBedtimeWindow(int bedtime, int target, {int tolerance = 30}) =>
    (nightClock(bedtime) - nightClock(target)).abs() <= tolerance;

/// The day of the focus (0-based) and whether it's over. [extraDays]
/// when you kept it longer at the review.
({int day, bool done}) focusDay(
  DateTime start,
  DateTime today, {
  int extraDays = 0,
}) {
  final d = DateTime(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime(start.year, start.month, start.day)).inDays;
  return (day: max(0, d), done: d >= focusDays + extraDays);
}

/// Today's insights while a focus runs: the kinds about it, plus body
/// signals and wins, which always show. Null = no filter.
Set<String>? focusInsightKinds(FocusKind k) => switch (k) {
  FocusKind.sleepTiming ||
  FocusKind.sleepLength => const {'regularity', 'socialJetlag', 'sleepDebt'},
  FocusKind.strength => const {'strength', 'load'},
  FocusKind.aerobic => const {'brisk', 'load', 'stillStretch'},
  FocusKind.blood => null,
};

/// Kinds that show whatever the focus.
const focusAlwaysKinds = {'bodySignal', 'personalBest', 'experimentDone'};
