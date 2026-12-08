import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import 'body_check.dart';
import 'balance.dart' show BalanceScreen;
import 'checkups.dart' show CheckupsScreen, checkupsProvider;
import '../core/checkups.dart' show dueCount;
import 'focus.dart' show FocusCard;
import 'health_v3.dart' show HealthTiles;
import 'highlight.dart' show LastTimeCard, DiscoveriesSection;
import 'today_tiles.dart' show TodayTiles;
import 'sleep_type.dart' show SleepPlanRow;
import 'today_more.dart' show MomentCard;
import '../core/coach_service.dart';
import '../core/today.dart' show TodayData;
import '../core/data_source.dart';
import '../core/body.dart' show loadWeights;
import '../core/format.dart';
import '../core/minutes.dart';
import '../design/chart.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'baselines.dart';
import 'calendar.dart';
import 'coach.dart' show CardioLoadCard;
import 'day_timeline.dart';
import 'longevity.dart' show TempoAgeSummary;
import 'nav.dart';
import 'night_detail.dart';
import 'recovery.dart';
import 'sleep.dart';
import 'strain.dart';
import 'stress.dart';
import 'today_charts.dart'
    show LoadGaugeCard, WeekRecoveryStrain, ZoneDonutCard;
import 'weekly_review.dart';
import 'workouts.dart';

/// One value per day for each metric, oldest first; null = no data.
class TrendSeries {
  TrendSeries(this.days, this.metrics);
  final List<DateTime> days;
  final Map<String, List<double?>> metrics;
}

Future<TrendSeries> loadSeries(
  st.TempoDb db,
  DateTime from,
  DateTime to,
) async {
  final scores = {for (final s in await db.scoresBetween(from, to)) s.date: s};
  final steps = <String, double>{};
  final table = (await loadDataSource(db)).isHealth
      ? 'health_minutes'
      : 'minute_samples';
  final rows = await db
      .customSelect(
        "SELECT date(ts, 'unixepoch', 'localtime') AS d, SUM(steps) AS s FROM $table WHERE ts >= ? AND ts < ? GROUP BY d",
        variables: [
          Variable.withInt(st.toTs(from)),
          Variable.withInt(st.toTs(to.add(const Duration(days: 1)))),
        ],
      )
      .get();
  for (final r in rows) {
    steps[r.read<String>('d')] = r.read<int>('s').toDouble();
  }
  // Brisk minutes: 100+ steps (sc.briskCadence), days with steps only.
  final brisk = <String, double>{};
  for (final r
      in await db
          .customSelect(
            "SELECT date(ts, 'unixepoch', 'localtime') AS d, "
            'SUM(CASE WHEN steps >= ? THEN 1 ELSE 0 END) AS b, SUM(steps) AS s '
            'FROM $table WHERE ts >= ? AND ts < ? GROUP BY d',
            variables: [
              Variable.withInt(sc.briskCadence),
              Variable.withInt(st.toTs(from)),
              Variable.withInt(st.toTs(to.add(const Duration(days: 1)))),
            ],
          )
          .get()) {
    if ((r.read<int?>('s') ?? 0) > 0) {
      brisk[r.read<String>('d')] = r.read<int>('b').toDouble();
    }
  }
  final spo2 = await loadSpo2(
    db,
    from.subtract(const Duration(hours: 12)),
    to.add(const Duration(days: 1)),
  );
  final days = [
    for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1))
      d,
  ];
  double? nightSpo2(st.DailyScore? s) {
    if (s?.sleepStart == null) return null;
    final v = [
      for (final x in spo2)
        if (x.ts >= s!.sleepStart! &&
            x.ts < s.sleepEnd! &&
            x.value > 0 &&
            (x.quality == null || x.quality! >= 40))
          x.value,
    ];
    return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
  }

  final m = <String, List<double?>>{
    for (final k in [
      'recovery',
      'strain',
      'sleep',
      'rhr',
      'stress',
      'hrv',
      'spo2',
      'steps',
      'brisk',
      'weight',
    ])
      k: [],
  };
  final weights = {
    for (final w in await loadWeights(db, from, to)) st.dateKey(w.day): w.kg,
  };
  for (final d in days) {
    final s = scores[st.dateKey(d)];
    m['recovery']!.add(s == null || s.calibrating ? null : s.recovery);
    m['strain']!.add(s?.strain);
    m['sleep']!.add(s?.sleepScore ?? s?.sleepPerf);
    m['rhr']!.add(s?.rhr);
    m['stress']!.add(s?.hrvProxy);
    m['hrv']!.add(s?.hrv);
    m['spo2']!.add(nightSpo2(s));
    m['steps']!.add(steps[st.dateKey(d)]);
    m['brisk']!.add(brisk[st.dateKey(d)]);
    m['weight']!.add(weights[st.dateKey(d)]);
  }
  return TrendSeries(days, m);
}

final trendsProvider = FutureProvider.family<(TrendSeries, TrendSeries), int>((
  ref,
  n,
) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  final today = dayOf(DateTime.now());
  // 0 = all of it (U1): from the first stored minute, at most 3 years,
  // with nothing before it to compare against.
  if (n == 0) {
    final first = await firstDataMinute(db);
    final start = first == null ? today : dayOf(first);
    final days = today.difference(start).inDays + 1;
    final from = today.subtract(
      Duration(days: days.clamp(7, trendsMaxDays) - 1),
    );
    final cur = await loadSeries(db, from, today);
    return (
      cur,
      TrendSeries(const [], {for (final k in cur.metrics.keys) k: const []}),
    );
  }
  final from = today.subtract(Duration(days: n - 1));
  final prevTo = from.subtract(const Duration(days: 1));
  return (
    await loadSeries(db, from, today),
    await loadSeries(db, prevTo.subtract(Duration(days: n - 1)), prevTo),
  );
});

/// The longest history Trends draws, in days.
const trendsMaxDays = 3 * 365;

/// Daily values folded into means of [size] days (missing days left out;
/// a bucket with none stays null), so a year draws as 52 weekly points.
List<double?> bucketed(List<double?> daily, int size) => [
  for (var i = 0; i < daily.length; i += size)
    () {
      final v = daily
          .sublist(i, (i + size).clamp(0, daily.length))
          .whereType<double>()
          .toList();
      return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    }(),
];

enum _Kind { dot, bar, line }

class _Spec {
  const _Spec(
    this.key,
    this.name,
    this.unit,
    this.kind,
    this.lo,
    this.hi,
    this.fmt,
    this.page, {
    this.badge,
    this.pbLabel,
    this.lowIsBest = false,
    this.color,
    this.fit = false,
    this.onlyWithData = false,
  });

  /// Scale to the data (± a margin) instead of [lo]–[hi]: weight.
  final bool fit;

  /// Hidden when the range has no value at all (U2: weight from Health).
  final bool onlyWithData;
  final String key, name, unit;
  final _Kind kind;
  final double lo, hi;
  final String Function(double) fmt;
  final Widget Function() page;
  final String? badge, pbLabel;
  final bool lowIsBest;
  final Color Function(BuildContext, double)? color;
}

final _specs = <_Spec>[
  _Spec(
    'weight',
    'Weight',
    'kg · week mean',
    _Kind.line,
    40,
    150,
    (a) => a.toStringAsFixed(1),
    () => const TrendsScreen(),
    fit: true,
    onlyWithData: true,
  ),
  _Spec(
    'recovery',
    'Recovery',
    '% avg',
    _Kind.dot,
    0,
    100,
    (a) => '${a.round()}',
    () => const RecoveryScreen(),
    pbLabel: 'Best',
    color: (c, v) => c.s.recoveryFor(v),
  ),
  _Spec(
    'strain',
    'Strain',
    'avg / day',
    _Kind.bar,
    0,
    21,
    (a) => a.toStringAsFixed(1),
    () => const StrainScreen(),
    pbLabel: 'Peak',
    color: (c, v) => c.s.strainFor(v),
  ),
  _Spec(
    'sleep',
    'Sleep score',
    '% avg',
    _Kind.bar,
    40,
    105,
    (a) => '${a.round()}',
    () => const SleepScreen(),
    color: (c, v) => c.s.sleepChannel,
  ),
  _Spec(
    'rhr',
    'Resting HR',
    'bpm avg',
    _Kind.line,
    40,
    75,
    (a) => '${a.round()}',
    () => const BaselinesScreen(),
    pbLabel: 'Lowest',
    lowIsBest: true,
  ),
  _Spec(
    'stress',
    'Stress index',
    'overnight avg',
    _Kind.line,
    0,
    70,
    (a) => '${a.round()}',
    () => const StressScreen(),
    badge: '≈ proxy',
    pbLabel: 'Calmest',
    lowIsBest: true,
  ),
  _Spec(
    'hrv',
    'HRV',
    'ms overnight',
    _Kind.line,
    10,
    120,
    (a) => '${a.round()}',
    () => const BaselinesScreen(),
    pbLabel: 'Highest',
  ),
  _Spec(
    'spo2',
    'SpO₂',
    '% overnight',
    _Kind.line,
    88,
    100,
    (a) => '${a.round()}',
    () => NightDetailScreen(morning: dayOf(DateTime.now())),
    badge: 'Est.',
  ),
  _Spec(
    'steps',
    'Steps',
    'avg / day',
    _Kind.bar,
    0,
    18000,
    (a) => grouped(a.round()),
    () => const DayTimelineScreen(),
    pbLabel: 'Best',
    color: (c, v) => c.c.text3,
  ),
  _Spec(
    'brisk',
    'Brisk minutes',
    'avg / day · 100+ steps/min',
    _Kind.bar,
    0,
    90,
    (a) => '${a.round()}',
    () => const StrainScreen(),
    pbLabel: 'Best',
    color: (c, v) => v >= sc.briskTarget ? c.s.recHigh : c.c.text3,
  ),
];

class TrendsScreen extends ConsumerStatefulWidget {
  const TrendsScreen({super.key, this.tab = false});

  /// Shown as a tab (no back button, room for the tab bar).
  final bool tab;
  @override
  ConsumerState<TrendsScreen> createState() => _TrendsState();
}

class _TrendsState extends ConsumerState<TrendsScreen> {
  int _range = 30;

  @override
  Widget build(BuildContext context) {
    final health = ref.watch(dataSourceProvider).isHealth;
    final c = context.c;
    final data = ref.watch(trendsProvider(_range)).value;
    final today = ref.watch(todayProvider).value;
    final debt = today?.debt;
    if (widget.tab) return _health(context, today);
    return TempoPage(
      gap: 18,
      bottom: widget.tab ? 100 : 48,
      children: [
        if (widget.tab)
          SizedBox(
            height: 44,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Health', style: TempoType.pageTitle.c(c.text1)),
            ),
          )
        else
          DetailHeader(
            title: 'Trends',
            trailing: Transform.translate(
              offset: const Offset(10, 0),
              child: TempoIconButton(
                TempoIcons.calendar,
                label: 'Calendar',
                stroke: 1.75,
                onTap: () => push(context, const CalendarScreen()),
              ),
            ),
          ),
        // The week's bars, zones and load sit with the charts, one level
        // under Health (v3).
        if (today != null && today.everSlept) ...[
          WeekRecoveryStrain(t: today),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: ZoneDonutCard(t: today)),
              const SizedBox(width: 10),
              Expanded(child: LoadGaugeCard(t: today)),
            ],
          ),
        ],
        const CardioLoadCard(),
        TempoSegmented<int>(
          values: const [7, 30, 90, 182, 365, 0],
          labels: const ['7d', '30d', '90d', '6m', '1y', 'All'],
          selected: _range,
          onChanged: (v) => setState(() => _range = v),
        ),
        if (data == null)
          const SizedBox(height: 400)
        else
          for (final sp in _specs)
            // The band has a stress index; Health sources have real HRV.
            if (sp.key != (health ? 'stress' : 'hrv') &&
                !(sp.onlyWithData &&
                    data.$1.metrics[sp.key]!.every((x) => x == null)))
              _TrendCard(
                spec: sp,
                cur: data.$1.metrics[sp.key]!,
                prev: data.$2.metrics[sp.key]!,
                debt: sp.key == 'sleep' ? debt : null,
              ),
        Text('History', style: TempoType.titleM.c(c.text1)),
        Builder(
          builder: (context) {
            final items = [
              ('Workouts', TempoIcons.run, () => const WorkoutsScreen()),
              (
                'Day timeline',
                TempoIcons.timeline,
                () => const DayTimelineScreen(),
              ),
              ('Calendar', TempoIcons.calendar, () => const CalendarScreen()),
              (
                'Baselines',
                TempoIcons.baselines,
                () => const BaselinesScreen(),
              ),
              // Health sources read it from heart rate (P1).
              ('Stress', TempoIcons.stress, () => const StressScreen()),
            ];
            Widget tile((String, String, Widget Function()) e) => Pressable(
              label: e.$1,
              onTap: () => push(context, e.$3()),
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: c.surface1,
                  borderRadius: BorderRadius.circular(TempoRadii.md),
                ),
                child: Row(
                  children: [
                    TempoIcon(e.$2, size: 18, color: c.text1),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        e.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TempoType.label.c(c.text1),
                      ),
                    ),
                    TempoIcon(TempoIcons.chevron, size: 14, color: c.text3),
                  ],
                ),
              ),
            );
            // An even grid of two columns: every tile the same width and height.
            return Column(
              children: [
                for (var r = 0; r < items.length; r += 2) ...[
                  if (r > 0) const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: tile(items[r])),
                      const SizedBox(width: 8),
                      Expanded(
                        child: r + 1 < items.length
                            ? tile(items[r + 1])
                            : const SizedBox(),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

/// The week so far (or, on Monday, last week) in one card: opens the
/// week in review.
/// v3 Health tab (canvas "Health"): am I healthy, and what moves it?
/// Body check, then Tempo Age, sleep, the numbers at a glance and what
/// moves them; the charts are one level down.
extension on _TrendsState {
  Widget _health(BuildContext context, TodayData? today) {
    final c = context.c;
    final dueN = dueCount(ref.watch(checkupsProvider).value ?? const []);
    return TempoPage(
      gap: 14,
      bottom: 100,
      heroCount: 2,
      children: [
        SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Health', style: TempoType.pageTitle.c(c.text1)),
          ),
        ),
        // Tempo Air: Tempo Age on the sky, then the body check.
        const TempoAgeSummary(),
        const BodyCheckCard(),
        // 0.15.0: your 90-day focus, or a card to pick one.
        const FocusCard(offer: true),
        const MomentCard(),
        // v3 (canvas "Health"): sleep, fitness, weight and blood.
        const HealthTiles(),
        const SleepPlanRow(),
        const DiscoveriesSection(),
        const LastTimeCard(),
        // Your own pick of numbers, under the canvas's four.
        const TodayTiles(),
        const _WeekCard(),
        Section(
          title: 'More',
          child: CardList(
            children: [
              ListRow(
                'Check-ups',
                sub: 'Retests every 3 months: run, blood, strength',
                value: dueN == 0 ? null : '$dueN due',
                onTap: () => push(context, const CheckupsScreen()),
              ),
              ListRow(
                'Balance check',
                sub: 'Five kinds of fitness, and seasons for the weakest',
                onTap: () => push(context, const BalanceScreen()),
              ),
              ListRow(
                'Trends',
                sub: 'Every number over 7 days to a year, with your week',
                onTap: () => push(context, const TrendsScreen()),
              ),
              ListRow(
                'Workouts',
                onTap: () => push(context, const WorkoutsScreen()),
              ),
              ListRow(
                'Day timeline',
                onTap: () => push(context, const DayTimelineScreen()),
              ),
              ListRow(
                'Calendar',
                onTap: () => push(context, const CalendarScreen()),
              ),
              ListRow(
                'Baselines',
                onTap: () => push(context, const BaselinesScreen()),
              ),
              ListRow(
                'Stress',
                onTap: () => push(context, const StressScreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WeekCard extends ConsumerWidget {
  const _WeekCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final mon = reviewMonday(now);
    final r = ref.watch(weekReviewProvider(st.dateKey(mon))).value;
    final c = context.c;
    return TempoCard(
      label: 'Week in review',
      onTap: () => push(context, WeeklyReviewScreen(monday: mon)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Overline(
                  now.weekday == DateTime.monday ? 'Last week' : 'This week',
                ),
                const SizedBox(height: 6),
                Text(
                  r?.headline ?? 'Week in review',
                  style: TempoType.titleM.c(c.text1),
                ),
                const SizedBox(height: 2),
                Text(
                  'Planned vs done, health minimums, Tempo Age',
                  style: TempoType.bodyS.c(c.text2),
                ),
              ],
            ),
          ),
          TempoIcon(TempoIcons.chevron, size: 18, color: c.text3, stroke: 2),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.spec,
    required this.cur,
    required this.prev,
    this.debt,
  });
  final _Spec spec;
  final List<double?> cur, prev;
  final double? debt;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final known = cur.whereType<double>().toList();
    final prevKnown = prev.whereType<double>().toList();
    double avg(List<double> x) => x.reduce((a, b) => a + b) / x.length;
    final enough = known.length >= (cur.length <= 7 ? 3 : 7);
    String delta = '';
    if (enough && prevKnown.isNotEmpty) {
      final d = avg(known) - avg(prevKnown);
      final txt = spec.key == 'strain'
          ? d.abs().toStringAsFixed(1)
          : spec.key == 'steps'
          ? grouped(d.abs().round())
          : spec.key == 'weight'
          ? d.abs().toStringAsFixed(1)
          : '${d.abs().round()}';
      delta = d.abs() < (spec.key == 'strain' ? .05 : 0.5)
          ? 'steady'
          : '${d > 0 ? '+' : '−'}$txt vs previous';
    }
    String pb = '';
    if (spec.key == 'sleep' && debt != null) {
      pb = 'Debt now ${hmShort(debt!)}';
    } else if (spec.pbLabel != null && known.isNotEmpty) {
      final best = spec.lowIsBest
          ? known.reduce((a, b) => a < b ? a : b)
          : known.reduce((a, b) => a > b ? a : b);
      pb =
          '${spec.pbLabel} ${spec.fmt(best)}${spec.key == 'recovery' ? '%' : ''}';
    }
    final (lo, hi) = spec.fit && known.isNotEmpty
        ? (
            known.reduce((a, b) => a < b ? a : b) - 1,
            known.reduce((a, b) => a > b ? a : b) + 1,
          )
        : (spec.lo, spec.hi);
    final band = known.length < 3
        ? null
        : (sc.quantile(known, .2)!, sc.quantile(known, .8)!);
    return TempoCard(
      // Weight has no screen of its own yet; the card is the trend.
      onTap: spec.key == 'weight' ? null : () => push(context, spec.page()),
      label: spec.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(spec.name, style: TempoType.label.c(c.text1)),
              if (spec.badge != null) ...[
                const SizedBox(width: 8),
                TempoBadge(spec.badge!, small: true),
              ],
              const Spacer(),
              Text(pb, style: TempoType.caption.c(c.text3).tnum),
            ],
          ),
          const SizedBox(height: 10),
          if (!enough)
            TempoEmpty(
              spec.key == 'recovery'
                  ? 'Your recovery line starts after night 14, once Tempo knows your normal.'
                  : 'Your line starts after 7 days; gaps stay gaps, not zeros.',
              kind: EmptyKind.trend,
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(spec.fmt(avg(known)), style: TempoType.scoreS.c(c.text1)),
                const SizedBox(width: 8),
                Text(spec.unit, style: TempoType.caption.c(c.text3)),
                const Spacer(),
                Text(delta, style: TempoType.caption.c(c.text2).tnum),
              ],
            ),
            const SizedBox(height: 10),
            SvgChart(
              height: 110,
              stretchHeight: 76,
              semantics: '${spec.name} trend',
              draw: (ink, box) {
                // Past 90 days a point is a week's mean, drawn as a line.
                final long = cur.length > 90;
                final pts = long ? bucketed(cur, 7) : cur;
                final kind = long ? _Kind.line : spec.kind;
                final n = pts.length;
                double y(double v) =>
                    104 - ((v - lo) / (hi - lo)).clamp(0, 1) * 100;
                final step = 520 / n;
                if (band != null) {
                  ink.rect(
                    Rect.fromLTRB(0, y(band.$2), 520, y(band.$1)),
                    ink.c.surface3,
                    opacity: .75,
                  );
                }
                switch (kind) {
                  case _Kind.bar:
                    for (final (i, v) in pts.indexed) {
                      if (v == null) continue;
                      ink.rect(
                        Rect.fromLTWH(
                          i * step + step * .18,
                          y(v),
                          step * .64,
                          104 - y(v),
                        ),
                        spec.color!(context, v),
                        radius: 2,
                      );
                    }
                  case _Kind.dot:
                    ink.gappedLine(
                      [
                        for (final (i, v) in pts.indexed)
                          v == null ? null : Offset(i * step + step / 2, y(v)),
                      ],
                      ink.c.text1,
                      w: 2.5,
                    );
                    for (final (i, v) in pts.indexed) {
                      if (v != null) {
                        ink.rect(
                          Rect.fromLTWH(
                            i * step + step / 2 - 4,
                            y(v) - 4,
                            8,
                            8,
                          ),
                          spec.color!(context, v),
                          radius: 2,
                        );
                      }
                    }
                  case _Kind.line:
                    ink.gappedLine(
                      [
                        for (final (i, v) in pts.indexed)
                          v == null ? null : Offset(i * step + step / 2, y(v)),
                      ],
                      ink.c.text1,
                      w: 2.5,
                    );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
