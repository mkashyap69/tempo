import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/screens/health_v2.dart';

DailyScore _day(
  DateTime d, {
  double slept = 7.5,
  double? recovery = 65,
  double strain = 10,
}) => DailyScore(
  date: dateKey(d),
  strain: strain,
  trimp: 0,
  hrMax: 190,
  sleptHours: slept,
  needHours: 7.5,
  napHours: 0,
  recovery: recovery,
  calibrating: false,
  algoVersion: 13,
  source: 'health',
  vitalsPenalty: 0,
);

/// 0.23.3: "How it connects" tells the week as a story across the areas.
void main() {
  final today = DateTime(2026, 12, 9); // a Wednesday
  List<DailyScore> month(Map<int, DailyScore Function(DateTime)> week) => [
    for (var i = 29; i >= 0; i--)
      (week[i] ?? _day)(today.subtract(Duration(days: i))),
  ];

  test('a short night, the dip after it, an easier day, back up', () {
    final days = month({
      3: (d) => _day(d, slept: 5.9, recovery: 38, strain: 6), // Sunday
      0: (d) => _day(d, recovery: 71),
    });
    final s = weekStory(days, today: today)!;
    expect(s.map((x) => x.$1), [
      HealthArea.sleep,
      HealthArea.heart,
      HealthArea.activity,
      HealthArea.heart,
    ]);
    expect(s[0].$2, 'A short night');
    expect(s[0].$3, startsWith('Sunday'));
    expect(s[1].$2, 'Recovery dipped to 38%');
    expect(s[1].$3, 'Sunday · after a 5h 54m night');
    expect(s[2].$2, 'Sunday went easier');
    expect(s[3].$2, 'Back to 71% today');
  });

  test('a steady week has no story: today’s chain instead', () {
    expect(weekStory(month({}), today: today), isNull);
  });

  test('a dip without short nights still tells the load', () {
    final days = month({1: (d) => _day(d, recovery: 40, strain: 16)});
    final s = weekStory(days, today: today)!;
    expect(s[0].$2, 'Sleep held steady');
    expect(s[1].$3, 'Yesterday · your lowest this week');
    expect(s[2].$2, 'Yesterday still went hard');
    expect(s[3].$2, 'Back to 65% today');
  });
}
