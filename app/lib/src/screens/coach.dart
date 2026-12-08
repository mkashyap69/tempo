import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import '../core/coach_service.dart';
import '../core/format.dart';
import '../core/pause.dart';
import '../core/today.dart';
import '../design/chart.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'cardio_load.dart';
import 'coach_settings.dart';
import 'goal.dart';
import '../core/coach_extras.dart' show CoachExtras;
import 'coach_parts.dart';
import 'nav.dart';
import 'plan_changes.dart';
import 'plan_parts.dart';
import 'train_v3.dart';
import 'balance.dart' show SeasonCard;
import 'plan_week.dart';
import 'shared.dart';
import 'weekly_plan.dart';
import 'weekly_review.dart';
import 'workouts.dart';

/// The current week: plan rows and actual strain per day.
class WeekView {
  WeekView(this.monday, this.rows, this.scores);
  final DateTime monday;
  final List<st.PlanDay> rows;
  final Map<String, st.DailyScore> scores;

  sc.Session session(int i) =>
      sc.Session.fromJson(jsonDecode(rows[i].session) as Map<String, dynamic>);
  sc.Session? original(int i) => rows[i].original == null
      ? null
      : sc.Session.fromJson(
          jsonDecode(rows[i].original!) as Map<String, dynamic>,
        );
  double? actual(int i) => scores[rows[i].date]?.strain;
  DateTime date(int i) => monday.add(Duration(days: i));
}

final weekProvider = FutureProvider<WeekView>((ref) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  final today = dayOf(DateTime.now());
  final rows = await CoachService(db).ensureWeek(today);
  final mon = mondayOf(today);
  final scores = await db.scoresBetween(mon, mon.add(const Duration(days: 6)));
  return WeekView(mon, rows, {for (final s in scores) s.date: s});
});

final loadHistoryProvider =
    FutureProvider<List<({double acute, double chronic})>>((ref) async {
      ref.watch(dbTickProvider);
      return sc.loadHistory(
        await dailyTrimp(
          ref.watch(dbProvider),
          dayOf(DateTime.now()),
          // A year of weeks (U1), plus the 6 weeks the first one's
          // normal is built from.
          days: 7 * (52 + 6),
        ),
        weeks: 52,
      );
    });

/// Train's sections, in the switcher's order (0.21.1: they change in
/// place instead of opening a page).
enum CoachTab { week, goal, fitness, history }

/// The last place Plan was opened at, for tests and deep links.
final coachTab = ValueNotifier<CoachTab>(CoachTab.week);

/// Shows Plan at [t]: switches to the Plan tab (or pushes Plan where there
/// is no tab bar), then opens the goal on top for [CoachTab.goal].
void openCoachAt(BuildContext context, CoachTab t) {
  coachTab.value = t;
  if (shellMounted) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    shellTab.value = 1;
  } else {
    push(
      context,
      t == CoachTab.goal
          ? const GoalScreen()
          : const CoachScreen(standalone: true),
    );
    // A pushed Train opens at the week; the next one starts there too.
    if (t != CoachTab.goal) coachTab.value = CoachTab.week;
  }
}

/// Plan: today's session with how and why, the week as an agenda (missed
/// sessions as one line with options, Move / Skip on the days ahead) and
/// the goal in one card.
class CoachScreen extends ConsumerWidget {
  const CoachScreen({super.key, this.standalone = false});

  /// Pushed from a detail screen (shows a back button, no tab padding).
  final bool standalone;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ValueListenableBuilder<CoachTab>(
        valueListenable: coachTab,
        builder: (context, tab, _) => _build(context, ref, tab),
      );

  Widget _build(BuildContext context, WidgetRef ref, CoachTab tab) {
    final t = ref.watch(todayProvider).value;
    final w = ref.watch(weekProvider).value;
    final x = ref.watch(coachExtrasProvider).value;
    if (t == null || w == null) return Scaffold(backgroundColor: context.c.bg);
    final c = context.c;
    final note = t.pause != null || t.stale;

    return TempoPage(
      // Each section keeps its own scroll position's start: a new key
      // per section scrolls back to the top on switching.
      key: ValueKey('train-${tab.name}'),
      gap: 14,
      bottom: standalone ? 48 : 100,
      // Tempo Air: the title, the switcher and, on the week, its days on
      // the sky.
      heroCount: (note ? 3 : 2) + (tab == CoachTab.week ? 1 : 0),
      children: [
        if (standalone)
          const DetailHeader(title: 'Train', trailing: GoalPill())
        else
          SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Text('Train', style: TempoType.pageTitle.c(c.text1)),
                ),
                const GoalPill(),
              ],
            ),
          ),
        if (t.pause != null)
          _Note(
            'Paused (${pauseLabel(t.pause!.reason).toLowerCase()}). The plan won’t adapt and nothing is carried forward; do what feels right.',
          )
        else if (t.stale)
          _Note(
            'Plan is from ${t.lastSync == null ? 'before your last sync' : clockOf(t.lastSync!)}. Sync to adapt it to last night.',
            action: TempoButton(
              'Sync',
              small: true,
              kind: ButtonKind.secondary,
              onTap: () => ref.read(syncProvider.notifier).syncNow(),
            ),
          ),
        // v3 (canvas "Train"): This week · Goal · Fitness · History.
        TempoSegmented<int>(
          key: const ValueKey('train-switcher'),
          values: const [0, 1, 2, 3],
          labels: const ['This week', 'Goal', 'Fitness', 'History'],
          selected: tab.index,
          onChanged: (i) {
            TempoHaptics.selection();
            coachTab.value = CoachTab.values[i];
          },
        ),
        ...switch (tab) {
          CoachTab.week => _week(context, t, x),
          CoachTab.goal => const [GoalBody()],
          CoachTab.fitness => const [CardioLoadScreen(embedded: true)],
          CoachTab.history => const [WorkoutsScreen(embedded: true)],
        },
      ],
    );
  }

  List<Widget> _week(BuildContext context, TodayData t, CoachExtras? x) => [
    // v3 (canvas "Train"): day strip and today, the week as an
    // agenda, what changed, the goal, strength, quick start; then
    // fitness and the rest.
    PlanDaysSection(t),
    PlanWeekCard(t),
    const PlanNextWeekCard(),
    // 0.16.0: the season you're in.
    const SeasonCard(),
    const PlanChangesSummary(),
    const PlanGoalCard(),
    const FreshnessMini(),
    const QuickStartRow(),
    const CardioLoadCard(),
    if (x != null) FocusSummary(x),
    CardList(
      children: [
        ListRow(
          'Plan changes',
          sub: 'What the coach or you changed, and why',
          onTap: () => push(context, const PlanChangesScreen()),
        ),
        ListRow(
          'Workouts',
          sub: 'Every session, with strain, zones and lifts',
          onTap: () => push(context, const WorkoutsScreen()),
        ),
        ListRow(
          'Week in review',
          sub: 'Planned vs done, health minimums, Tempo Age',
          onTap: () => push(context, const WeeklyReviewScreen()),
        ),
        ListRow(
          'Strain by day',
          sub: 'Planned vs actual, and what the coach changed',
          onTap: () => push(context, const WeekStrainScreen()),
        ),
        ListRow(
          'Availability and coach settings',
          sub: 'Days, times, preferred workouts, reminders',
          onTap: () => push(context, const CoachSettingsScreen()),
        ),
      ],
    ),
  ];
}

/// The week's strain, plan against actual, day by day.
class WeekStrainScreen extends StatelessWidget {
  const WeekStrainScreen({super.key});

  @override
  Widget build(BuildContext context) => const TempoPage(
    children: [
      DetailHeader(title: 'Strain by day'),
      WeekPlanBody(),
    ],
  );
}

/// A grey note under the title (paused, stale plan).
class _Note extends StatelessWidget {
  const _Note(this.text, {this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(TempoRadii.md),
      ),
      child: Row(
        children: [
          TempoIcon(TempoIcons.clock, size: 18, color: c.text1),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TempoType.bodyS.c(c.text2))),
          if (action != null) ...[const SizedBox(width: 12), action!],
        ],
      ),
    );
  }
}

/// Cardio load: status, an 8-week sparkline and this week's advice.
class CardioLoadCard extends ConsumerWidget {
  const CardioLoadCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(todayProvider).value;
    if (t == null) return const SizedBox.shrink();
    final x = ref.watch(coachExtrasProvider).value;
    final hist = ref.watch(loadHistoryProvider).value ?? const [];
    final c = context.c;
    return TempoCard(
      onTap: () => push(context, const CardioLoadScreen()),
      label: 'Cardio load',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Overline('Cardio load')),
              Text('8 weeks', style: TempoType.caption.c(c.text3)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${loadGlyph(t.load.status)} ${loadWord(t.load.status)}',
                      style: TempoType.titleM.c(
                        loadColor(context, t.load.status),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t.load.status == sc.LoadStatus.learning
                          ? 'Status appears after 7 days of data.'
                          : '${loadSub(t.load)}.',
                      style: TempoType.bodyS.c(c.text2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 110,
                height: 44,
                child: MiniLoad(
                  history: hist.length > 8
                      ? hist.sublist(hist.length - 8)
                      : hist,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(TempoRadii.sm),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'This week · ',
                    style: TextStyle(color: c.text3),
                  ),
                  TextSpan(
                    text: x != null && x.monotony
                        ? 'Every day has felt about the same lately — vary it: one harder, one easier.'
                        : loadAdvice(t.load.status).first,
                  ),
                ],
              ),
              style: TempoType.bodyS.c(c.text1),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line on Coach's week about load, linking to the full card.
class LoadNote extends StatelessWidget {
  const LoadNote({super.key, required this.t, required this.monotony});
  final TodayData t;
  final bool monotony;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final learning = t.load.status == sc.LoadStatus.learning;
    return TempoCard(
      label: 'Cardio load',
      onTap: () => push(context, const CardioLoadScreen()),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Overline('Load'),
                    const SizedBox(width: 8),
                    Text(
                      '${loadGlyph(t.load.status)} ${loadWord(t.load.status)}',
                      style: TempoType.label.c(
                        loadColor(context, t.load.status),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  learning
                      ? 'Status appears after 7 days of data.'
                      : monotony
                      ? 'Every day has felt about the same lately. Vary it: one harder, one easier.'
                      : loadAdvice(t.load.status).first,
                  style: TempoType.bodyS.c(c.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TempoIcon(TempoIcons.chevron, size: 16, color: c.text3, stroke: 2),
        ],
      ),
    );
  }
}

/// Planned (outline) vs actual (filled) strain per day.
class WeekBars extends StatelessWidget {
  const WeekBars({
    super.key,
    required this.week,
    required this.today,
    required this.height,
    this.labels = false,
    this.values = false,
  });
  final WeekView week;
  final int today;
  final double height;
  final bool labels, values;
  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final k = height / 21;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Builder(
              builder: (context) {
                final ses = week.session(i);
                final a = week.actual(i);
                final lo = ses.strainLo, hi = ses.strainHi;
                final inR = a != null && a >= lo && a <= hi + .5;
                final col = i == today
                    ? s.strain[0]
                    : a == null
                    ? c.trackOff
                    : a > hi + .5
                    ? s.strain[3]
                    : inR
                    ? s.strain[1]
                    : s.strain[0];
                return Column(
                  children: [
                    if (values) ...[
                      Text(
                        a == null ? '–' : n1(a),
                        style: TempoType.caption.c(c.text2).tnum,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Container(
                      height: height,
                      decoration: BoxDecoration(
                        color: i == today ? c.surface2 : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          children: [
                            Positioned(
                              left: box.maxWidth * (values ? .2 : .25),
                              right: box.maxWidth * (values ? .2 : .25),
                              bottom: lo * k,
                              height: ((hi - lo) * k).clamp(0, height),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    values ? 4 : 3,
                                  ),
                                  border: Border.all(
                                    color: c.text3,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                            if (a != null)
                              Positioned(
                                left: box.maxWidth * (values ? .36 : .38),
                                right: box.maxWidth * (values ? .36 : .38),
                                bottom: 0,
                                height: (a * k).clamp(0, height),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: col,
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'MTWTFSS'[i],
                      style: TempoType.label.c(i == today ? c.text1 : c.text2),
                    ),
                    if (labels) ...[
                      const SizedBox(height: 6),
                      Text(
                        ses.isRest ? 'Rest' : shortTitle(ses),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: TempoType.family,
                          fontSize: 10,
                          height: 1.2,
                          color: c.text3,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// Small acute vs chronic sparkline for the Coach card.
class MiniLoad extends StatelessWidget {
  const MiniLoad({super.key, required this.history});
  final List<({double acute, double chronic})> history;
  @override
  Widget build(BuildContext context) => SvgChart(
    width: 110,
    height: 44,
    semantics: 'Cardio load trend',
    draw: (ink, box) {
      if (history.length < 2) {
        ink.line(
          const Offset(0, 30),
          const Offset(40, 28),
          ink.c.text3,
          w: 1.5,
          dash: [3, 3],
        );
        return;
      }
      final all = [
        for (final h in history) ...[h.acute, h.chronic * 1.3, h.chronic * .8],
      ];
      final hi = all.reduce((a, b) => a > b ? a : b),
          lo = all.reduce((a, b) => a < b ? a : b);
      double y(double v) => 40 - (v - lo) / (hi - lo == 0 ? 1 : hi - lo) * 36;
      double x(int i) => i / (history.length - 1) * 110;
      ink.area(
        [
          for (final (i, h) in history.indexed)
            Offset(x(i), y(h.chronic * 1.3)),
        ],
        [for (final (i, h) in history.indexed) Offset(x(i), y(h.chronic * .8))],
        ink.s.loadBuilding,
        .12,
      );
      ink.polyline(
        [for (final (i, h) in history.indexed) Offset(x(i), y(h.chronic))],
        ink.c.text3,
        w: 1.5,
        dash: [3, 3],
      );
      ink.polyline(
        [for (final (i, h) in history.indexed) Offset(x(i), y(h.acute))],
        ink.c.text1,
        w: 2,
      );
    },
  );
}

/// One word for the week strip: "Intervals", "Long", "Strength".
String shortTitle(sc.Session s) => switch (s.key) {
  'threshold_run' || 'vo2_run' || 'hiit' => 'Intervals',
  'tempo_ride' => 'Tempo',
  'long_run' || 'long_ride' => 'Long Z2',
  'easy_run' || 'aerobic_run' || 'steady_run' => 'Easy run',
  'easy_ride' => 'Easy ride',
  'easy_walk' => 'Walk',
  'strength_full' || 'strength_lower' => 'Strength',
  'mobility' || 'yoga' => 'Yoga',
  'rest' => 'Rest',
  _ => s.title.split(' ').first,
};
