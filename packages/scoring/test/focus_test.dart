import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

void main() {
  group('bedtimeSpread', () {
    test('needs 5 nights', () {
      expect(bedtimeSpread([1380, 1390, 1400, 1410]), isNull);
    });
    test('reads across midnight', () {
      // 22:50 … 00:30: the 10th to 90th percentile spans 23:00 → 00:30.
      final b = [1370, 1380, 1390, 1400, 1410, 1420, 0, 10, 20, 30];
      expect(bedtimeSpread(b), 20 + 1440 - 1380);
    });
    test('usual bedtime past midnight', () {
      expect(usualBedtime([1410, 0, 10, 20, 1430]), 0);
    });
  });

  group('rankFocus', () {
    final wandering = [1320, 1330, 1350, 1380, 1400, 1430, 20, 60, 90, 100];

    test('nothing to work on: empty', () {
      expect(rankFocus(const FocusInputs()), isEmpty);
      expect(
        rankFocus(
          const FocusInputs(
            bedtimes: [1380, 1385, 1390, 1395, 1400],
            sleptHours: 7.6,
            needHours: 7.7,
            strengthSessions6w: 10,
            moderateMinutesWeek: 200,
          ),
        ),
        isEmpty,
      );
    });

    test('a wandering bedtime with a recovery hit leads, clearly', () {
      final r = rankFocus(
        FocusInputs(
          bedtimes: wandering,
          recoveryAfterLate: -9,
          strengthSessions6w: 2,
          moderateMinutesWeek: 220,
        ),
      );
      expect(r.first.kind, FocusKind.sleepTiming);
      expect(r.first.evidence, FocusEvidence.clear);
      expect(r.first.why, contains('9 points lower'));
      expect(r.map((c) => c.kind), contains(FocusKind.strength));
      expect(r.map((c) => c.kind), isNot(contains(FocusKind.aerobic)));
    });

    test('strength is skipped when it is already the goal', () {
      final r = rankFocus(
        const FocusInputs(strengthSessions6w: 0, goalIsStrength: true),
      );
      expect(r, isEmpty);
    });

    test('a blood marker only ever asks for a doctor', () {
      final r = rankFocus(
        const FocusInputs(labsOut: [('crp', 'hs-CRP', 'above 10 mg/L')]),
      );
      expect(r.single.kind, FocusKind.blood);
      expect(r.single.evidence, FocusEvidence.oneTest);
      expect(r.single.title, contains('doctor'));
      expect(
        r.single.actions.join(' '),
        contains('Nothing in your plan changes'),
      );
    });

    test('three at most, biggest first', () {
      final r = rankFocus(
        FocusInputs(
          bedtimes: wandering,
          sleptHours: 5.5,
          needHours: 7.5,
          strengthSessions6w: 0,
          moderateMinutesWeek: 30,
          labsOut: const [('crp', 'hs-CRP', 'high')],
        ),
      );
      expect(r, hasLength(3));
      for (var k = 1; k < r.length; k++) {
        expect(r[k - 1].gap, greaterThanOrEqualTo(r[k].gap));
      }
      expect(r.first.kind, FocusKind.sleepTiming); // a 3 h 20 m spread
      expect(r.map((c) => c.kind), isNot(contains(FocusKind.blood)));
    });
  });

  test('measures and windows', () {
    final m = focusMeasure(FocusKind.sleepTiming)!;
    expect(focusMet(m, 40), isTrue);
    expect(focusMet(m, 50), isFalse);
    expect(focusMet(focusMeasure(FocusKind.strength)!, 2), isTrue);
    expect(focusMeasure(FocusKind.blood), isNull);
    expect(inBedtimeWindow(10, 1420), isTrue); // 00:10 vs 23:40
    expect(inBedtimeWindow(60, 1380), isFalse);
  });

  test('focusDay', () {
    final s = DateTime(2026, 11, 23);
    expect(focusDay(s, DateTime(2026, 12, 15, 9)).day, 22);
    expect(focusDay(s, DateTime(2027, 2, 21)).done, isTrue);
    expect(focusDay(s, DateTime(2026, 11, 20)).day, 0);
  });
}
