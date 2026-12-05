import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

void main() {
  test('auto_late_meal: within 3 h of sleep', () {
    final sleep = DateTime(2026, 12, 2, 23);
    Map<String, bool> e(int h, int m) => autoEntries(
      AutoFacts(sleepStart: sleep, lastMeal: DateTime(2026, 12, 2, h, m)),
    );
    expect(e(21, 0)['auto_late_meal'], isTrue);
    expect(e(20, 0)['auto_late_meal'], isFalse);
    expect(
      autoEntries(AutoFacts(sleepStart: sleep)).containsKey('auto_late_meal'),
      isFalse,
    );
    expect(journalByKey['auto_late_meal']!.automatic, isTrue);
  });

  test('daylight nudge: quiet, only when asked for', () {
    final now = DateTime(2026, 10, 5, 6);
    NudgeContext ctx(DateTime? at) => NudgeContext(
      now: now,
      wake: 6 * 60 + 30,
      bedtime: 22 * 60 + 30,
      today: const NudgeDay(title: 'Rest', minutes: 0, rest: true),
      kinds: defaultKinds,
      daylightAt: at,
    );
    expect(
      planNudges(ctx(null)).map((n) => n.kind),
      isNot(contains(NudgeKind.daylight)),
    );
    final n = planNudges(ctx(DateTime(2026, 10, 5, 7, 15)))
        .where((n) => n.kind == NudgeKind.daylight);
    expect(n, hasLength(1));
    expect(n.single.level, NudgeLevel.passive);
  });

  test('quiet hours you set replace bedtime to wake (0.20.0)', () {
    final now = DateTime(2026, 10, 5, 6);
    NudgeContext ctx({int? qs, int? qe}) => NudgeContext(
      now: now,
      wake: 6 * 60 + 30,
      bedtime: 22 * 60 + 30,
      today: const NudgeDay(title: 'Rest', minutes: 0, rest: true),
      kinds: defaultKinds,
      daylightAt: DateTime(2026, 10, 5, 7, 15),
      quietStart: qs,
      quietEnd: qe,
    );
    bool light(NudgeContext c) =>
        planNudges(c).any((n) => n.kind == NudgeKind.daylight);
    expect(light(ctx()), isTrue); // 07:15 is after the 06:30 wake
    expect(light(ctx(qs: 22 * 60, qe: 7 * 60 + 30)), isFalse);
    expect(light(ctx(qs: 22 * 60, qe: 7 * 60)), isTrue);
  });

  test('a health alert waits for the end of your quiet hours', () {
    final c = NudgeContext(
      now: DateTime(2026, 10, 5, 2),
      wake: 6 * 60 + 30,
      bedtime: 22 * 60 + 30,
      today: const NudgeDay(title: 'Rest', minutes: 0, rest: true),
      kinds: defaultKinds,
      illness: true,
      quietStart: 22 * 60,
      quietEnd: 7 * 60 + 30,
    );
    final h = planNudges(c).where((n) => n.kind == NudgeKind.health);
    expect(h.single.fireAt, DateTime(2026, 10, 5, 8));
  });
}
