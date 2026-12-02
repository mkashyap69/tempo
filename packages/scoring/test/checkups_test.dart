import 'package:scoring/scoring.dart';
import 'package:test/test.dart';

void main() {
  final today = DateTime(2026, 12, 2);
  test('checkupStatus', () {
    expect(
      checkupStatus(CheckupKind.blood, null, today).state,
      CheckupState.never,
    );
    final due = checkupStatus(CheckupKind.blood, DateTime(2026, 9, 1), today);
    expect(due.state, CheckupState.due);
    expect(due.due, DateTime(2026, 12, 1));
    expect(
      checkupStatus(CheckupKind.blood, DateTime(2026, 9, 10), today).state,
      CheckupState.soon,
    );
    expect(
      checkupStatus(CheckupKind.bodyScan, DateTime(2026, 3, 1), today).state,
      CheckupState.onTrack,
    );
    expect(checkupDefs, hasLength(5));
  });

  group('focusVerdict', () {
    test('met the target and better: worked', () {
      expect(
        focusVerdict(before: 100, after: 40, target: 45, lower: true),
        FocusVerdict.worked,
      );
    });
    test('moved 10 %+ toward it: partly', () {
      expect(
        focusVerdict(before: 100, after: 80, target: 45, lower: true),
        FocusVerdict.partly,
      );
      expect(
        focusVerdict(before: 60, after: 100, target: 150),
        FocusVerdict.partly,
      );
    });
    test('flat or worse: not yet; missing: no data', () {
      expect(
        focusVerdict(before: 100, after: 98, target: 45, lower: true),
        FocusVerdict.notYet,
      );
      expect(focusVerdict(before: null, after: 3), FocusVerdict.noData);
    });
  });

  test('focusDay with extra days', () {
    final s = DateTime(2026, 9, 1);
    expect(focusDay(s, DateTime(2026, 12, 2)).done, isTrue);
    expect(focusDay(s, DateTime(2026, 12, 2), extraDays: 30).done, isFalse);
  });
}
