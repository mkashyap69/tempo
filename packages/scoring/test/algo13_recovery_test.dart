import 'dart:math';

import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

/// Algo 13, from the owner's backup (29 Nov 2026): load judged like with
/// like, and a sleep normal never above meeting the need, so a day at your
/// normal reads about 50 instead of about 42.
void main() {
  final day = DateTime(2026, 11, 29);
  const need = 7.8;
  DailyScore past(
    int daysAgo, {
    double strain = 4,
    double slept = 8,
    double rhr = 47,
    double stress = 8,
  }) => DailyScore(
    date: day.subtract(Duration(days: daysAgo)),
    strain: strain,
    trimp: 0,
    hrMax: 189,
    sleptHours: slept,
    baseNeedHours: need,
    rhr: rhr,
    rhrKind: rhrFromSleep,
    hrvProxy: stress,
    calibrating: false,
  );
  List<RecoveryPart> inputs(
    List<DailyScore> history, {
    double sufficiency = 100,
    double rhr = 47,
    double stress = 8,
    DateTime? on,
  }) => recoveryInputsFor(
    stress: stress,
    hrvMs: null,
    rhr: rhr,
    rhrKind: rhrFromSleep,
    sufficiency: sufficiency,
    normal: history.take(30).toList(),
    baseHours: need,
    day: on ?? day,
    history: history,
  );
  RecoveryInput part(List<RecoveryPart> ps, String k) =>
      ps.firstWhere((x) => x.key == k).input;

  // Training on Mon, Tue, Thu and Sat at 10–17, rest days at 1–3.
  double strainOn(DateTime d, Random rng) => switch (d.weekday) {
    DateTime.monday ||
    DateTime.tuesday ||
    DateTime.thursday ||
    DateTime.saturday => 10 + rng.nextDouble() * 7,
    _ => 1 + rng.nextDouble() * 2,
  };

  group('sleep', () {
    // Usual night 9.2 h on a 7.8 h need: 118 %.
    final long = [for (var i = 1; i < 30; i++) past(i, slept: 9.2)];

    test('a night that meets your need never reads below your usual', () {
      final met = part(inputs(long, sufficiency: 105), 'sleep');
      expect(met.baseline!.mean, sleepNormalCap);
      expect(met.z!, greaterThan(0));
      expect(part(inputs(long, sufficiency: 100), 'sleep').z, 0);
    });

    test('a short night still hurts', () {
      expect(part(inputs(long, sufficiency: 85), 'sleep').z!, lessThan(-1));
    });

    test('below the need it is still you against you', () {
      // A usual 90 %: a 90 % night is about usual, an 80 % one is short.
      final short = [for (var i = 1; i < 30; i++) past(i, slept: .9 * need)];
      final usual = part(inputs(short, sufficiency: 90), 'sleep');
      expect(usual.baseline!.mean, closeTo(90, 1e-9));
      expect(usual.z!.abs(), lessThan(1e-9));
      expect(part(inputs(short, sufficiency: 80), 'sleep').z!, lessThan(-.5));
    });
  });

  group('load', () {
    final rng = Random(7);
    final week = [
      for (var i = 1; i <= 28; i++)
        past(i, strain: strainOn(day.subtract(Duration(days: i)), rng)),
    ];

    test('a day of your usual training is neutral', () {
      // 29 Nov is a Sunday: yesterday was a training Saturday.
      final usualHard = quantile([for (final d in week) d.strain], .75)!;
      final h = [past(1, strain: usualHard), ...week.skip(1)];
      expect(part(inputs(h), 'load').z, 0);
    });

    test('a harder day than your usual still pulls recovery down', () {
      final z19 = part(inputs([past(1, strain: 19), ...week.skip(1)]), 'load');
      final z21 = part(inputs([past(1, strain: 21), ...week.skip(1)]), 'load');
      expect(z19.z!, lessThan(-.3));
      expect(z21.z!, lessThan(z19.z!));
    });

    test('three hard days in a row pull down through the 3-day mean', () {
      // Each at your usual hard day, so yesterday alone wouldn't count.
      final usualHard = quantile([for (final d in week) d.strain], .75)!;
      final h = [
        for (var i = 1; i <= 3; i++) past(i, strain: usualHard),
        ...week.skip(3),
      ];
      expect(part(inputs(h), 'load').z!, lessThan(0));
    });
  });

  // 90 days of a steady person: resting HR, stress and sleep wobble around
  // their own normal and training follows the week. The last 30 are
  // scored: their mean and the days load took points.
  ({double avg, int loadHit, int n}) month({required double sleptMean}) {
    final rng = Random(11);
    double gauss() {
      final u = 1 - rng.nextDouble(), v = rng.nextDouble();
      return sqrt(-2 * log(u)) * cos(2 * pi * v);
    }

    final start = day.subtract(const Duration(days: 90));
    final days = <DailyScore>[];
    final scores = <double>[];
    var loadHit = 0;
    for (var i = 0; i < 90; i++) {
      final d = start.add(Duration(days: i));
      final slept = sleptMean + .6 * gauss(), rhr = 47 + 1.5 * gauss();
      final stress = 8 + 1.5 * gauss();
      final history = days.reversed.toList();
      if (i >= 60) {
        final parts = recoveryInputsFor(
          stress: stress,
          hrvMs: null,
          rhr: rhr,
          rhrKind: rhrFromSleep,
          sufficiency: sleepSufficiency(slept, need),
          normal: history.take(30).toList(),
          baseHours: need,
          day: d,
          history: history,
        );
        scores.add(recoveryScore([for (final x in parts) x.input])!);
        if ((part(parts, 'load').z ?? 0) < 0) loadHit++;
      }
      days.add(
        DailyScore(
          date: d,
          strain: strainOn(d, rng),
          trimp: 0,
          hrMax: 189,
          sleptHours: slept,
          baseNeedHours: need,
          rhr: rhr,
          rhrKind: rhrFromSleep,
          hrvProxy: stress,
          calibrating: false,
        ),
      );
    }
    final avg = scores.reduce((a, b) => a + b) / scores.length;
    return (avg: avg, loadHit: loadHit, n: scores.length);
  }

  test('a training month at your normal, sleeping your need, averages 50', () {
    final m = month(sleptMean: need);
    expect(m.avg, closeTo(50, 4));
    // Load takes points on the harder days only, not on most of them.
    expect(m.loadHit, lessThanOrEqualTo(m.n * .4));
  });

  test('sleeping past your need every night scores above that', () {
    // The owner's pattern: 8.6 h on a 7.8 h need. Algo 12 judged each night
    // against that usual and took points for nights that still met the need.
    expect(
      month(sleptMean: 8.6).avg,
      greaterThan(month(sleptMean: need).avg + 4),
    );
  });
}
