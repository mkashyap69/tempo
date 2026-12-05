/// Tempo Coach notifications, decided in pure Dart: which to schedule for
/// the next 48 hours, with what words and buttons, under quiet hours, a
/// daily budget, spacing and backoff. The app hands the result to the
/// platform and replaces the whole set on every evaluation.
///
/// Copy is written as a question the buttons answer, so a notification
/// stays true even if no sync ran after it was scheduled.
library;

import 'coach_moments.dart';

import 'dart:math';

import 'coach_day.dart';

const nudgeAlgo = 'nudge-1';

/// New kinds go at the end: [nudgeId] depends on the index.
enum NudgeKind {
  brief,
  session,
  missed,
  lever,
  winddown,
  rpe,
  health,
  weekly,
  journal,

  /// N2 coach moments (coach_moments.dart).
  win,
  weekGoal,
  insight,
  comeback,

  /// 0.17.0: the nap window after a rough night. Kept last: ids follow
  /// the index.
  nap,

  /// 0.19.0: morning daylight, when you track it in your journal.
  daylight,
}

/// How a kind interrupts. Passive ones go quietly to the shade.
enum NudgeLevel { passive, active }

/// Proactive kinds share the daily budget (the user didn't ask for them).
const proactiveKinds = {
  NudgeKind.session,
  NudgeKind.missed,
  NudgeKind.lever,
  NudgeKind.weekGoal,
  NudgeKind.comeback,
};

/// Kinds on by default; weekly is opt-in.
const defaultKinds = {
  NudgeKind.brief,
  NudgeKind.session,
  NudgeKind.missed,
  NudgeKind.lever,
  NudgeKind.winddown,
  NudgeKind.rpe,
  NudgeKind.health,
  NudgeKind.journal,
  NudgeKind.win,
  NudgeKind.weekGoal,
  NudgeKind.insight,
  NudgeKind.comeback,
  NudgeKind.nap,
  NudgeKind.daylight,
};

final class NudgeAction {
  const NudgeAction(this.id, this.title, {this.foreground = false});
  final String id, title;

  /// Opens the app (Start, Open); others run in the background.
  final bool foreground;
}

final class NudgeSpec {
  const NudgeSpec({
    required this.kind,
    required this.id,
    required this.fireAt,
    required this.title,
    required this.body,
    this.actions = const [],
    this.payload = const {},
    this.requested = false,
  });
  final NudgeKind kind;
  final int id;
  final DateTime fireAt;
  final String title, body;
  final List<NudgeAction> actions;
  final Map<String, Object?> payload;

  /// The user asked for it (Later, Plan 18:00): outside the budget.
  final bool requested;

  NudgeLevel get level =>
      kind == NudgeKind.brief ||
          kind == NudgeKind.daylight ||
          kind == NudgeKind.weekly ||
          kind == NudgeKind.journal ||
          kind == NudgeKind.insight
      ? NudgeLevel.passive
      : NudgeLevel.active;
}

/// Deterministic id: one per kind per day offset (0 today, 1 tomorrow).
int nudgeId(NudgeKind k, int dayOffset) => 100 + k.index * 10 + dayOffset;

/// A planned day as the nudge planner needs it.
final class NudgeDay {
  const NudgeDay({
    required this.title,
    required this.minutes,
    required this.rest,
    this.plannedMinute,
    this.status = DayStatus.pending,
    this.hard = false,
    this.key = false,
  });
  final String title;
  final int minutes;
  final bool rest, hard;

  /// A key session (hard or long): the night before it matters most.
  final bool key;

  /// Minute of day it's planned for, or null (any time).
  final int? plannedMinute;
  final DayStatus status;
}

final class NudgeContext {
  const NudgeContext({
    required this.now,
    required this.wake,
    required this.bedtime,
    required this.today,
    this.tomorrow,
    this.morning,
    this.winddownBefore,
    this.pmSlot = 18 * 60,
    this.rescue,
    this.briefLine,
    this.leverLine,
    this.stepsBehind = false,
    this.syncAgeMinutes,
    this.live = false,
    this.paused = false,
    this.kinds = defaultKinds,
    this.cap = 1,
    this.ignoreStreak = const {},
    this.sentLast7 = 0,
    this.rpeWorkout,
    this.illness = false,
    this.bodyOff = 0,
    this.healthSentToday = false,
    this.journalPending = false,
    this.model,
    this.napAt,
    this.daylightAt,
    this.quietStart,
    this.quietEnd,
    this.seed = 0,
    this.needTonight,
    this.sleepPlanLine,
    this.briefTitle,
    this.win,
    this.weekGoal,
    this.weekGoalDay = DateTime.wednesday,
    this.insight,
    this.comeback,
  });

  final DateTime now;

  /// Minutes of day.
  final int wake, bedtime;
  final NudgeDay today;
  final NudgeDay? tomorrow;

  /// Morning brief time (minute of day), null = off.
  final int? morning;

  /// Minutes before bedtime for wind-down, null = off.
  final int? winddownBefore;
  final int pmSlot;

  /// Today's same-day rescue, when the slot already passed.
  final Rescue? rescue;

  /// "Recovery 72% · in by 22:45" for today's brief.
  final String? briefLine;

  /// The lever action to nudge (e.g. "4.1k steps so far").
  final String? leverLine;
  final bool stepsBehind;
  final int? syncAgeMinutes;
  final bool live, paused;
  final Set<NudgeKind> kinds;

  /// Proactive nudges allowed per day (0–2).
  final int cap;

  /// Consecutive ignored notifications per kind (newest run).
  final Map<NudgeKind, int> ignoreStreak;

  /// Non-requested nudges posted in the last 7 days.
  final int sentLast7;

  /// A workout to rate: (id, title).
  final (int, String)? rpeWorkout;
  final bool illness, healthSentToday;

  /// Body signals off last night (resting HR, HRV or stress, breathing
  /// rate, SpO₂). Two or more is the same health alert as [illness].
  final int bodyOff;

  /// Yesterday's journal check-in isn't done yet.
  final bool journalPending;

  /// Learned timing (C5); null keeps the fixed defaults.
  final SlotModel? model;

  /// After a rough night (0.17.0): when the nap window opens today.
  final DateTime? napAt;

  /// When to suggest morning daylight (0.19.0), or null when you don't
  /// track it.
  final DateTime? daylightAt;

  /// Quiet hours you set (0.20.0), minutes of day; null for each keeps
  /// the default, bedtime to wake.
  final int? quietStart, quietEnd;

  /// Seeds the sampler so one day's refreshes agree with each other.
  final int seed;

  /// Tonight's sleep need in hours, for the wind-down.
  final double? needTonight;

  /// "Day 9 · up by 8:00" while a sleep plan runs.
  final String? sleepPlanLine;

  /// Today's brief title from the call ("Primed · recovery 78%"): the
  /// reason to open the app. Null keeps the plan title.
  final String? briefTitle;

  /// Today's win (coach_moments.dart pickWin), not yet sent.
  final Win? win;

  /// The week-goal check-in copy (weekGoalCopy), and the weekday it goes.
  final (String, String)? weekGoal;
  final int weekGoalDay;

  /// Something new Tempo found (title, body), not sent in 3 days.
  final (String, String)? insight;

  /// The come-back copy (comebackCopy), for today only.
  final (String, String)? comeback;
}

String _hours(double h) {
  final m = (h * 60).round();
  return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} m';
}

/// The wind-down's title and body for the night [offset] days from now:
/// tomorrow's key session first, then the sleep plan, then the plain need.
(String, String) winddownCopy(NudgeContext c, int offset) {
  final bed = 'bed by ${_hm(c.bedtime)}';
  final need = c.needTonight == null
      ? 'tonight’s sleep need'
      : '${_hours(c.needTonight!)} of sleep';
  final next = offset == 0 ? c.tomorrow : null;
  if (next != null && !next.rest && next.key) {
    return (
      '${next.title} tomorrow · $bed',
      'Wind down now for $need. A full night is the best prep for it.',
    );
  }
  if (c.sleepPlanLine != null) {
    return (
      'Wind down · $bed',
      'Sleep plan, ${c.sleepPlanLine}. Screens off, lights low.',
    );
  }
  return ('In bed by ${_hm(c.bedtime)}?', 'Wind down now to cover $need');
}

/// Caps and spacing.
const maxPerDay = 4, maxPerWeek = 14, spacingMinutes = 90;
const ignoreSlow = 3, ignorePause = 5;

String _hm(int m) {
  final x = m % 1440;
  return '${(x ~/ 60).toString().padLeft(2, '0')}:${(x % 60).toString().padLeft(2, '0')}';
}

/// Every notification to schedule for the next 48 hours, soonest first.
List<NudgeSpec> planNudges(NudgeContext c) {
  final day0 = DateTime(c.now.year, c.now.month, c.now.day);
  DateTime at(int offset, int minute) =>
      DateTime(day0.year, day0.month, day0.day + offset, 0, minute);
  final soon = c.now.add(const Duration(minutes: 1));
  bool future(DateTime t) => t.isAfter(c.now);

  // Quiet: from bedtime to wake (minute of day, wrapping midnight), or
  // the quiet hours you set.
  bool quiet(DateTime t) {
    final m = t.hour * 60 + t.minute;
    final set = c.quietStart != null && c.quietEnd != null;
    final b = (set ? c.quietStart! : c.bedtime) % 1440;
    final w = (set ? c.quietEnd! : c.wake) % 1440;
    return b > w ? (m >= b || m < w) : (m >= b && m < w);
  }

  // When quiet hours end, minute of day.
  final quietEnds = c.quietStart != null && c.quietEnd != null
      ? c.quietEnd!
      : c.wake;

  bool on(NudgeKind k) {
    if (!c.kinds.contains(k)) return false;
    if (c.paused && k != NudgeKind.winddown) return false;
    final s = c.ignoreStreak[k] ?? 0;
    if (s >= ignorePause) return false;
    return true;
  }

  // Three ignores in a row: every other day only.
  bool slowed(NudgeKind k, int offset) =>
      (c.ignoreStreak[k] ?? 0) >= ignoreSlow &&
      at(offset, 0).difference(DateTime(2000)).inDays.isOdd;

  final out = <NudgeSpec>[];

  // Morning brief (passive).
  if (c.morning != null && on(NudgeKind.brief)) {
    for (final o in [0, 1]) {
      final t = at(o, c.morning!);
      if (!future(t)) continue;
      final d = o == 0 ? c.today : c.tomorrow;
      out.add(
        NudgeSpec(
          kind: NudgeKind.brief,
          id: nudgeId(NudgeKind.brief, o),
          fireAt: t,
          title: o == 0 && c.briefTitle != null
              ? c.briefTitle!
              : d == null
              ? 'Your plan for today'
              : d.rest
              ? 'Today: rest day'
              : 'Today: ${d.title} ${d.minutes}′',
          body: o == 0 && c.briefLine != null
              ? c.briefLine!
              : 'Open after waking to see how ready you are',
          actions: d == null || d.rest
              ? const [NudgeAction('open', 'Open', foreground: true)]
              : const [
                  NudgeAction('open', 'Open', foreground: true),
                  NudgeAction('easier', 'Easier'),
                  NudgeAction('rest', 'Rest today'),
                ],
        ),
      );
    }
  }

  // Session reminder 15 minutes before its slot.
  if (on(NudgeKind.session)) {
    for (final o in [0, 1]) {
      final d = o == 0 ? c.today : c.tomorrow;
      if (d == null || d.rest || d.plannedMinute == null) continue;
      if (o == 0 &&
          d.status != DayStatus.pending &&
          d.status != DayStatus.moved) {
        continue;
      }
      if (d.status != DayStatus.moved && slowed(NudgeKind.session, o)) {
        continue;
      }
      final lead = c.model == null
          ? 15
          : c.model!.pick(
              NudgeKind.session,
              sessionLeads,
              weekend: at(o, 0).weekday >= 6,
              rng: Random(c.seed * 31 + o),
            );
      final t = at(o, d.plannedMinute! - lead);
      if (!future(t)) continue;
      out.add(
        NudgeSpec(
          kind: NudgeKind.session,
          id: nudgeId(NudgeKind.session, o),
          fireAt: t,
          title: '${d.title} at ${_hm(d.plannedMinute!)}?',
          body: '${d.minutes}′ · tap Start when you’re ready',
          actions: const [
            NudgeAction('start', 'Start', foreground: true),
            NudgeAction('later', 'Later 1h'),
            NudgeAction('skip', 'Skip'),
          ],
          requested: o == 0 && d.status == DayStatus.moved,
          payload: {'choice': lead},
        ),
      );
    }
  }

  // Missed slot: now if it already passed with a rescue; otherwise a
  // pre-scheduled question two hours after a morning slot ends.
  if (on(NudgeKind.missed) && !c.today.rest) {
    final r = c.rescue;
    if (c.today.status == DayStatus.missedSlot &&
        r != null &&
        r.offered &&
        (c.syncAgeMinutes ?? 0) < 180) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.missed,
          id: nudgeId(NudgeKind.missed, 0),
          fireAt: soon,
          title: '${c.today.title} not seen yet',
          body:
              'Want ${r.session!.title.toLowerCase()} ${r.session!.minutes}′ at ${_hm(r.start!)}?',
          actions: [
            const NudgeAction('done', 'Done already'),
            NudgeAction('plan_pm', 'Plan ${_hm(r.start!)}'),
            const NudgeAction('skip', 'Skip'),
          ],
          payload: {
            'start': r.start,
            'session': r.session!.key,
            'minutes': r.session!.minutes,
          },
        ),
      );
    } else if (c.today.status == DayStatus.pending &&
        c.today.plannedMinute != null &&
        c.today.plannedMinute! < 12 * 60) {
      final t = at(0, c.today.plannedMinute! + c.today.minutes + missedGrace);
      if (future(t) && !slowed(NudgeKind.missed, 0)) {
        out.add(
          NudgeSpec(
            kind: NudgeKind.missed,
            id: nudgeId(NudgeKind.missed, 0),
            fireAt: t,
            title: 'Did ${c.today.title.toLowerCase()} happen?',
            body: 'If not, there’s still time this evening',
            actions: [
              const NudgeAction('done', 'Done already'),
              NudgeAction('plan_pm', 'Plan ${_hm(c.pmSlot)}'),
              const NudgeAction('skip', 'Skip'),
            ],
            payload: {'start': c.pmSlot},
          ),
        );
      }
    }
  }

  // Lever nudge mid-afternoon, only with fresh data and nothing pending.
  if (on(NudgeKind.lever) &&
      c.stepsBehind &&
      c.leverLine != null &&
      (c.syncAgeMinutes ?? 999) < 180 &&
      c.today.status != DayStatus.pending &&
      c.today.status != DayStatus.moved &&
      !slowed(NudgeKind.lever, 0)) {
    final minute = c.model == null
        ? 15 * 60
        : c.model!.pick(
            NudgeKind.lever,
            leverMinutes,
            weekend: c.now.weekday >= 6,
            rng: Random(c.seed * 31 + 7),
          );
    final t = at(0, minute);
    if (future(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.lever,
          payload: {'choice': minute},
          id: nudgeId(NudgeKind.lever, 0),
          fireAt: t,
          title: c.leverLine!,
          body: 'A 10′ walk after work could help',
          actions: const [
            NudgeAction('got_it', 'Got it'),
            NudgeAction('not_today', 'Not today'),
          ],
        ),
      );
    }
  }

  // Wind-down.
  if (c.winddownBefore != null && on(NudgeKind.winddown)) {
    for (final o in [0, 1]) {
      final t = at(o, bedScale(c.bedtime) - c.winddownBefore!);
      if (!future(t)) continue;
      out.add(
        NudgeSpec(
          kind: NudgeKind.winddown,
          id: nudgeId(NudgeKind.winddown, o),
          fireAt: t,
          title: winddownCopy(c, o).$1,
          body: winddownCopy(c, o).$2,
          actions: const [
            NudgeAction('got_it', 'Winding down'),
            NudgeAction('not_today', 'Not tonight'),
          ],
          requested: true,
        ),
      );
    }
  }

  // The nap window after a rough night.
  final nap = c.napAt;
  if (nap != null && on(NudgeKind.nap) && future(nap) && !quiet(nap)) {
    out.add(
      NudgeSpec(
        kind: NudgeKind.nap,
        id: nudgeId(NudgeKind.nap, 0),
        fireAt: nap,
        title: 'Nap window',
        body: '20 minutes now beats an hour later. Set an alarm; you’ll still sleep tonight.',
        actions: const [NudgeAction('got_it', 'Got it')],
      ),
    );
  }

  // Morning daylight, quietly.
  final light = c.daylightAt;
  if (light != null &&
      on(NudgeKind.daylight) &&
      future(light) &&
      !quiet(light)) {
    out.add(
      NudgeSpec(
        kind: NudgeKind.daylight,
        id: nudgeId(NudgeKind.daylight, 0),
        fireAt: light,
        title: 'Daylight now',
        body: '10 minutes outside in the next hour sets tonight’s sleepiness on time.',
        actions: const [NudgeAction('got_it', 'Got it')],
      ),
    );
  }

  // Rate a detected workout.
  if (c.rpeWorkout != null && on(NudgeKind.rpe) && !quiet(soon)) {
    out.add(
      NudgeSpec(
        kind: NudgeKind.rpe,
        id: nudgeId(NudgeKind.rpe, 0),
        fireAt: soon,
        title: '${c.rpeWorkout!.$2} detected',
        body: 'How hard did it feel?',
        actions: const [
          NudgeAction('rpe_3', 'Easy'),
          NudgeAction('rpe_5', 'Moderate'),
          NudgeAction('rpe_8', 'Hard'),
        ],
        payload: {'workout': c.rpeWorkout!.$1},
      ),
    );
  }

  // Health: once per day while the illness flag holds, or while two or
  // more body signals are off together.
  if ((c.illness || c.bodyOff >= 2) &&
      !c.healthSentToday &&
      on(NudgeKind.health)) {
    final t = quiet(soon) ? at(0, quietEnds + 30) : soon;
    if (!t.isBefore(soon)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.health,
          id: nudgeId(NudgeKind.health, 0),
          fireAt: t,
          title: c.illness
              ? 'Night heart rate ran high'
              : '${c.bodyOff} body signals are off',
          body: c.illness
              ? 'Rest today? You can pause the plan'
              : 'They often move together before a cold. Rest today?',
          actions: const [
            NudgeAction('pause3', 'Pause 3 days'),
            NudgeAction('fine', 'I’m fine'),
          ],
          requested: true,
        ),
      );
    }
  }

  // Journal: two hours after waking, while yesterday's check-in is open.
  if (c.journalPending &&
      on(NudgeKind.journal) &&
      !slowed(NudgeKind.journal, 0)) {
    final t = at(0, c.wake + 120);
    if (future(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.journal,
          id: nudgeId(NudgeKind.journal, 0),
          fireAt: t,
          title: 'Yesterday, quickly?',
          body: 'A few taps so Tempo can see what moves your recovery',
          actions: const [NudgeAction('open', 'Check in', foreground: true)],
        ),
      );
    }
  }

  // Weekly look-back, Sunday 18:00 (opt-in).
  if (on(NudgeKind.weekly)) {
    for (final o in [0, 1]) {
      final t = at(o, 18 * 60);
      if (t.weekday != DateTime.sunday || !future(t)) continue;
      out.add(
        NudgeSpec(
          kind: NudgeKind.weekly,
          id: nudgeId(NudgeKind.weekly, o),
          fireAt: t,
          title: 'Your week with Tempo',
          body: 'Next week’s plan is ready',
          actions: const [NudgeAction('open', 'Open', foreground: true)],
        ),
      );
    }
  }

  // A win: morning facts after waking, the rest in the evening.
  final w = c.win;
  if (w != null && on(NudgeKind.win)) {
    final morning =
        w.kind == WinKind.recoveryBest || w.kind == WinKind.calibrated;
    var t = at(0, morning ? c.wake + 90 : 19 * 60 + 30);
    if (!future(t)) t = soon;
    if (!quiet(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.win,
          id: nudgeId(NudgeKind.win, 0),
          fireAt: t,
          title: w.title,
          body: w.body,
          actions: const [
            NudgeAction('open', 'See it', foreground: true),
            NudgeAction('share', 'Share', foreground: true),
          ],
          payload: {'win': w.kind.name},
        ),
      );
    }
  }

  // Week goal, mid-week at lunch.
  final wg = c.weekGoal;
  if (wg != null &&
      on(NudgeKind.weekGoal) &&
      c.now.weekday == c.weekGoalDay &&
      !slowed(NudgeKind.weekGoal, 0)) {
    final t = at(0, 12 * 60 + 30);
    if (future(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.weekGoal,
          id: nudgeId(NudgeKind.weekGoal, 0),
          fireAt: t,
          title: wg.$1,
          body: wg.$2,
          actions: const [
            NudgeAction('open', 'See the week', foreground: true),
          ],
        ),
      );
    }
  }

  // An insight, quietly, early afternoon.
  final ins = c.insight;
  if (ins != null && on(NudgeKind.insight)) {
    final t = at(0, 13 * 60 + 15);
    if (future(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.insight,
          id: nudgeId(NudgeKind.insight, 0),
          fireAt: t,
          title: ins.$1,
          body: ins.$2,
          actions: const [NudgeAction('open', 'Show me', foreground: true)],
        ),
      );
    }
  }

  // Come back, an hour after waking.
  final cb = c.comeback;
  if (cb != null && on(NudgeKind.comeback)) {
    var t = at(0, c.wake + 60);
    if (!future(t)) t = soon;
    if (!quiet(t)) {
      out.add(
        NudgeSpec(
          kind: NudgeKind.comeback,
          id: nudgeId(NudgeKind.comeback, 0),
          fireAt: t,
          title: cb.$1,
          body: cb.$2,
          actions: const [NudgeAction('open', 'Open', foreground: true)],
        ),
      );
    }
  }

  return _budget(c, out, quiet);
}

const _priority = [
  NudgeKind.health,
  NudgeKind.session,
  NudgeKind.missed,
  NudgeKind.rpe,
  NudgeKind.winddown,
  NudgeKind.nap,
  NudgeKind.win,
  NudgeKind.comeback,
  NudgeKind.weekGoal,
  NudgeKind.lever,
  NudgeKind.brief,
  NudgeKind.daylight,
  NudgeKind.insight,
  NudgeKind.journal,
  NudgeKind.weekly,
];

/// Applies quiet hours, the live-session hold, the proactive cap, the
/// daily and weekly totals and 90-minute spacing between interruptions.
/// Higher-priority kinds win.
List<NudgeSpec> _budget(
  NudgeContext c,
  List<NudgeSpec> all,
  bool Function(DateTime) quiet,
) {
  final sorted = [...all]
    ..sort(
      (a, b) => _priority.indexOf(a.kind).compareTo(_priority.indexOf(b.kind)),
    );
  final kept = <NudgeSpec>[];
  var weekLeft = maxPerWeek - c.sentLast7;
  for (final n in sorted) {
    final quietOk =
        n.kind == NudgeKind.brief ||
        n.kind == NudgeKind.winddown ||
        !quiet(n.fireAt);
    if (!quietOk) continue;
    if (c.live && n.fireAt.difference(c.now).inMinutes < 120) continue;
    final day = DateTime(n.fireAt.year, n.fireAt.month, n.fireAt.day);
    final same = kept.where(
      (k) =>
          k.fireAt.year == day.year &&
          k.fireAt.month == day.month &&
          k.fireAt.day == day.day,
    );
    if (same.length >= maxPerDay) continue;
    if (proactiveKinds.contains(n.kind) && !n.requested) {
      final used = same
          .where((k) => proactiveKinds.contains(k.kind) && !k.requested)
          .length;
      if (used >= c.cap) continue;
      if (weekLeft <= 0) continue;
    }
    if (n.level == NudgeLevel.active) {
      final clash = same.any(
        (k) =>
            k.level == NudgeLevel.active &&
            k.fireAt.difference(n.fireAt).inMinutes.abs() < spacingMinutes,
      );
      if (clash) continue;
    }
    if (!n.requested && n.kind != NudgeKind.brief) weekLeft--;
    kept.add(n);
  }
  kept.sort((a, b) => a.fireAt.compareTo(b.fireAt));
  return kept;
}

/// Consecutive ignored notifications per kind from a log of posted ones
/// and responses: (kind, fireAt, responded) newest first.
Map<NudgeKind, int> ignoreStreaks(
  List<(NudgeKind, DateTime, bool)> postedNewestFirst,
) {
  final out = <NudgeKind, int>{};
  final closed = <NudgeKind>{};
  for (final (k, _, responded) in postedNewestFirst) {
    if (closed.contains(k)) continue;
    if (responded) {
      closed.add(k);
      out.putIfAbsent(k, () => 0);
    } else {
      out[k] = (out[k] ?? 0) + 1;
    }
  }
  return out;
}

// ---- C5: learning when to nudge ---------------------------------------------

const nudgeAlgoLearned = 'nudge-2';

/// Days of log needed before timing is learned.
const learnAfterDays = 28;

/// Allowed choices: minutes before the slot for the session reminder, and
/// minute of day for the focus nudge. Brief and wind-down never move.
const sessionLeads = [15, 30, 45];
const leverMinutes = [13 * 60, 15 * 60, 17 * 60];

/// One past choice and how it went: 1 = a button within 2 h, 0.5 = a tap
/// only, 0 = ignored.
typedef SlotOutcome = ({
  NudgeKind kind,
  int choice,
  bool weekend,
  double reward,
});

/// Thompson sampling per (kind × choice × weekday/weekend) with a Beta(2,2)
/// prior. 15 % of picks explore at random so the model keeps learning.
final class SlotModel {
  SlotModel(this._ab);
  final Map<String, (double, double)> _ab;

  static String _key(NudgeKind k, int choice, bool weekend) =>
      '${k.name}|$choice|${weekend ? 'we' : 'wd'}';

  static SlotModel fromOutcomes(Iterable<SlotOutcome> outcomes) {
    final ab = <String, (double, double)>{};
    for (final o in outcomes) {
      final k = _key(o.kind, o.choice, o.weekend);
      final (a, b) = ab[k] ?? (2.0, 2.0);
      ab[k] = (a + o.reward, b + 1 - o.reward);
    }
    return SlotModel(ab);
  }

  /// Posterior mean for a choice (for display and tests).
  double mean(NudgeKind k, int choice, {bool weekend = false}) {
    final (a, b) = _ab[_key(k, choice, weekend)] ?? (2.0, 2.0);
    return a / (a + b);
  }

  int pick(
    NudgeKind k,
    List<int> choices, {
    required bool weekend,
    required Random rng,
    double explore = .15,
  }) {
    if (rng.nextDouble() < explore) return choices[rng.nextInt(choices.length)];
    var best = choices.first;
    var bestDraw = -1.0;
    for (final ch in choices) {
      final (a, b) = _ab[_key(k, ch, weekend)] ?? (2.0, 2.0);
      final d = _beta(a, b, rng);
      if (d > bestDraw) {
        bestDraw = d;
        best = ch;
      }
    }
    return best;
  }
}

/// Beta(a, b) draw from two gamma draws.
double _beta(double a, double b, Random r) {
  final x = _gamma(a, r), y = _gamma(b, r);
  return x / (x + y);
}

/// Marsaglia–Tsang gamma sampler (shape ≥ 1; smaller shapes are boosted).
double _gamma(double shape, Random r) {
  if (shape < 1) {
    return _gamma(shape + 1, r) * pow(r.nextDouble(), 1 / shape).toDouble();
  }
  final d = shape - 1 / 3, c = 1 / sqrt(9 * d);
  while (true) {
    double x, v;
    do {
      // Box–Muller normal.
      final u1 = r.nextDouble(), u2 = r.nextDouble();
      x = sqrt(-2 * log(u1 == 0 ? 1e-12 : u1)) * cos(2 * pi * u2);
      v = 1 + c * x;
    } while (v <= 0);
    v = v * v * v;
    final u = r.nextDouble();
    if (u < 1 - .0331 * x * x * x * x) return d * v;
    if (log(u) < .5 * x * x + d * (1 - v + log(v))) return d * v;
  }
}

// ---- Does a reminder change anything? (V7) ----------------------------------

/// One posted reminder and whether what it asked for happened: in bed by
/// the bedtime it was for (wind-down), a workout that day after it
/// (session).
typedef NudgeTrial = ({NudgeKind kind, bool followed});

/// Reminders of a kind in the window before it is judged, and the share
/// followed below which it is paused. Ignoring a reminder already slows
/// and then pauses it ([ignoreSlow], [ignorePause]); this is the other half:
/// a reminder that is seen but changes nothing is noise too. Owner, Oct
/// 2026: 28 wind-downs posted for a 23:04 bedtime, in bed by then twice.
const effectMinTrials = 10, effectMinRate = .2;

/// Kinds whose effect can be seen in the data.
const measuredKinds = {NudgeKind.winddown, NudgeKind.session};

/// Posted and followed counts per kind.
Map<NudgeKind, ({int n, int followed})> followCounts(List<NudgeTrial> ts) {
  final out = <NudgeKind, ({int n, int followed})>{};
  for (final t in ts) {
    final c = out[t.kind] ?? (n: 0, followed: 0);
    out[t.kind] = (n: c.n + 1, followed: c.followed + (t.followed ? 1 : 0));
  }
  return out;
}

/// Measured kinds posted [effectMinTrials]+ times and followed less than
/// [effectMinRate] of the time.
Set<NudgeKind> notWorking(Map<NudgeKind, ({int n, int followed})> counts) => {
  for (final e in counts.entries)
    if (measuredKinds.contains(e.key) &&
        e.value.n >= effectMinTrials &&
        e.value.followed < effectMinRate * e.value.n)
      e.key,
};
