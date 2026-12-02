/// Check-ups (0.18.0): the slow numbers a watch can't see, each with how
/// often to retest it. Feeds the balance check, Tempo Age and the next
/// 90-day focus.
library;

enum CheckupKind { runTest, blood, strengthTest, bodyMeasures, bodyScan }

enum CheckupState { never, due, soon, onTrack }

final class CheckupDef {
  const CheckupDef(this.kind, this.name, this.what, this.everyDays);
  final CheckupKind kind;
  final String name, what;
  final int everyDays;
}

const checkupDefs = [
  CheckupDef(
    CheckupKind.runTest,
    '12-minute run test',
    'Run as far as you can in 12 minutes, or race a 5K. Sets your paces.',
    91,
  ),
  CheckupDef(
    CheckupKind.blood,
    'Blood test',
    'The routine markers in Blood markers.',
    91,
  ),
  CheckupDef(
    CheckupKind.strengthTest,
    'Strength test',
    'A heavy set of 3–5 on squat, bench and deadlift, or your main lifts.',
    91,
  ),
  CheckupDef(
    CheckupKind.bodyMeasures,
    'Weight and waist',
    'Weight from a scale; waist by tape at the navel.',
    30,
  ),
  CheckupDef(
    CheckupKind.bodyScan,
    'Body composition scan',
    'DEXA or similar, optional. Sharpens lean mass and Tempo Age.',
    365,
  ),
];

CheckupDef checkupDef(CheckupKind k) =>
    checkupDefs.firstWhere((d) => d.kind == k);

/// When it's next due and how it stands on [today]. "Soon" is within two
/// weeks of due.
({DateTime? due, CheckupState state}) checkupStatus(
  CheckupKind k,
  DateTime? last,
  DateTime today,
) {
  if (last == null) return (due: null, state: CheckupState.never);
  final d = checkupDef(k);
  final due = DateTime(last.year, last.month, last.day + d.everyDays);
  final t = DateTime(today.year, today.month, today.day);
  final left = due.difference(t).inDays;
  return (
    due: due,
    state: left <= 0
        ? CheckupState.due
        : left <= 14
        ? CheckupState.soon
        : CheckupState.onTrack,
  );
}

/// The day-90 verdict on a focus: did the measure move toward its target
/// against the two weeks before? [lower] when lower is better.
enum FocusVerdict { worked, partly, notYet, noData }

FocusVerdict focusVerdict({
  double? before,
  double? after,
  double? target,
  bool lower = false,
}) {
  if (before == null || after == null) return FocusVerdict.noData;
  final better = lower ? after < before : after > before;
  final met = target != null && (lower ? after <= target : after >= target);
  if (met && better) return FocusVerdict.worked;
  if (met) return FocusVerdict.worked;
  final change =
      (after - before).abs() / (before.abs() < 1e-9 ? 1 : before.abs());
  if (better && change >= .1) return FocusVerdict.partly;
  return FocusVerdict.notYet;
}
