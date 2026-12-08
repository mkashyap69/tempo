import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import '../core/coach_service.dart' show dayOf;
import '../core/focus.dart' show loadFocusPlan;
import '../core/everyday.dart' show signalName;
import '../core/format.dart' show dayShort;
import '../core/home_widgets.dart';
import '../core/journal.dart';
import '../core/profile.dart';
import '../core/today.dart';
import '../design/air.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'baselines.dart';
import 'discoveries.dart';
import 'coach.dart' show CoachTab, openCoachAt;
import 'everyday_cards.dart';
import 'journal.dart';
import 'longevity.dart';
import 'message_card.dart';
import 'nav.dart';
import 'recovery.dart';
import 'sleep.dart';
import 'strain.dart';
import 'strength_log.dart';
import 'weekly_review.dart';

/// One shown insight as kept in [Keys.highlightLog]: kind, key, day and
/// title, and (from the archive, 24 Nov) its text, tag and action so the
/// archive can show it again as it was. Older entries have only a title.
typedef ShownInsight = ({
  String kind,
  String key,
  DateTime day,
  String title,
  String body,
  String tag,
  String? action,
  String actionLabel,
});

/// How many shown insights the archive keeps (about a year).
const insightLogKeep = 365;

Future<List<ShownInsight>> loadInsightLog(st.TempoDb db) async {
  try {
    final raw = await db.setting(Keys.highlightLog);
    if (raw == null || raw.isEmpty) return const [];
    return [
      for (final e in (jsonDecode(raw) as List).cast<List<dynamic>>())
        (
          kind: e[0] as String,
          key: e[1] as String,
          day: DateTime.parse(e[2] as String),
          title: e.length > 3 ? e[3] as String : '',
          body: e.length > 4 ? e[4] as String : '',
          tag: e.length > 5 ? e[5] as String : '',
          action: e.length > 6 ? e[6] as String? : null,
          actionLabel: e.length > 7 ? e[7] as String : '',
        ),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> _logInsight(st.TempoDb db, sc.Highlight h, DateTime day) async {
  final log = [...await loadInsightLog(db)];
  if (log.any((s) => s.key == h.key && st.dateKey(s.day) == st.dateKey(day))) {
    return;
  }
  log.add((
    kind: h.kind.name,
    key: h.key,
    day: day,
    title: h.title,
    body: h.body,
    tag: h.tag,
    action: h.action.name,
    actionLabel: h.actionLabel,
  ));
  final keep = log.length > insightLogKeep
      ? log.sublist(log.length - insightLogKeep)
      : log;
  await db.putSetting(
    Keys.highlightLog,
    jsonEncode([
      for (final s in keep)
        [
          s.kind,
          s.key,
          st.dateKey(s.day),
          s.title,
          s.body,
          s.tag,
          s.action,
          s.actionLabel,
        ],
    ]),
  );
}

/// Today's facts for the insight ranker, from what the app already loads.
Future<sc.HighlightFacts> highlightFacts(
  st.TempoDb db,
  Ref ref,
  TodayData t,
) async {
  final body = await ref.watch(bodySignalsProvider.future);
  final rhythm = await ref.watch(rhythmProvider.future);
  final move = await ref.watch(movementProvider.future);
  final now = DateTime.now();

  ({String key, String name, String effect, bool hurts})? impact;
  try {
    final (list, config) = await ref.watch(
      impactsProvider(sc.Outcome.recovery).future,
    );
    final top = list.where(
      (i) =>
          i.shown &&
          // The card says "after you log it" and offers going without it:
          // only habits you log, never automatic ones like Zone 2 training.
          config.asked.any((d) => d.key == i.key) &&
          (i.confidence == sc.ImpactConfidence.high ||
              i.confidence == sc.ImpactConfidence.moderate),
    );
    if (top.isNotEmpty) {
      final i = top.first;
      impact = (
        key: i.key,
        name: config.def(i.key)?.name ?? i.key,
        // Unsigned: the card says "lower" or "higher" in words.
        effect: effectText(i.outcome, i.effect).substring(1),
        hurts: !i.helps,
      );
    }
  } catch (_) {}

  ({String key, String name, String result})? done;
  final past = await loadPastExperiments(db);
  if (past.isNotEmpty) {
    final e = past.first;
    final since = dayOf(now).difference(dayOf(e.end)).inDays;
    if (since >= 0 && since <= 3) {
      final config = await loadJournalConfig(db);
      done = (
        key: e.key,
        name: config.def(e.key)?.name ?? e.key,
        result:
            '14 days of ${e.doIt ? 'doing it' : 'going without'} are in. See what it did to your recovery and sleep.',
      );
    }
  }

  double? ageDelta;
  String? ageLever;
  try {
    final d = await ref.watch(longevityProvider.future);
    final w = d.weekAgo, l = d.latest;
    if (w != null && l != null) {
      ageDelta = l.tempoAge - w.tempoAge;
      if (d.changes.isNotEmpty) ageLever = leverName(d.changes.first.$1);
    }
  } catch (_) {}

  final prior = t.history.take(90);
  double? lowest(Iterable<double?> xs) {
    final v = xs.whereType<double>();
    return v.length < 30 ? null : v.reduce((a, b) => a < b ? a : b);
  }

  double? highest(Iterable<double?> xs) {
    final v = xs.whereType<double>();
    return v.length < 30 ? null : v.reduce((a, b) => a > b ? a : b);
  }

  int? strengthGap;
  if (t.profile.likes.contains(sc.Sport.strength)) {
    final ws = await db.workoutsBetween(
      now.subtract(const Duration(days: 30)),
      now,
    );
    final last = ws
        .where((w) => w.sport == 'strength')
        .map((w) => st.fromTs(w.start))
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    strengthGap = last == null ? 30 : dayOf(now).difference(dayOf(last)).inDays;
  }

  return sc.HighlightFacts(
    bodyOff: body.level == sc.BodyLevel.rest
        ? const []
        : [for (final r in body.off) signalName(r.key)],
    debtHours: t.debt,
    sri: rhythm.sri,
    jetlagMinutes: rhythm.jetlag?.minutes,
    stillMinutes: move.still?.minutes,
    briskAvg: move.briskAvg,
    weekday: now.weekday,
    impact: impact,
    experimentDone: done,
    load: t.load.status,
    loadPercent: t.load.status == sc.LoadStatus.learning
        ? null
        : t.load.percentVsNormal,
    ageDelta: ageDelta,
    ageLever: ageLever,
    rhr: t.score?.rhr,
    rhrLow: lowest(prior.map((d) => d.rhr)),
    hrv: t.score?.hrv,
    hrvHigh: highest(prior.map((d) => d.hrv)),
    strengthGapDays: strengthGap,
    easyDay:
        t.restDay ||
        t.state == sc.DayState.easeOff ||
        t.state == sc.DayState.rest,
  );
}

/// Today's one insight, or null (rest days, Mondays, nothing new).
final todayHighlightProvider = FutureProvider<sc.Highlight?>((ref) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  final t = await ref.watch(todayProvider.future);
  if (t.firstDay || t.calibrating || t.stale) return null;
  final now = DateTime.now();
  final facts = await highlightFacts(db, ref, t);
  final log = await loadInsightLog(db);
  // 0.15.0: while a focus runs, insights stick to it (body signals and
  // wins always show).
  var cands = sc.highlightCandidates(facts);
  final focus = await loadFocusPlan(db);
  final keep = focus == null ? null : sc.focusInsightKinds(focus.kind);
  if (keep != null) {
    cands = [
      for (final h in cands)
        if (keep.contains(h.kind.name) ||
            sc.focusAlwaysKinds.contains(h.kind.name))
          h,
    ];
  }
  final pick = sc.pickHighlight(
    cands,
    [for (final s in log) (kind: s.kind, key: s.key, day: s.day)],
    now,
    restDay: t.restDay || t.state == sc.DayState.rest,
    monday: now.weekday == DateTime.monday,
  );
  if (pick != null) await _logInsight(db, pick, dayOf(now));
  return pick;
});

/// "Last time": the night after a behaviour logged yesterday (mornings)
/// or today (from 17:00), against your other days (V4). The most notable
/// one, or null.
final lastTimeProvider = FutureProvider<(sc.LastTime, String)?>((ref) async {
  ref.watch(dbTickProvider);
  final db = ref.watch(dbProvider);
  final now = DateTime.now();
  final today = dayOf(now);
  final config = await loadJournalConfig(db);
  final day = now.hour >= 17 ? today : today.subtract(const Duration(days: 1));
  final keys = {
    for (final r in await db.journalFor(day))
      if (r.value &&
          r.tag != sc.checkinTag &&
          config.def(r.tag)?.kind == sc.EntryKind.yesNo)
        r.tag,
  };
  if (keys.isEmpty) return null;
  final days = await ref.watch(impactDaysProvider.future);
  (sc.LastTime, String)? best;
  double size(sc.LastTime l) => [
    (l.rhr?.abs() ?? 0) / 3,
    (l.recovery?.abs() ?? 0) / 10,
    (l.slept?.abs() ?? 0) / .5,
  ].reduce((a, b) => a > b ? a : b);
  for (final k in keys) {
    final l = sc.lastTime(days, k);
    if (l == null || !l.notable) continue;
    if (best == null || size(l) > size(best.$1)) {
      best = (l, config.def(k)?.name ?? k);
    }
  }
  return best;
});

class LastTimeCard extends ConsumerWidget {
  const LastTimeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(lastTimeProvider).value;
    if (v == null) return const SizedBox.shrink();
    final (l, name) = v;
    final sc0 = context.s;
    final evening = DateTime.now().hour >= 17;
    Marker m(String what, double d, String unit, {required bool upIsGood}) {
      final good = (d > 0) == upIsGood;
      final n = d.abs();
      return (
        glyph: d > 0 ? '▲' : '▼',
        text:
            '${n < 10 && unit == 'h' ? n.toStringAsFixed(1) : n.round()}$unit $what',
        color: good ? sc0.recHigh : sc0.recLow,
      );
    }

    return MessageCard(
      id: 'lasttime:${l.key}',
      icon: TempoIcons.journal,
      color: sc0.sleepChannel,
      overline: evening ? 'Tonight, last time' : 'After yesterday',
      title: name,
      body: sc.lastTimeLine(l, name),
      markers: [
        if (l.rhr case final d? when d.abs() >= 1)
          m('resting HR', d, ' bpm', upIsGood: false),
        if (l.recovery case final d? when d.abs() >= 1)
          m('recovery', d, '', upIsGood: true),
        if (l.slept case final d? when d.abs() >= .1)
          m('sleep', d, 'h', upIsGood: true),
      ],
      footnote:
          'Your own nights before and after, not adjusted for anything else.',
      actionLabel: 'See your journal',
      onAction: () => push(context, const JournalScreen(standalone: true)),
    );
  }
}

Color _tagColor(BuildContext context, sc.HighlightKind k) => switch (k) {
  sc.HighlightKind.sleepDebt ||
  sc.HighlightKind.regularity ||
  sc.HighlightKind.socialJetlag => context.s.sleepChannel,
  sc.HighlightKind.bodySignal => context.s.recMid,
  sc.HighlightKind.load => context.s.loadBuilding,
  sc.HighlightKind.stillStretch ||
  sc.HighlightKind.brisk => context.s.strain[2],
  sc.HighlightKind.personalBest => context.s.recHigh,
  _ => context.c.text2,
};

/// Runs a card's action: every insight lands somewhere real.
Future<void> runInsightAction(
  BuildContext context,
  WidgetRef ref,
  sc.HighlightAction a,
) async {
  switch (a) {
    case sc.HighlightAction.signals:
      await push(context, const RecoveryScreen());
    case sc.HighlightAction.tonight || sc.HighlightAction.sleep:
      await push(context, const SleepScreen());
    case sc.HighlightAction.experiment || sc.HighlightAction.tryExperiment:
      await push(context, const JournalScreen(standalone: true));
    case sc.HighlightAction.week:
      openCoachAt(context, CoachTab.week);
    case sc.HighlightAction.bedtimeNudge:
      final db = ref.read(dbProvider);
      await db.putSetting(Keys.bedtimeNudge, '30');
      await rescheduleNotifications(db);
      if (context.mounted) {
        showTempoToast(context, 'Bedtime nudge on, 30 min before bed');
      }
    case sc.HighlightAction.tempoAge:
      await push(context, const LongevityScreen(standalone: true));
    case sc.HighlightAction.day:
      await push(context, const StrainScreen());
    case sc.HighlightAction.picks:
      await openLive(context, ref, plan: sc.sessionTemplate('easy_walk'));
    case sc.HighlightAction.trend:
      await push(context, const BaselinesScreen());
    case sc.HighlightAction.logStrength:
      await push(context, const StrengthLogScreen());
  }
}

/// Today's insight: one card, one action, put away with ✕ or a swipe (D5).
class TodayInsightCard extends ConsumerWidget {
  const TodayInsightCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(todayHighlightProvider).value;
    if (h == null) return const SizedBox.shrink();
    return MessageCard(
      id: 'insight:${h.key}',
      icon: insightIcon(h.kind),
      color: _tagColor(context, h.kind),
      overline: 'Today’s insight',
      tag: h.tag,
      title: h.title,
      body: h.body,
      actionLabel: h.actionLabel,
      onAction: () => runInsightAction(context, ref, h.action),
    );
  }
}

/// The icon in an insight's circle.
String insightIcon(sc.HighlightKind k) => switch (k) {
  sc.HighlightKind.bodySignal => TempoIcons.heartRate,
  sc.HighlightKind.sleepDebt ||
  sc.HighlightKind.regularity ||
  sc.HighlightKind.socialJetlag => TempoIcons.sleep,
  sc.HighlightKind.experimentDone ||
  sc.HighlightKind.journalImpact => TempoIcons.journal,
  sc.HighlightKind.load => TempoIcons.load,
  sc.HighlightKind.tempoAge => TempoIcons.longevity,
  sc.HighlightKind.stillStretch || sc.HighlightKind.brisk => TempoIcons.steps,
  sc.HighlightKind.personalBest => TempoIcons.trends,
  sc.HighlightKind.strength => TempoIcons.strength,
};

/// Monday on Today: last week in review, until opened or put away.
class WeekReviewCard extends ConsumerWidget {
  const WeekReviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    if (now.weekday != DateTime.monday) return const SizedBox.shrink();
    final seen = ref.watch(settingProvider(Keys.weekCardDone));
    if (!seen.hasValue || seen.value == st.dateKey(now)) {
      return const SizedBox.shrink();
    }
    final c = context.c;
    Future<void> open() async {
      await ref.read(dbProvider).putSetting(Keys.weekCardDone, st.dateKey(now));
      if (context.mounted) await push(context, const WeeklyReviewScreen());
    }

    return TempoCard(
      label: 'Last week in review',
      onTap: open,
      child: Row(
        children: [
          TempoIcon(TempoIcons.calendar, size: 22, color: c.text1),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Overline('Monday'),
                const SizedBox(height: 4),
                Text('Your week in review', style: TempoType.titleM.c(c.text1)),
                const SizedBox(height: 2),
                Text(
                  'How last week went, what Tempo Age did, and next week’s plan.',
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

/// Progress: what your journal and Tempo have found, newest first.
class DiscoveriesSection extends ConsumerWidget {
  const DiscoveriesSection({super.key, this.title = 'Discoveries'});
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final impacts = ref.watch(impactsProvider(sc.Outcome.recovery)).value;
    final j = ref.watch(journalProvider).value;
    final log = ref.watch(_logProvider).value ?? const [];
    final c = context.c, s = context.s;
    final found = [
      if (impacts != null)
        for (final i in impacts.$1.where((i) => i.shown).take(3))
          (i, impacts.$2.def(i.key)?.name ?? i.key),
    ];
    final earlier = log.reversed
        .where((e) => e.title.isNotEmpty)
        .take(found.isEmpty ? 4 : 2)
        .toList();
    final rows = <Widget>[
      for (final (i, name) in found)
        ListRow(
          name,
          sub: confidenceWord(i.confidence),
          trailing: Text(
            '${effectText(i.outcome, i.effect)} recovery',
            style: TempoType.bodyS.c(i.helps ? s.recHigh : s.recLow).tnum,
          ),
          onTap: () => push(context, const JournalScreen(standalone: true)),
        ),
      if (j?.experiment case final e?)
        ListRow(
          'Experiment: ${j!.config.def(e.key)?.name ?? e.key}',
          sub: 'Day ${e.dayOn(DateTime.now())} of ${e.days}',
          onTap: () => push(context, const JournalScreen(standalone: true)),
        ),
      for (final e in earlier)
        ListRow(
          e.title,
          sub: 'Insight · ${_ago(e.day)}',
          onTap: () => push(context, const InsightArchiveScreen()),
        ),
      // v3: what to test next, biggest measured effect first; one
      // experiment runs at a time.
      if (j != null && j.experiment == null && impacts != null)
        for (final idea in sc.experimentSuggestions([
          // Only habits you log: never "skip your Zone 2 training".
          for (final i in impacts.$1)
            if (impacts.$2.asked.any((d) => d.key == i.key)) i,
        ], max: 2))
          ListRow(
            'Try 14 days ${idea.doIt ? 'of' : 'without'} ${(impacts.$2.def(idea.key)?.name ?? idea.key).toLowerCase()}',
            sub:
                '${effectText(sc.Outcome.recovery, idea.effect)} recovery when you do · ${confidenceWord(idea.confidence).toLowerCase()}',
            value: 'Start',
            onTap: () async {
              final db = ref.read(dbProvider);
              await startExperiment(db, idea.key, idea.doIt);
              if (context.mounted) {
                showTempoToast(context, 'Experiment started');
              }
            },
          ),
    ];
    return Section(
      title: title,
      // v3: Discoveries has its own screen.
      trailing: Pressable(
        label: 'All discoveries',
        onTap: () => push(context, const DiscoveriesScreen()),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('All ›', style: TempoType.bodyS.c(c.text2)),
        ),
      ),
      child: rows.isEmpty
          ? TempoCard(
              child: Text(
                (j?.count ?? 0) < journalInsightsAt
                    ? 'Check in each morning: after $journalInsightsAt check-ins (${j?.count ?? 0} so far) Tempo shows what your habits do to your sleep and recovery.'
                    : 'Nothing clear yet. Keep checking in; patterns firm up over weeks.',
                style: TempoType.bodyS.c(c.text2),
              ),
            )
          : CardList(
              children: [
                for (final (k, r) in rows.indexed) ...[
                  if (k > 0) const Hair(),
                  r,
                ],
              ],
            ),
    );
  }

  static String _ago(DateTime d) {
    final n = dayOf(DateTime.now()).difference(dayOf(d)).inDays;
    return n == 0
        ? 'today'
        : n == 1
        ? 'yesterday'
        : '$n days ago';
  }
}

final _logProvider = dbQuery((db, _) => loadInsightLog(db));

final _archiveProvider = dbQuery((db, _) => loadInsightLog(db));

/// Every insight Today has shown, newest first, by month: an insight never
/// disappears once its day is over. Kept on the phone in the insight log
/// (about a year).
class InsightArchiveScreen extends ConsumerWidget {
  const InsightArchiveScreen({super.key});

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = (ref.watch(_archiveProvider).value ?? const [])
        .where((e) => e.title.isNotEmpty)
        .toList()
        .reversed
        .toList();
    final byMonth = <String, List<ShownInsight>>{};
    for (final e in log) {
      (byMonth['${_months[e.day.month - 1]} ${e.day.year}'] ??= []).add(e);
    }
    final now = DateTime.now();
    final month = log
        .where((e) => e.day.year == now.year && e.day.month == now.month)
        .length;
    return TempoPage(
      gap: 22,
      heroCount: 2,
      skyTint: context.s.sleepChannel,
      children: [
        const DetailHeader(title: 'All insights'),
        AirHeadline(
          overline: log.isEmpty ? 'None yet' : 'Kept so far',
          value: '${log.length}',
          unit: log.length == 1 ? 'insight' : 'insights',
          line: log.isEmpty
              ? 'Today shows one insight a day once your scores are ready. '
                    'Each one is kept here.'
              : '$month this month. Each stays here after its day.',
          color: context.s.sleepChannel,
        ),
        for (final m in byMonth.entries)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Overline(m.key),
              ),
              const SizedBox(height: 8),
              for (final e in m.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ArchivedInsight(e),
                ),
            ],
          ),
      ],
    );
  }
}

class _ArchivedInsight extends ConsumerWidget {
  const _ArchivedInsight(this.e);
  final ShownInsight e;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final action = sc.HighlightAction.values.asNameMap()[e.action];
    final kind = sc.HighlightKind.values.asNameMap()[e.kind];
    return TempoCard(
      label: e.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Overline(dayShort(e.day))),
              if (e.tag.isNotEmpty)
                TempoBadge(
                  e.tag,
                  color: kind == null ? null : _tagColor(context, kind),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(e.title, style: TempoType.label.c(c.text1).tnum),
          if (e.body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(e.body, style: TempoType.bodyS.c(c.text2).tnum),
          ],
          if (action != null && e.actionLabel.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TempoButton(
                e.actionLabel,
                small: true,
                kind: ButtonKind.ghost,
                onTap: () => runInsightAction(context, ref, action),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
