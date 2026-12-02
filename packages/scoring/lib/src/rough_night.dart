/// The rough-night plan (0.17.0): after a short or late night, what to do
/// instead of sleeping in. Keeping your wake time keeps tonight's
/// sleepiness on time; daylight early sets the clock; a short early nap
/// pays some back without costing tonight.
library;

/// A night counts as rough when it was 90+ minutes under your need, or
/// lights-out came 2+ hours after your usual and you slept under need.
bool isRoughNight({
  double? sleptHours,
  double? needHours,
  int? bedtime,
  int? usualBed,
}) {
  if (sleptHours == null || needHours == null || sleptHours <= 0) {
    return false;
  }
  final short = needHours - sleptHours;
  if (short >= 1.5) return true;
  if (bedtime == null || usualBed == null || short <= 0) return false;
  int night(int m) => m < 12 * 60 ? m + 1440 : m;
  return night(bedtime) - night(usualBed) >= 120;
}

final class RoughStep {
  const RoughStep(this.id, this.title, this.detail, this.at, {this.done});
  final String id, title, detail;

  /// When, minute of day (null: any time).
  final int? at;

  /// Read from data (the wake-up), or null when you tick it yourself.
  final bool? done;
}

/// Latest time a nap stays harmless for tonight (15:00).
const napLatest = 15 * 60;

/// Where the nap goes: about seven hours after your usual wake, never
/// after [napLatest] minus the nap.
int napMinute(int usualWake) =>
    (usualWake + 7 * 60 - 20).clamp(12 * 60, napLatest - 20);

String _hm(int m) {
  final x = ((m % 1440) + 1440) % 1440;
  return '${(x ~/ 60).toString().padLeft(2, '0')}:${(x % 60).toString().padLeft(2, '0')}';
}

/// The five steps for the day after a rough night. [wokeAt] is this
/// morning's wake (minute of day) when known.
List<RoughStep> roughNightPlan({
  required int usualWake,
  required int usualBed,
  int? wokeAt,
}) {
  final keptWake = wokeAt == null ? null : (wokeAt - usualWake).abs() <= 30;
  final light = (usualWake + 120).clamp(7 * 60, 10 * 60);
  return [
    RoughStep(
      'wake',
      'Up at your usual time',
      wokeAt == null
          ? 'Around ${_hm(usualWake)}, even after a late night'
          : keptWake!
          ? 'Done: ${_hm(wokeAt)}, from your sleep data'
          : 'Up at ${_hm(wokeAt)}; tomorrow, ${_hm(usualWake)} again',
      usualWake,
      done: keptWake,
    ),
    RoughStep(
      'daylight',
      'Daylight before ${_hm(light)}',
      '10 minutes outside sets tonight’s sleep on time',
      light - 30,
    ),
    const RoughStep(
      'lighter',
      'A lighter day',
      'A walk or easy session; no intervals',
      null,
    ),
    RoughStep(
      'nap',
      'Nap 20 min, before ${_hm(napLatest)}',
      'Optional. Longer or later costs you tonight',
      napMinute(usualWake),
    ),
    RoughStep(
      'bed',
      'Bed at your usual time',
      'Not hours early: around ${_hm(usualBed)}',
      usualBed,
    ),
  ];
}
