import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import '../core/checkups.dart' show dueCount;
import '../core/format.dart';
import '../core/longevity_service.dart' show decodeContributors;
import '../core/today.dart' show TodayData, appNow;
import '../design/air.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'balance.dart' show BalanceScreen;
import 'baselines.dart';
import 'biomarker.dart' show yearsText, yearsTone;
import 'body_check.dart' show BodyCheckCard;
import 'calendar.dart';
import 'cardio_load.dart' show CardioLoadScreen;
import 'checkups.dart' show CheckupsScreen, checkupsProvider;
import 'day_timeline.dart' show DayTimelineScreen;
import 'focus.dart' show FocusCard;
import 'health_v3.dart'
    show NormalBandChart, scores30Provider, weightTrendProvider;
import 'coach.dart' show CardioLoadCard;
import 'today_charts.dart' show ZoneDonutCard, LoadGaugeCard;
import 'highlight.dart' show DiscoveriesSection;
import 'labs.dart' show LabsScreen;
import 'longevity.dart';
import 'nav.dart';
import 'night_detail.dart' show NightDetailScreen;
import 'recovery.dart' show RecoveryScreen;
import 'shared.dart' show contributors;
import 'sleep.dart' show SleepScreen;
import 'sleep_type.dart' show SleepPlanRow;
import 'strain.dart' show StrainScreen;
import 'stress.dart' show StressScreen;
import 'today_more.dart' show MomentCard;
import 'today_tiles.dart' show TodayTiles;
import 'trends.dart' show TrendsScreen;
import 'weekly_review.dart';
import 'workouts.dart' show WorkoutsScreen;

/// Health v2 (canvas "Health v2 · Tempo Age first"): Tempo Age as the
/// headline, four areas that shape it, how they connected today, the
/// week, what moves your numbers, and the rest one tap away.
enum HealthArea { sleep, heart, activity, fitness }

String areaName(HealthArea a) => switch (a) {
  HealthArea.sleep => 'Sleep',
  HealthArea.heart => 'Heart',
  HealthArea.activity => 'Activity',
  HealthArea.fitness => 'Fitness',
};

Color areaColor(BuildContext context, HealthArea a) {
  final s = context.s;
  return switch (a) {
    HealthArea.sleep => s.sleepChannel,
    HealthArea.heart => s.recHigh,
    HealthArea.activity => s.strain[2],
    HealthArea.fitness => s.recMid,
  };
}

/// The Tempo Age levers an area holds.
bool _inArea(HealthArea a, sc.Lever l) => switch (a) {
  HealthArea.sleep => sc.groupOf(l) == sc.AgeGroup.sleep,
  HealthArea.heart => l == sc.Lever.restingHr || l == sc.Lever.stress,
  HealthArea.activity => sc.groupOf(l) == sc.AgeGroup.activity,
  HealthArea.fitness => l == sc.Lever.fitness || l == sc.Lever.leanMass,
};

/// The recovery inputs an area holds (keys of [contributors]).
const _recoveryKeys = {
  HealthArea.sleep: {'sleep'},
  HealthArea.heart: {'hrv', 'rhr', 'stress'},
  HealthArea.activity: <String>{},
  HealthArea.fitness: <String>{},
};

/// One area as the tiles and its page show it.
final class AreaNow {
  const AreaNow({
    required this.area,
    required this.word,
    required this.value,
    required this.sub,
    required this.series,
    this.years,
    this.tone = 0,
    this.lo,
    this.hi,
  });
  final HealthArea area;
  final String word, value, sub;

  /// Days oldest first (null = no reading), for the tile line and chart.
  final List<double?> series;

  /// Your normal as a band for the chart.
  final double? lo, hi;

  /// Years this area adds to Tempo Age (negative = younger).
  final double? years;

  /// −1 worse than your normal, 0 usual, +1 better.
  final int tone;
}

double? _mean(Iterable<double?> xs) {
  final v = [for (final x in xs) ?x];
  return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
}

double? _sd(Iterable<double?> xs) {
  final v = [for (final x in xs) ?x];
  if (v.length < 2) return null;
  final m = v.reduce((a, b) => a + b) / v.length;
  return math.sqrt(
    v.fold<double>(0, (a, x) => a + (x - m) * (x - m)) / (v.length - 1),
  );
}

String _signed(double v, String unit, {int dp = 0}) {
  final a = v.abs().toStringAsFixed(dp);
  return v >= 0 ? '▲ $a$unit' : '▼ $a$unit';
}

/// Every area from the last 30 days, today and Tempo Age.
List<AreaNow> areasNow(
  List<st.DailyScore> days,
  TodayData? t,
  LongevityData? d,
) {
  double? years(HealthArea a) {
    final cs = d?.contributors ?? const <sc.Contributor>[];
    final mine = [
      for (final c in cs)
        if (_inArea(a, c.lever)) c,
    ];
    return mine.isEmpty ? null : mine.fold<double>(0, (s, c) => s + c.years);
  }

  final last14 = days.length > 14 ? days.sublist(days.length - 14) : days;

  // Sleep: last night against the 30 nights before it.
  final slept = [for (final x in days) x.sleptHours];
  final lastIdx = slept.lastIndexWhere((h) => h != null && h > 0);
  final AreaNow sleep;
  if (lastIdx < 0) {
    sleep = AreaNow(
      area: HealthArea.sleep,
      word: 'No nights yet',
      value: '—',
      sub: 'Wear your watch to bed',
      series: [for (final x in last14) x.sleptHours],
      years: years(HealthArea.sleep),
    );
  } else {
    final last = slept[lastIdx]!;
    final before = slept.sublist(0, lastIdx);
    final normal = _mean(before);
    final sd = _sd(before);
    final diffMin = normal == null ? null : (last - normal) * 60;
    sleep = AreaNow(
      area: HealthArea.sleep,
      word: diffMin == null
          ? 'Learning'
          : diffMin < -20
          ? 'Short'
          : diffMin > 20
          ? 'Plenty'
          : 'Usual',
      value: hmShort(last),
      sub: diffMin == null
          ? 'last night'
          : diffMin.abs() < 5
          ? 'right on your normal'
          : '${_signed(diffMin, 'm')} vs your normal',
      tone: diffMin == null
          ? 0
          : diffMin < -20
          ? -1
          : diffMin > 20
          ? 1
          : 0,
      series: [for (final x in last14) x.sleptHours],
      lo: normal == null || sd == null ? null : normal - sd / 2,
      hi: normal == null || sd == null ? null : normal + sd / 2,
      years: years(HealthArea.sleep),
    );
  }

  // Heart: HRV when the watch measures it, else resting heart rate.
  final hasHrv = days.any((x) => x.hrv != null);
  final hs = [for (final x in days) hasHrv ? x.hrv : x.rhr];
  final hIdx = hs.lastIndexWhere((v) => v != null);
  final AreaNow heart;
  if (hIdx < 0) {
    heart = AreaNow(
      area: HealthArea.heart,
      word: 'No readings',
      value: '—',
      sub: 'Overnight heart rate shows here',
      series: const [],
      years: years(HealthArea.heart),
    );
  } else {
    final v = hs[hIdx]!;
    final before = hs.sublist(0, hIdx);
    final m = _mean(before), sd = _sd(before);
    var z = m == null || sd == null || sd == 0 ? null : (v - m) / sd;
    if (z != null && !hasHrv) z = -z; // a lower resting HR is better
    final rhr = days[hIdx].rhr;
    heart = AreaNow(
      area: HealthArea.heart,
      word: z == null
          ? 'Learning'
          : z > .5
          ? 'Strong'
          : z < -.5
          ? 'Strained'
          : 'Steady',
      value: hasHrv ? 'HRV ${v.round()}' : 'RHR ${v.round()}',
      sub: [
        if (m != null) _signed(v - m, hasHrv ? ' ms' : ' bpm'),
        if (hasHrv && rhr != null) 'RHR ${rhr.round()}',
        if (m == null) 'last night',
      ].join(' · '),
      tone: z == null
          ? 0
          : z > .5
          ? 1
          : z < -.5
          ? -1
          : 0,
      series: [for (final x in last14) hasHrv ? x.hrv : x.rhr],
      lo: m == null || sd == null ? null : m - sd / 2,
      hi: m == null || sd == null ? null : m + sd / 2,
      years: years(HealthArea.heart),
    );
  }

  // Activity: this week's strain against your usual load.
  final week = days.length > 7 ? days.sublist(days.length - 7) : days;
  final weekAvg = _mean([for (final x in week) x.strain]);
  final load = t?.load.status;
  final learning = load == null || load == sc.LoadStatus.learning;
  final activity = AreaNow(
    area: HealthArea.activity,
    word: learning ? 'Learning' : loadWord(load),
    value: weekAvg == null ? '—' : 'Strain ${weekAvg.toStringAsFixed(1)}',
    sub: 'a day this week',
    tone: switch (load) {
      sc.LoadStatus.detraining => -1,
      sc.LoadStatus.overreaching => -1,
      _ => 0,
    },
    series: [for (final x in last14) x.strain],
    years: years(HealthArea.activity),
  );

  // Fitness: VO₂ max from Tempo Age.
  final vo2 = d?.contributors
      .where((c) => c.lever == sc.Lever.fitness)
      .firstOrNull;
  final fy = years(HealthArea.fitness);
  // VO₂ max as Tempo Age saw it each day (it isn't a daily score).
  final vHist = d == null ? const <(DateTime, double)>[] : vo2History(d);
  final v14 = vHist.length > 14 ? vHist.sublist(vHist.length - 14) : vHist;
  final monthAgo = vo2 == null
      ? null
      : vHist
            .where(
              (x) => !x.$1.isAfter(
                vHist.last.$1.subtract(const Duration(days: 28)),
              ),
            )
            .lastOrNull;
  final fitness = AreaNow(
    area: HealthArea.fitness,
    word: vo2 == null
        ? 'Not measured'
        : vo2.years <= -.5
        ? 'Strong'
        : vo2.years >= .5
        ? 'Room to grow'
        : 'Average',
    value: vo2 == null ? '—' : 'VO₂ ${vo2.value.toStringAsFixed(1)}',
    sub: vo2 == null
        ? 'A run with your watch sets it'
        : monthAgo != null && (vo2.value - monthAgo.$2).abs() >= .1
        ? '${_signed(vo2.value - monthAgo.$2, '', dp: 1)} this month'
        : 'for your age',
    tone: vo2 == null
        ? 0
        : vo2.years <= -.5
        ? 1
        : vo2.years >= .5
        ? -1
        : 0,
    series: [for (final x in v14) x.$2],
    years: fy,
  );
  return [sleep, heart, activity, fitness];
}

/// VO₂ max per day from Tempo Age's saved snapshots, oldest first.
List<(DateTime, double)> vo2History(LongevityData d) {
  final out = <(DateTime, double)>[];
  final rows = d.history.length > 60
      ? d.history.sublist(d.history.length - 60)
      : d.history;
  for (final r in rows) {
    if (r.calibrating) continue;
    final v = decodeContributors(r.contributors)
        .where((c) => c.lever == sc.Lever.fitness)
        .firstOrNull;
    if (v != null) out.add((DateTime.parse(r.date), v.value));
  }
  return out;
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The week as a story across the areas, from the last 7 days against
/// the 23 before: short nights, the recovery dip they led to, what the
/// day's load did and where recovery is now. Null when the week holds no
/// story (no dip of 10 points and no short night): then today's chain.
List<(HealthArea, String, String)>? weekStory(
  List<st.DailyScore> days, {
  required DateTime today,
}) {
  if (days.length < 10) return null;
  final week = days.sublist(days.length - 7);
  final before = days.sublist(0, days.length - 7);
  final normal = _mean([for (final x in before) x.sleptHours]);
  final recs = [
    for (final x in week)
      if (x.recovery != null) x,
  ];
  if (normal == null || recs.length < 3) return null;
  String dayWord(String key) {
    final d = DateTime.parse(key);
    final t = DateTime(today.year, today.month, today.day);
    if (d == t) return 'today';
    if (d == t.subtract(const Duration(days: 1))) return 'yesterday';
    return _weekdays[d.weekday - 1];
  }

  final short = [
    for (final x in week)
      if (x.sleptHours != null &&
          x.sleptHours! > 0 &&
          x.sleptHours! < normal - .5)
        x,
  ];
  final mean = recs.fold<double>(0, (a, x) => a + x.recovery!) / recs.length;
  final dip = recs.reduce((a, b) => a.recovery! <= b.recovery! ? a : b);
  if (short.isEmpty && mean - dip.recovery! < 10) return null;
  final steps = <(HealthArea, String, String)>[];
  String cap(String x) => '${x[0].toUpperCase()}${x.substring(1)}';
  if (short.isNotEmpty) {
    final names = [for (final x in short) dayWord(x.date)];
    steps.add((
      HealthArea.sleep,
      short.length == 1 ? 'A short night' : '${short.length} short nights',
      '${cap(names.join(', '))} · under ${hmShort(normal - .5)}',
    ));
  } else {
    steps.add((
      HealthArea.sleep,
      'Sleep held steady',
      'Every night near your ${hmShort(normal)}',
    ));
  }
  final dipShort = short.any((x) => x.date == dip.date);
  steps.add((
    HealthArea.heart,
    'Recovery dipped to ${dip.recovery!.round()}%',
    '${cap(dayWord(dip.date))} · ${dipShort ? 'after a ${hmShort(dip.sleptHours!)} night' : 'your lowest this week'}',
  ));
  final avg = week.fold<double>(0, (a, x) => a + x.strain) / week.length;
  final ds = dip.strain;
  steps.add((
    HealthArea.activity,
    ds < avg - 1
        ? '${cap(dayWord(dip.date))} went easier'
        : ds > avg + 1
        ? '${cap(dayWord(dip.date))} still went hard'
        : 'Load held on ${dayWord(dip.date)}',
    'Strain ${ds.toStringAsFixed(1)} against your ${avg.toStringAsFixed(1)} this week',
  ));
  final last = recs.last;
  if (last.date != dip.date) {
    final back = last.recovery! >= dip.recovery! + 10;
    steps.add((
      HealthArea.heart,
      back
          ? 'Back to ${last.recovery!.round()}% ${dayWord(last.date)}'
          : 'At ${last.recovery!.round()}% ${dayWord(last.date)}',
      back ? 'Recovered from the dip' : 'Still finding its way back',
    ));
  }
  return steps;
}

/// One sentence for the four areas: what's strong, what to watch.
String healthSentence(List<AreaNow> areas) {
  final good = [
    for (final a in areas)
      if (a.tone > 0) areaName(a.area).toLowerCase(),
  ];
  final watch = [
    for (final a in areas)
      if (a.tone < 0) areaName(a.area).toLowerCase(),
  ];
  String list(List<String> xs) => xs.length == 1
      ? xs.first
      : '${xs.sublist(0, xs.length - 1).join(', ')} and ${xs.last}';
  String cap(String x) => '${x[0].toUpperCase()}${x.substring(1)}';
  if (good.isEmpty && watch.isEmpty) {
    return 'Everything is close to your normal.';
  }
  if (watch.isEmpty) return '${cap(list(good))} above your normal.';
  final w =
      '${cap(list(watch))} ${watch.length == 1 ? 'is' : 'are'} the one${watch.length == 1 ? '' : 's'} to watch.';
  return good.isEmpty ? w : '${cap(list(good))} looking good. $w';
}

final _healthDataProvider =
    Provider<(List<st.DailyScore>, TodayData?, LongevityData?)?>((ref) {
      final days = ref.watch(scores30Provider).value;
      if (days == null) return null;
      return (
        days,
        ref.watch(todayProvider).value,
        ref.watch(longevityProvider).value,
      );
    });

/// The Health tab.
class HealthHome extends ConsumerWidget {
  const HealthHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final data = ref.watch(_healthDataProvider);
    final d = data?.$3;
    final t = data?.$2;
    final areas = data == null ? null : areasNow(data.$1, t, d);
    final lever = d == null || d.latest == null || d.levers.isEmpty
        ? null
        : d.levers.first;
    final now = appNow();
    final hero = <Widget>[
      SizedBox(
        height: 52,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(dayLong(now), style: TempoType.caption.c(c.text2)),
                  Text('Health', style: TempoType.pageTitle.c(c.text1)),
                ],
              ),
            ),
            GlassIconButton(
              TempoIcons.calendar,
              label: 'Week in review',
              onTap: () => push(context, const WeeklyReviewScreen()),
            ),
          ],
        ),
      ),
      TempoAgeHero(d: d),
      if (areas != null) ...[
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'WHAT’S SHAPING IT',
                  style: TempoType.overline.c(c.text2),
                ),
              ),
              Text('years vs your age', style: TempoType.caption.c(c.text3)),
            ],
          ),
        ),
        AreaGrid(areas: areas),
      ],
      if (lever != null) _LeverCard(lever),
    ];
    return TempoPage(
      key: const ValueKey('health-v2'),
      gap: 14,
      bottom: 100,
      heroCount: hero.length,
      children: [
        ...hero,
        if (areas != null)
          Text(healthSentence(areas), style: TempoType.bodyS.c(c.text2)),
        const MomentCard(),
        if (t != null && t.hasNight && t.recovery != null)
          Builder(
            builder: (context) {
              final week = weekStory(data!.$1, today: appNow());
              return Section(
                title: 'How it connects',
                trailing: Text(
                  week == null ? 'today' : 'this week',
                  style: TempoType.caption.c(c.text3),
                ),
                child: ConnectChain(t: t, week: week),
              );
            },
          ),
        if (data != null)
          Section(
            title: 'This week',
            trailing: Pressable(
              label: 'Week in review',
              onTap: () => push(context, const WeeklyReviewScreen()),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Week in review ›',
                  style: TempoType.bodyS.c(c.text2),
                ),
              ),
            ),
            child: WeekDots(days: data.$1),
          ),
        const FocusCard(offer: true),
        const DiscoveriesSection(title: 'What moves your numbers'),
        const _AlsoInHealth(),
      ],
    );
  }
}

// ---- Tempo Age on the sky ---------------------------------------------------

class TempoAgeHero extends StatelessWidget {
  const TempoAgeHero({super.key, required this.d});
  final LongevityData? d;

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final l = d?.latest;
    void open() => push(context, const LongevityScreen(standalone: true));
    if (l == null) {
      return Pressable(
        label: 'Tempo Age',
        onTap: open,
        child: Glass(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('YOUR TEMPO AGE', style: TempoType.overline.c(s.recHigh)),
              const SizedBox(height: 6),
              Text(
                'Tempo Age appears after your first sync. It turns 30 days of '
                'heart rate, sleep and activity into an age.',
                style: TempoType.bodyS.c(c.text1),
              ),
            ],
          ),
        ),
      );
    }
    final real = l.realAge.toDouble();
    final age = l.tempoAge;
    final delta = age - real;
    final w = d!.weekAgo;
    final month = d!.history
        .where(
          (r) =>
              !r.calibrating &&
              !DateTime.parse(r.date).isAfter(
                DateTime.parse(l.date).subtract(const Duration(days: 28)),
              ),
        )
        .lastOrNull;
    final since = month ?? w;
    final change = since == null ? null : age - since.tempoAge;
    final teal = Color.lerp(s.recHigh, Colors.white, .35)!;
    return Pressable(
      key: const ValueKey('tempo-age-hero'),
      label:
          'Tempo Age ${age.toStringAsFixed(1)}, ${delta.abs().toStringAsFixed(1)} years ${delta < 0 ? 'younger' : 'older'} than $real',
      onTap: open,
      child: Column(
        children: [
          SizedBox(
            height: 178,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _GaugePainter(
                      age: age,
                      real: real,
                      track: c.text1.withValues(alpha: .16),
                      lo: s.recHigh,
                      hi: s.strain[2],
                      knob: c.text1,
                      tick: c.text1,
                      dim: l.calibrating,
                    ),
                  ),
                ),
                Positioned(
                  top: 58,
                  child: Column(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'YOUR TEMPO AGE',
                            style: TempoType.overline.c(teal),
                          ),
                          const SizedBox(width: 5),
                          TempoIcon(TempoIcons.info, size: 13, color: teal),
                        ],
                      ),
                      Text(
                        age.toStringAsFixed(1),
                        style: TempoType.hero
                            .copyWith(
                              fontSize: 76,
                              height: 1.0,
                              fontWeight: FontWeight.w300,
                              color: l.calibrating ? c.text2 : c.text1,
                              letterSpacing: -3,
                            )
                            .tnum,
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 0,
                  child: Row(
                    children: [
                      Text('younger', style: TempoType.caption.c(c.text3)),
                      Expanded(
                        child: Text(
                          'you’re ${real.round()}',
                          textAlign: TextAlign.center,
                          style: TempoType.caption.c(c.text2),
                        ),
                      ),
                      Text('older', style: TempoType.caption.c(c.text3)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: l.calibrating
                  ? [
                      TextSpan(
                        text:
                            'Calibrating: ${math.min(d!.days, 30)} of 30 days. The number firms up as Tempo learns you.',
                      ),
                    ]
                  : delta.abs() < .05
                  ? [
                      const TextSpan(
                        text: 'Your body is working right on your age.',
                      ),
                    ]
                  : [
                      const TextSpan(
                        text: 'Your body is working like someone ',
                      ),
                      TextSpan(
                        text:
                            '${delta.abs().toStringAsFixed(1)} years ${delta < 0 ? 'younger' : 'older'}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(text: '.'),
                    ],
            ),
            textAlign: TextAlign.center,
            style: TempoType.body.c(c.text1).tnum,
          ),
          if (!l.calibrating && (change != null || d!.pace != null)) ...[
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                children: [
                  if (change != null) ...[
                    TextSpan(
                      text: change.abs() < .05
                          ? '■ 0'
                          : '${change < 0 ? '▼' : '▲'} ${change.abs().toStringAsFixed(1)}',
                      style: TextStyle(
                        color: change <= -.05
                            ? teal
                            : change >= .05
                            ? s.recLow
                            : c.text2,
                      ),
                    ),
                    TextSpan(
                      text: month != null ? ' this month' : ' this week',
                    ),
                  ],
                  if (change != null && d!.pace != null)
                    const TextSpan(text: ' · '),
                  if (d!.pace != null)
                    TextSpan(
                      text:
                          'ageing at ${d!.pace!.toStringAsFixed(1)}× your calendar',
                    ),
                ],
              ),
              textAlign: TextAlign.center,
              style: TempoType.bodyS.c(c.text2).tnum,
            ),
          ],
        ],
      ),
    );
  }
}

/// An arc from ten years younger to ten years older than your age: a tick
/// at your age, a knob at Tempo Age.
class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.age,
    required this.real,
    required this.track,
    required this.lo,
    required this.hi,
    required this.knob,
    required this.tick,
    required this.dim,
  });
  final double age, real;
  final Color track, lo, hi, knob, tick;
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    final r = math.min(size.width / 2 - 24, size.height - 30);
    final centre = Offset(size.width / 2, r + 14);
    final rect = Rect.fromCircle(center: centre, radius: r);
    double angle(double v) {
      final f = ((v - (real - 10)) / 20).clamp(0.0, 1.0);
      return math.pi + f * math.pi;
    }

    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..shader = SweepGradient(
          startAngle: math.pi,
          endAngle: 2 * math.pi,
          colors: [lo, Color.lerp(lo, Colors.white, .5)!, hi],
          stops: const [0, .5, 1],
        ).createShader(rect)
        ..color = Colors.white.withValues(alpha: dim ? .25 : .6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
    final a = angle(real);
    final inner = centre + Offset(math.cos(a), math.sin(a)) * (r - 14);
    final outer = centre + Offset(math.cos(a), math.sin(a)) * (r + 14);
    canvas.drawLine(
      inner,
      outer,
      Paint()
        ..color = tick.withValues(alpha: .8)
        ..strokeWidth = 2,
    );
    final k = angle(age);
    final p = centre + Offset(math.cos(k), math.sin(k)) * r;
    canvas.drawCircle(p, 11, Paint()..color = knob);
    canvas.drawCircle(p, 5, Paint()..color = age <= real ? lo : hi);
  }

  @override
  bool shouldRepaint(_GaugePainter o) =>
      o.age != age || o.real != real || o.dim != dim || o.track != track;
}

class _LeverCard extends StatelessWidget {
  const _LeverCard(this.l);
  final sc.Contributor l;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final area = HealthArea.values
        .where((a) => _inArea(a, l.lever))
        .firstOrNull;
    final color = area == null ? c.text1 : areaColor(context, area);
    return Pressable(
      label: 'Biggest lever: ${leverName(l.lever)}',
      onTap: () => push(context, const LongevityScreen(standalone: true)),
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: TempoIcon(TempoIcons.up, size: 18, color: color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Biggest lever: ${leverName(l.lever).toLowerCase()}',
                    style: TempoType.label.c(c.text1),
                  ),
                  Text(
                    '${leverValue(l.lever, l.value)} → ${leverValue(l.lever, l.target)} takes ${l.gain.toStringAsFixed(1)} years off',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TempoType.caption.c(c.text2).tnum,
                  ),
                ],
              ),
            ),
            TempoIcon(TempoIcons.chevron, size: 14, color: c.text2),
          ],
        ),
      ),
    );
  }
}

// ---- the four areas ----------------------------------------------------------

class AreaGrid extends StatelessWidget {
  const AreaGrid({super.key, required this.areas});
  final List<AreaNow> areas;

  @override
  Widget build(BuildContext context) {
    Widget row(int i) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _AreaTile(areas[i])),
          const SizedBox(width: 8),
          Expanded(child: _AreaTile(areas[i + 1])),
        ],
      ),
    );
    return Column(
      key: const ValueKey('health-areas'),
      children: [row(0), const SizedBox(height: 8), row(2)],
    );
  }
}

class _AreaTile extends StatelessWidget {
  const _AreaTile(this.a);
  final AreaNow a;

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final color = areaColor(context, a.area);
    final y = a.years;
    return Pressable(
      label: '${areaName(a.area)}: ${a.word}',
      onTap: () => push(context, HealthAreaScreen(area: a.area)),
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    areaName(a.area),
                    style: TempoType.caption.c(c.text1),
                  ),
                ),
                if (y != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.text1.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      _yShort(y),
                      style: TempoType.caption
                          .copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: y <= -.05
                                ? Color.lerp(s.recHigh, Colors.white, .35)
                                : y >= .05
                                ? Color.lerp(s.strain[2], Colors.white, .35)
                                : c.text2,
                          )
                          .tnum,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              a.word,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TempoType.titleM.copyWith(fontSize: 21, color: c.text1),
            ),
            const SizedBox(height: 2),
            Text(a.value, style: TempoType.bodyS.c(c.text1).tnum),
            Text(
              a.sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TempoType.caption.copyWith(fontSize: 11, color: c.text2),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 22,
              width: double.infinity,
              child: CustomPaint(
                painter: _SparkPainter([
                  for (final v
                      in a.series.length > 7
                          ? a.series.sublist(a.series.length - 7)
                          : a.series)
                    v,
                ], color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _yShort(double y) {
  final a = y.abs();
  if (a < .05) return '0 y';
  return '${y < 0 ? '−' : '+'}${a.toStringAsFixed(1)} y';
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<double?> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    final vs = [for (final v in values) ?v];
    if (vs.length < 2) return;
    final lo = vs.reduce(math.min), hi = vs.reduce(math.max);
    final span = hi - lo == 0 ? 1 : hi - lo;
    for (final (i, v) in values.indexed) {
      if (v == null) continue;
      pts.add(
        Offset(
          i * size.width / (values.length - 1),
          size.height - 3 - (v - lo) / span * (size.height - 6),
        ),
      );
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(pts.last, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => o.values != values;
}

// ---- how it connects ---------------------------------------------------------

/// Today as a chain: last night → recovery → today's target.
class ConnectChain extends StatelessWidget {
  const ConnectChain({super.key, required this.t, this.week});
  final TodayData t;

  /// The week's story, when it has one; else today's chain.
  final List<(HealthArea, String, String)>? week;

  static Widget Function() pageFor(HealthArea a) => switch (a) {
    HealthArea.sleep => SleepScreen.new,
    HealthArea.heart => RecoveryScreen.new,
    HealthArea.activity => StrainScreen.new,
    HealthArea.fitness => CardioLoadScreen.new,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (week case final w?) {
      return _chain(context, c, [
        for (final (a, title, sub) in w) (a, title, sub, pageFor(a)),
      ]);
    }
    final cs = contributors(context, t);
    final sleep = cs.where((x) => x.key == 'sleep').firstOrNull;
    final top = [
      for (final x in cs)
        if (x.points != null && x.points!.abs() >= .5) x,
    ]..sort((a, b) => b.points!.abs().compareTo(a.points!.abs()));
    final biggest = top.firstOrNull;
    String pts(double p) =>
        '${p >= 0 ? 'added' : 'took'} ${p.abs().round()} point${p.abs().round() == 1 ? '' : 's'}';
    final steps = <(HealthArea, String, String, Widget Function())>[
      (
        HealthArea.sleep,
        'Last night ${hmShort(t.slept ?? 0)}',
        sleep == null || sleep.verdict.isEmpty
            ? 'against your normal'
            : sleep.verdict,
        () => const SleepScreen(),
      ),
      (
        HealthArea.heart,
        'Recovery ${t.recovery!.round()}%',
        biggest == null
            ? 'close to your normal'
            : '${biggest.name} ${pts(biggest.points!)}',
        () => const RecoveryScreen(),
      ),
      (
        HealthArea.activity,
        t.restDay
            ? 'Today is a rest day'
            : 'Today’s target ${t.target.lo.round()}–${t.target.hi.round()}',
        t.plan == null || t.restDay
            ? 'set from your recovery'
            : '${t.plan!.title} · set from your recovery',
        () => const StrainScreen(),
      ),
    ];
    return _chain(context, c, steps);
  }

  Widget _chain(
    BuildContext context,
    TempoColors c,
    List<(HealthArea, String, String, Widget Function())> steps,
  ) {
    return TempoCard(
      key: const ValueKey('health-connect'),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 4),
      child: Column(
        children: [
          for (final (i, (area, title, sub, page)) in steps.indexed)
            Pressable(
              label: title,
              onTap: () => push(context, page()),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 12,
                      child: Column(
                        children: [
                          const SizedBox(height: 4),
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: areaColor(context, area),
                              shape: BoxShape.circle,
                            ),
                          ),
                          if (i < steps.length - 1)
                            Expanded(child: Container(width: 2, color: c.line)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: TempoType.label.c(c.text1).tnum),
                            Text(
                              sub,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TempoType.caption.c(c.text2),
                            ),
                          ],
                        ),
                      ),
                    ),
                    AreaTag(area),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small coloured tag naming an area.
class AreaTag extends StatelessWidget {
  const AreaTag(this.area, {super.key});
  final HealthArea area;

  @override
  Widget build(BuildContext context) {
    final color = areaColor(context, area);
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          areaName(area),
          style: TempoType.caption.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

// ---- this week ---------------------------------------------------------------

/// Sleep, recovery and strain as a dot a day, the last seven days.
class WeekDots extends ConsumerWidget {
  const WeekDots({super.key, required this.days});
  final List<st.DailyScore> days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, s = context.s;
    final today = DateTime(appNow().year, appNow().month, appNow().day);
    final byKey = {for (final x in days) x.date: x};
    final week = [
      for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    final r = ref
        .watch(weekReviewProvider(st.dateKey(reviewMonday(appNow()))))
        .value;
    double? sleepF(st.DailyScore? x) {
      final h = x?.sleptHours, n = x?.needHours;
      if (h == null || h <= 0) return null;
      return n == null || n <= 0 ? .7 : (h / n).clamp(.25, 1.0);
    }

    double? recF(st.DailyScore? x) =>
        x?.recovery == null ? null : (x!.recovery! / 100).clamp(.25, 1.0);
    double? strainF(st.DailyScore? x) =>
        x == null || x.strain < .5 ? null : (x.strain / 18).clamp(.25, 1.0);
    Widget dot(double? f, Color color) => Center(
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: f == null ? null : color.withValues(alpha: f),
          border: f == null ? Border.all(color: c.surface3, width: 1.5) : null,
        ),
      ),
    );
    Widget line(String name, double? Function(st.DailyScore?) f, Color col) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(name, style: TempoType.caption.c(c.text2)),
              ),
              for (final d in week)
                Expanded(child: dot(f(byKey[st.dateKey(d)]), col)),
            ],
          ),
        );
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return TempoCard(
      key: const ValueKey('health-week'),
      label: 'This week',
      onTap: () => push(context, const WeeklyReviewScreen()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 64),
              for (final d in week)
                Expanded(
                  child: Text(
                    letters[d.weekday - 1],
                    textAlign: TextAlign.center,
                    style: TempoType.caption.c(c.text3),
                  ),
                ),
            ],
          ),
          line('Sleep', sleepF, s.sleepChannel),
          line('Recovery', recF, s.recHigh),
          line('Strain', strainF, s.strain[2]),
          if (r != null) ...[
            const SizedBox(height: 12),
            Text(r.headline, style: TempoType.bodyS.c(c.text2)),
          ],
        ],
      ),
    );
  }
}

// ---- everything else -----------------------------------------------------------

class _AlsoInHealth extends ConsumerWidget {
  const _AlsoInHealth();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final dueN = dueCount(ref.watch(checkupsProvider).value ?? const []);
    final w = ref.watch(weightTrendProvider).value;
    final items = <(String, Widget Function())>[
      ('All your numbers', AllNumbersScreen.new),
      if (w != null)
        (
          'Weight ${w.weekMean.toStringAsFixed(1)} kg',
          () => const HealthAreaScreen(area: HealthArea.fitness),
        ),
      (dueN == 0 ? 'Check-ups' : 'Check-ups · $dueN due', CheckupsScreen.new),
      ('Long trends', TrendsScreen.new),
      ('Calendar', CalendarScreen.new),
      ('Baselines', BaselinesScreen.new),
      ('Balance check', BalanceScreen.new),
      ('Blood tests', LabsScreen.new),
    ];
    return Column(
      key: const ValueKey('health-more'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Also in Health', style: TempoType.caption.c(c.text2)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, page) in items)
              Pressable(
                label: label,
                onTap: () => push(context, page()),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: c.surface1,
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Text(label, style: TempoType.bodyS.c(c.text1))],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---- one area's page -----------------------------------------------------------

/// Everything about one area: where it stands, 14 days against your
/// normal, what it did to today, its share of Tempo Age and its screens.
class HealthAreaScreen extends ConsumerWidget {
  const HealthAreaScreen({super.key, required this.area});
  final HealthArea area;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_healthDataProvider);
    final t = data?.$2;
    final d = data?.$3;
    final a = data == null
        ? null
        : areasNow(data.$1, t, d).firstWhere((x) => x.area == area);
    final color = areaColor(context, area);
    final weight = area == HealthArea.fitness
        ? ref.watch(weightTrendProvider).value
        : null;
    final levers = [
      for (final x in d?.contributors ?? const <sc.Contributor>[])
        if (_inArea(area, x.lever)) x,
    ];
    final touched = t == null || t.recovery == null
        ? const <Widget>[]
        : [
            for (final x in contributors(context, t))
              if (_recoveryKeys[area]!.contains(x.key) && x.points != null)
                ListRow(
                  x.name,
                  sub: x.verdict,
                  trailing: Text(
                    '${x.points! >= 0 ? '+' : '−'}${x.points!.abs().round()} pts',
                    style: TempoType.bodyS.c(x.color).tnum,
                  ),
                  onTap: () => push(context, const RecoveryScreen()),
                ),
          ];
    final links = <(String, String?, Widget Function())>[
      ...switch (area) {
        HealthArea.sleep => [
          (
            'Last night',
            'Stages, wake-ups, breathing',
            () => NightDetailScreen(morning: appNow()),
          ),
          ('Sleep', 'Need, debt, consistency', SleepScreen.new),
        ],
        HealthArea.heart => [
          ('Recovery', 'Today’s score and what moved it', RecoveryScreen.new),
          ('Stress', 'Through the day from heart rate', StressScreen.new),
        ],
        HealthArea.activity => [
          ('Strain', 'Today’s load and zones', StrainScreen.new),
          ('Workouts', 'Every session', WorkoutsScreen.new),
          ('Day timeline', 'Your day minute by minute', DayTimelineScreen.new),
        ],
        HealthArea.fitness => [
          (
            'Cardio load',
            'Training load against your usual',
            CardioLoadScreen.new,
          ),
          ('Balance check', 'Five kinds of fitness', BalanceScreen.new),
          ('Check-ups', 'Retests every 3 months', CheckupsScreen.new),
          ('Blood tests', null, LabsScreen.new),
        ],
      },
      ('Baselines', 'Your normals', BaselinesScreen.new),
      ('Long trends', '90 days to a year', TrendsScreen.new),
    ];
    return TempoPage(
      key: ValueKey('health-area-${area.name}'),
      gap: 16,
      bottom: 48,
      heroCount: 2,
      skyTint: color,
      children: [
        DetailHeader(title: areaName(area)),
        AirHeadline(
          overline: a == null
              ? areaName(area)
              : '${areaName(area)} · ${a.word}',
          value: a?.value ?? '—',
          line: a?.sub,
          color: color,
          stats: [
            if (a?.years != null)
              GlassStat(
                yearsText(a!.years!),
                'Tempo Age',
                color: yearsTone(context, a.years!),
                onTap: () =>
                    push(context, const LongevityScreen(standalone: true)),
              ),
            if (area == HealthArea.sleep && t != null) ...[
              GlassStat(hmShort(t.needTonight), 'Need tonight'),
              GlassStat(hmShort(t.debt), 'Debt'),
            ],
            if (area == HealthArea.heart && t?.score?.rhr != null)
              GlassStat('${t!.score!.rhr!.round()}', 'Resting HR', sub: 'bpm'),
            if (area == HealthArea.heart && t?.recovery != null)
              GlassStat(
                '${t!.recovery!.round()}%',
                'Recovery',
                onTap: () => push(context, const RecoveryScreen()),
              ),
            if (area == HealthArea.activity && t != null) ...[
              GlassStat(t.strain.toStringAsFixed(1), 'Today'),
              if (t.load.status != sc.LoadStatus.learning)
                GlassStat(loadWord(t.load.status), 'Load'),
            ],
            if (area == HealthArea.fitness && weight != null)
              GlassStat(
                weight.weekMean.toStringAsFixed(1),
                'Weight',
                sub: 'kg',
              ),
          ],
        ),
        if (a != null && a.series.where((x) => x != null).length >= 2)
          Section(
            title: 'Last 14 days',
            child: TempoCard(
              child: NormalBandChart(
                values: a.series,
                lo: a.lo,
                hi: a.hi,
                height: 120,
              ),
            ),
          ),
        if (touched.isNotEmpty)
          Section(
            title: 'What it did to today',
            child: CardList(
              children: [
                for (final (i, w) in touched.indexed) ...[
                  if (i > 0) const Hair(),
                  w,
                ],
              ],
            ),
          ),
        if (area == HealthArea.heart) ...[
          if (data != null &&
              data.$1.any((x) => x.hrv != null) &&
              data.$1.where((x) => x.rhr != null).length >= 2)
            Section(
              title: 'Resting heart rate',
              child: TempoCard(
                child: NormalBandChart(
                  values: [
                    for (final x
                        in data.$1.length > 14
                            ? data.$1.sublist(data.$1.length - 14)
                            : data.$1)
                      x.rhr,
                  ],
                  height: 100,
                ),
              ),
            ),
          const BodyCheckCard(),
        ],
        if (area == HealthArea.sleep) const SleepPlanRow(),
        if (area == HealthArea.activity && t != null && t.everSlept)
          Section(
            title: 'This week',
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: ZoneDonutCard(t: t)),
                const SizedBox(width: 10),
                Expanded(child: LoadGaugeCard(t: t)),
              ],
            ),
          ),
        if (area == HealthArea.fitness) ...[
          const CardioLoadCard(),
          if (weight != null)
            Section(
              title: 'Body',
              child: CardList(
                children: [
                  ListRow(
                    'Weight',
                    sub: weight.change4w == null
                        ? '7-day average'
                        : '${weight.change4w! >= 0 ? '+' : '−'}${weight.change4w!.abs().toStringAsFixed(1)} kg in 4 weeks · ${weight.word.toLowerCase()}',
                    value: '${weight.weekMean.toStringAsFixed(1)} kg',
                    onTap: () => push(context, const TrendsScreen()),
                  ),
                ],
              ),
            ),
        ],
        if (levers.isNotEmpty)
          Section(
            title: 'In your Tempo Age',
            child: CardList(
              children: [
                for (final (i, x) in levers.indexed) ...[
                  if (i > 0) const Hair(),
                  ListRow(
                    leverName(x.lever),
                    sub: leverValue(x.lever, x.value),
                    trailing: Text(
                      yearsText(x.years),
                      style: TempoType.bodyS
                          .c(yearsTone(context, x.years))
                          .tnum,
                    ),
                    onTap: () =>
                        push(context, const LongevityScreen(standalone: true)),
                  ),
                ],
              ],
            ),
          ),
        Section(
          title: 'In ${areaName(area)}',
          child: CardList(
            children: [
              for (final (i, (k, sub, page)) in links.indexed) ...[
                if (i > 0) const Hair(),
                ListRow(k, sub: sub, onTap: () => push(context, page())),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Your own pick of numbers, each opening in place with its trend (the
/// old "At a glance", one tap under Health v2).
class AllNumbersScreen extends StatelessWidget {
  const AllNumbersScreen({super.key});

  @override
  Widget build(BuildContext context) => const TempoPage(
    gap: 14,
    bottom: 48,
    children: [
      DetailHeader(title: 'All your numbers'),
      TodayTiles(),
    ],
  );
}
