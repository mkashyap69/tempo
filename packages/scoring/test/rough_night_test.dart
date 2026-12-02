import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

void main() {
  group('isRoughNight', () {
    test('90+ minutes under need', () {
      expect(isRoughNight(sleptHours: 5.9, needHours: 7.5), isTrue);
      expect(isRoughNight(sleptHours: 6.2, needHours: 7.5), isFalse);
    });
    test('two hours late and short', () {
      // Usual 23:00, last night 01:10, slept 6.8 of 7.5.
      expect(
        isRoughNight(
          sleptHours: 6.8,
          needHours: 7.5,
          bedtime: 70,
          usualBed: 1380,
        ),
        isTrue,
      );
      // Late but slept enough: not rough.
      expect(
        isRoughNight(
          sleptHours: 7.6,
          needHours: 7.5,
          bedtime: 70,
          usualBed: 1380,
        ),
        isFalse,
      );
    });
    test('no data: not rough', () {
      expect(isRoughNight(), isFalse);
      expect(isRoughNight(sleptHours: 0, needHours: 8), isFalse);
    });
  });

  test('the plan: wake read from data, nap before 15:00', () {
    final p = roughNightPlan(usualWake: 405, usualBed: 1365, wokeAt: 410);
    expect(p.map((s) => s.id), ['wake', 'daylight', 'lighter', 'nap', 'bed']);
    expect(p.first.done, isTrue);
    expect(p.first.detail, contains('06:50'));
    expect(p[3].at! + 20, lessThanOrEqualTo(napLatest));
    final late = roughNightPlan(usualWake: 405, usualBed: 1365, wokeAt: 540);
    expect(late.first.done, isFalse);
    expect(roughNightPlan(usualWake: 405, usualBed: 1365).first.done, isNull);
  });

  test('napMinute', () {
    expect(napMinute(6 * 60), 12 * 60 + 40);
    expect(napMinute(9 * 60), napLatest - 20);
    expect(napMinute(4 * 60), 12 * 60);
  });

  test('the nap nudge only with a nap time, after a rough night', () {
    final now = DateTime(2026, 10, 5, 9);
    NudgeContext ctx(DateTime? nap) => NudgeContext(
      now: now,
      wake: 6 * 60 + 30,
      bedtime: 22 * 60 + 30,
      today: const NudgeDay(title: 'Rest', minutes: 0, rest: true),
      kinds: defaultKinds,
      napAt: nap,
    );
    expect(
      planNudges(ctx(null)).map((n) => n.kind),
      isNot(contains(NudgeKind.nap)),
    );
    final n = planNudges(ctx(DateTime(2026, 10, 5, 13, 20)))
        .where((n) => n.kind == NudgeKind.nap);
    expect(n, hasLength(1));
    expect(n.single.title, 'Nap window');
    // Already past: nothing.
    expect(
      planNudges(ctx(DateTime(2026, 10, 5, 8))).map((n) => n.kind),
      isNot(contains(NudgeKind.nap)),
    );
  });
}
