import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

void main() {
  AreaScore of(List<AreaScore> s, FitnessArea a) =>
      s.firstWhere((x) => x.area == a);

  test('a runner who stopped lifting: strength lowest', () {
    final s = balanceScores(
      const BalanceInputs(
        strength: 0,
        hard: 6,
        circuits: 3,
        vo2max: 49,
        vo2Measured: true,
        age: 36,
      ),
    );
    expect(of(s, FitnessArea.strength).score, 1);
    expect(of(s, FitnessArea.speed).score, 5); // 1 + 1/wk × 3.5
    expect(of(s, FitnessArea.aerobic).score, greaterThan(5));
    expect(of(s, FitnessArea.mobility).score, isNull);
    expect(lowestArea(s)!.area, FitnessArea.strength);
  });

  test('aerobic from minutes when there is no VO₂ max', () {
    final s = balanceScores(const BalanceInputs(moderateMinutesWeek: 150));
    expect(of(s, FitnessArea.aerobic).score, 5);
    expect(
      of(balanceScores(const BalanceInputs()), FitnessArea.aerobic).score,
      isNull,
    );
  });

  test('scores stay within 1–10', () {
    final s = balanceScores(
      const BalanceInputs(
        strength: 60,
        circuits: 60,
        hard: 60,
        moderateMinutesWeek: 900,
        mobilitySelf: 14,
      ),
    );
    for (final a in s) {
      expect(a.score, inInclusiveRange(1, 10));
    }
  });

  test('planSeasons: lowest first, 12 weeks each, back to back', () {
    final s = balanceScores(
      const BalanceInputs(strength: 0, hard: 6, circuits: 3, vo2max: 49),
    );
    final mon = DateTime(2027, 2, 22);
    final seasons = planSeasons(s, mon);
    expect(seasons.first.area, FitnessArea.strength);
    expect(seasons.map((x) => x.area).toSet(), hasLength(4));
    expect(seasons[1].start, mon.add(const Duration(days: 84)));
    expect(seasons.first.activeOn(DateTime(2027, 5, 16)), isTrue);
    expect(seasons.first.activeOn(DateTime(2027, 5, 17)), isFalse);
    expect(seasons.first.weekOf(DateTime(2027, 3, 10)), 2);
  });

  group('prefsForSeason', () {
    const base = CoachPrefs(
      goal: Goal.fitness,
      likes: {Sport.running},
      days: {1, 2, 3, 4, 5, 6, 7},
      maxMinutes: 60,
      longDay: 7,
    );
    test('strength: three lifts a day apart, not the long day', () {
      final p = prefsForSeason(base, FitnessArea.strength);
      expect(p.liftDays, {2, 4, 6});
      expect(p.hardPerWeek, 1);
      expect(p.likes, contains(Sport.strength));
    });
    test('speed: two hard sessions', () {
      final p = prefsForSeason(base, FitnessArea.speed);
      expect(p.hardPerWeek, 2);
      expect(p.liftDays, hasLength(2));
    });
    test('muscular endurance adds HIIT', () {
      expect(
        prefsForSeason(base, FitnessArea.muscularEndurance).likes,
        contains(Sport.hiit),
      );
    });
    test('the plan follows: strength days in the week', () {
      final week = weekPlan(prefsForSeason(base, FitnessArea.strength));
      final lifts = [
        for (final s in week)
          if (s.sport == Sport.strength) s,
      ];
      expect(lifts.length, greaterThanOrEqualTo(3));
    });
  });

  test('spreadDays keeps yours', () {
    expect(spreadDays({1, 2, 3, 4, 5}, {5}, 2), {5, 2});
    expect(spreadDays({1, 2}, {}, 3), {2});
  });
}
