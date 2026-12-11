import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/coach_service.dart' show CoachService;
import '../core/format.dart';
import '../core/session_story.dart';
import '../core/share_card.dart';
import '../core/route_tracker.dart' show DistanceSource, RoutePoint;
import '../design/beating_heart.dart';
import '../design/air.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/meter.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/live_session.dart';
import '../state/providers.dart';
import 'activity_detail.dart' show effectProvider, EffectQuery;
import 'coach_replies.dart' show CoachLabel;
import 'everyday_cards.dart' show RecoveryHrCard;
import 'strength_log.dart';

/// The summary's line on how a guided session's work blocks landed. A
/// session with no warm-up, work and cool-down (one steady block, such as
/// an easy walk) has no work blocks to judge: it used to call
/// `take(length - 2)` with a negative count and grey out the summary.
@visibleForTesting
/// Whether a guided session's work blocks landed in their zone (80 % of
/// the planned minutes), or null when there were none to judge.
bool? blocksLanded(LiveState s) {
  final p = s.plan;
  if (p == null || p.segments.length < 3) return null;
  final work = [
    for (final g in p.segments.sublist(1, p.segments.length - 1))
      if (g.zone >= 3) g,
  ];
  if (work.isEmpty) return null;
  final z = work.first.zone;
  final hard = z - 1 < s.zoneSeconds.length ? s.zoneSeconds[z - 1] / 60 : 0.0;
  return hard >= work.fold(0, (a, g) => a + g.minutes) * .8;
}

/// Tomorrow's planned session, for the summary's Next card.
final tomorrowPlanProvider = FutureProvider<sc.Session?>((ref) async {
  final db = ref.watch(dbProvider);
  final n = DateTime.now();
  final row = await db.planDay(DateTime(n.year, n.month, n.day + 1));
  if (row == null) return null;
  return sc.Session.fromJson(jsonDecode(row.session) as Map<String, dynamic>);
});

String landedLine(LiveState s) {
  final p = s.plan;
  if (p == null || p.segments.length < 3) return 'Session complete.';
  final work = [
    for (final g in p.segments.sublist(1, p.segments.length - 1))
      if (g.zone >= 3) g,
  ];
  if (work.isEmpty) return 'Session complete.';
  final z = work.first.zone;
  final hard = z - 1 < s.zoneSeconds.length ? s.zoneSeconds[z - 1] / 60 : 0.0;
  final planned = work.fold(0, (a, g) => a + g.minutes);
  return hard >= planned * .8
      ? 'The work blocks landed in Z$z.'
      : 'About ${hard.round()} of $planned planned minutes landed in Z$z.';
}

/// The first moment of a workout, before its session exists (the
/// database, the location prompt): full screen, so it's clear it started.
class _Starting extends StatelessWidget {
  const _Starting({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      key: const ValueKey('live-starting'),
      backgroundColor: c.bg,
      body: Stack(
        children: [
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AirSky(height: 520),
          ),
          Positioned(
            left: 16,
            top: top + 12,
            child: GlassIconButton(
              TempoIcons.down,
              label: 'Minimise',
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      strokeCap: StrokeCap.round,
                      color: c.text1,
                      backgroundColor: c.trackOff,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Starting', style: TempoType.titleL.c(c.text1)),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TempoType.body.c(c.text2),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reads at arm's length: 132 px HR, 72 px controls.
class LiveWorkoutScreen extends ConsumerWidget {
  const LiveWorkoutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(liveSessionProvider);
    final starting = ref.watch(liveStartingProvider);
    final c = context.c;
    if (s == null && starting != null) return _Starting(title: starting);
    if (s == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return Scaffold(backgroundColor: c.bg);
    }
    if (s.phase == LivePhase.ended) return _Summary(s: s);
    // Tempo Air: the session runs over the sky, tinted by the zone.
    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AirSky(
              height: 520,
              tint: s.zone == 0 ? null : context.s.zoneColor(s.zone),
            ),
          ),
          _Live(s: s),
        ],
      ),
    );
  }
}

class _Classic extends ConsumerWidget {
  const _Classic({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, sc0 = context.s;
    final n = ref.read(liveSessionProvider.notifier);
    final top = MediaQuery.of(context).padding.top;
    final z = s.zone;
    final zc = z == 0 ? c.trackOff : sc0.zoneColor(z);
    final paused = s.phase == LivePhase.paused;
    final connecting = s.phase == LivePhase.connecting;
    final failed = s.phase == LivePhase.failed;
    final (seg, left) = s.segment;
    final plan = s.plan;
    String pill;
    var inTarget = false;
    if (connecting) {
      pill = 'Connecting to band…';
    } else if (s.timerOnly) {
      pill = 'Timing · HR from Health later';
    } else if (s.signalLost) {
      pill = 'Signal lost — timer keeps running';
    } else if (z == 0) {
      pill = 'Below Z1 · warming up';
    } else if (s.guided && seg < plan!.segments.length) {
      final want = plan.segments[seg].zone;
      final r = sc.zoneRange(want, s.hrMax, hrRest: s.zoneRest);
      inTarget = z == want;
      pill = z == want
          ? 'In target · Z$want ${r.lo}–${r.hi}'
          : z < want
          ? 'Push a little · Z$want ${r.lo}–${r.hi}'
          : 'Ease off · Z$want ${r.lo}–${r.hi}';
    } else {
      // Open session: no target to be in, so say where the next zone starts.
      final r = sc.zoneRange(z, s.hrMax, hrRest: s.zoneRest);
      pill = z == 5
          ? 'Z5 · ${r.lo}+ bpm'
          : 'Z$z ${r.lo}–${r.hi} · Z${z + 1} at ${r.hi + 1}';
    }

    return Column(
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(10, top + 12, 10, 0),
          height: top + 56,
          child: Row(
            children: [
              GlassIconButton(
                TempoIcons.down,
                label: 'Minimise',
                size: 40,
                onTap: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TempoType.label.c(c.text1),
                    ),
                    Text(
                      s.gps == GpsState.on && s.distanceM != null
                          ? '${mmss(s.elapsed)} · ${distanceText(s.distanceM!, metric: s.metric)} ${s.metric ? 'km' : 'mi'}'
                          : '${mmss(s.elapsed)} elapsed',
                      style: TempoType.caption.c(c.text3).tnum,
                    ),
                  ],
                ),
              ),
              _BandStatus(s: s),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              AnimatedOpacity(
                duration: TempoMotion.base,
                opacity: paused ? .35 : 1,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  children: [
                    if (failed)
                      StatusBanner(
                        icon: TempoIcons.alert,
                        title: 'Couldn’t reach the band',
                        body: 'Keep it close and make sure no other app is connected.',
                        action: 'Retry',
                        onAction: () => n.start(plan: s.plan, sport: s.sport),
                      )
                    else
                      Container(
                        clipBehavior: Clip.antiAlias,
                        // Tempo Air: frosted over the sky behind the session.
                        decoration: BoxDecoration(
                          color: c.surface1.withValues(alpha: .62),
                          borderRadius: BorderRadius.circular(TempoRadii.xl),
                          border: Border.all(color: c.line),
                        ),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                20,
                                16,
                                20,
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (z > 0)
                                        Container(
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                          ),
                                          height: 32,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: zc,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            'Z$z',
                                            style: TextStyle(
                                              fontFamily: TempoType.family,
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                              color: sc0.onZone(z),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 10),
                                      Text(
                                        z == 0
                                            ? (connecting ? 'Starting' : 'Easy')
                                            : sc.zoneNames[z - 1],
                                        style: TempoType.titleM.c(c.text1),
                                      ),
                                    ],
                                  ),
                                  if (!s.timerOnly) ...[
                                    const SizedBox(height: 10),
                                    BeatingHeart(
                                      bpm: s.bpm,
                                      color: sc0.recLow,
                                      active:
                                          s.phase == LivePhase.live &&
                                          !s.signalLost,
                                    ),
                                  ],
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        s.bpm?.toString() ?? '—',
                                        textScaler: TextScaler.noScaling,
                                        style: TextStyle(
                                          fontFamily: TempoType.family,
                                          fontSize: 132,
                                          height: 128 / 132,
                                          fontWeight: FontWeight.w300,
                                          letterSpacing: -6.6,
                                          color: c.text1,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'bpm',
                                        style: TempoType.titleM.c(c.text3),
                                      ),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.surface2,
                                      borderRadius: BorderRadius.circular(
                                        TempoRadii.pill,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (inTarget) ...[
                                          TempoIcon(
                                            TempoIcons.check,
                                            size: 16,
                                            color: c.text1,
                                            stroke: 2.5,
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        Text(
                                          pill,
                                          style: TempoType.label
                                              .copyWith(
                                                fontSize: 15,
                                                color: c.text1,
                                              )
                                              .tnum,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (s.onFoot && !failed && !connecting) ...[
                      const SizedBox(height: 16),
                      _RouteCard(s: s),
                    ],
                    const SizedBox(height: 16),
                    if (s.guided && seg < plan!.segments.length)
                      TempoCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    _segLabel(plan, seg),
                                    style: TempoType.titleM.c(c.text1),
                                  ),
                                ),
                                Text(
                                  mmss(Duration(seconds: left)),
                                  style: TempoType.scoreS.c(c.text1),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            IntervalBars(
                              segments: [
                                for (final g in plan.segments)
                                  (g.minutes, g.zone),
                              ],
                              height: 40,
                              base: 10,
                              step: 7,
                              doneMinutes: s.elapsed.inSeconds / 60,
                              playhead:
                                  s.elapsed.inSeconds / (plan.minutes * 60),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _next(plan, seg),
                              style: TempoType.bodyS.c(c.text2),
                            ),
                          ],
                        ),
                      )
                    else if (!s.timerOnly)
                      _ZoneSplit(s: s),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _Tile(
                            label: 'Session strain',
                            value: '+${n1(s.sessionStrain)}',
                            color: sc0.strain[1],
                            fill: s.sessionStrain,
                            max: plan == null
                                ? 10
                                : (plan.strainHi - s.dayStrainBefore).clamp(
                                        4,
                                        21,
                                      ) *
                                      1.4,
                            lo: plan == null
                                ? null
                                : (plan.strainLo - s.dayStrainBefore).clamp(
                                    0,
                                    21,
                                  ),
                            hi: plan == null
                                ? null
                                : (plan.strainHi - s.dayStrainBefore).clamp(
                                    1,
                                    21,
                                  ),
                            caption: plan == null
                                ? _rateNote(s)
                                : 'target +${(plan.strainLo - s.dayStrainBefore).clamp(0, 21).round()} to +${(plan.strainHi - s.dayStrainBefore).clamp(1, 21).round()}',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Tile(
                            label: 'Day strain',
                            value: n1(s.dayStrain),
                            fill: s.dayStrain,
                            max: 21,
                            lo: s.target?.cap == true ? null : s.target?.lo,
                            hi: s.target?.hi,
                            caption: s.target == null
                                ? ''
                                : s.target!.cap
                                ? 'cap ${s.target!.hi.round()}'
                                : 'target ${s.target!.lo.round()}–${s.target!.hi.round()}',
                            note: _dayNote(s),
                            shaded: true,
                          ),
                        ),
                      ],
                    ),
                    if (!s.timerOnly && !failed && !connecting) ...[
                      const SizedBox(height: 16),
                      _HeartCard(s: s),
                    ],
                  ],
                ),
              ),
              if (paused)
                Positioned(
                  left: 20,
                  right: 20,
                  top: 280,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: c.surface3,
                      borderRadius: BorderRadius.circular(TempoRadii.lg),
                      boxShadow: c.shadowFloat,
                    ),
                    child: Column(
                      children: [
                        Text(
                          'Paused · ${mmss(s.elapsed)}',
                          style: TempoType.titleM.c(c.text1).tnum,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Strain and the interval clock are on hold.',
                          style: TempoType.bodyS.c(c.text2),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Controls(s: s),
      ],
    );
  }

  static String _segLabel(sc.Session p, int i) {
    final seg = p.segments[i];
    if (p.segments.length == 1) return seg.zone >= 3 ? 'Main set' : 'Steady';
    if (i == 0) return 'Warm-up';
    if (i == p.segments.length - 1) return 'Cool-down';
    final work = [
      for (var k = 1; k < p.segments.length - 1; k++)
        if (p.segments[k].zone >= 3) k,
    ];
    if (seg.zone >= 3 && work.length > 1) {
      return 'Rep ${work.indexOf(i) + 1} of ${work.length}';
    }
    return seg.zone >= 3 ? 'Main set' : 'Recover';
  }

  static String _next(sc.Session p, int i) {
    if (i + 1 >= p.segments.length) return 'Last block — finish easy.';
    final n = p.segments[i + 1];
    return 'Next · ${n.minutes}′ ${n.zone >= 3 ? 'hard' : 'easy'} in Z${n.zone}. Tempo will buzz the band 5 s before.';
  }

  /// Open session: what the last five minutes add.
  static String _rateNote(LiveState s) {
    final r = s.strainRate;
    if (r == null) return '';
    final five = r * 5;
    return five < .05 ? 'not adding strain now' : '+${n1(five)} per 5′ now';
  }

  /// Where the day is against its target, and how long at this pace.
  static String? _dayNote(LiveState s) {
    final t = s.target;
    if (t == null || s.timerOnly) return null;
    if (t.cap) {
      if (s.dayStrain >= t.hi) return 'Past today’s cap';
      final m = s.minutesTo(t.hi);
      return m == null ? null : '≈ $m′ to the cap';
    }
    if (s.dayStrain >= t.hi) return 'Above target';
    if (s.dayStrain >= t.lo) return 'In target';
    final m = s.minutesTo(t.lo);
    return m == null ? null : '≈ $m′ more at this pace';
  }
}

/// Band link state: icon plus a dot (green streaming, red lost).
class _BandStatus extends StatelessWidget {
  const _BandStatus({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final connecting = s.phase == LivePhase.connecting;
    final dot = s.timerOnly
        ? null
        : connecting
        ? c.text3
        : s.signalLost
        ? sc0.recLow
        : sc0.recHigh;
    return Semantics(
      label: s.timerOnly
          ? 'Timer only'
          : s.signalLost || connecting
          ? 'Band not streaming'
          : 'Band connected',
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surface2,
              shape: BoxShape.circle,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                TempoIcon(
                  s.timerOnly ? TempoIcons.clock : TempoIcons.band,
                  size: 18,
                  color: c.text2,
                ),
                if (dot != null)
                  Positioned(
                    right: -2,
                    top: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface2, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Time in zones as one bar sized by minutes, plus the gap with no signal.
class _ZoneSplit extends StatelessWidget {
  const _ZoneSplit({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final zs = s.zoneSeconds;
    final gap = s.noSignalSeconds;
    final showGap = gap >= 60;
    int flex(double v) => math.max(1, (v * 10).round());
    final parts = [
      for (var i = 0; i < 5; i++)
        if (zs[i] >= 1) (sc0.zone[i], zs[i]),
      if (gap >= 1) (c.trackOff, gap),
    ];
    Widget col(String label, double sec, {bool on = false}) => Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: on
                ? TempoType.caption
                      .c(c.text1)
                      .copyWith(fontWeight: FontWeight.w600)
                : TempoType.caption.c(c.text3),
          ),
          Text(
            '${(sec / 60).floor()}′',
            style: TempoType.label.c(on ? c.text1 : c.text2).tnum,
          ),
        ],
      ),
    );
    return TempoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 10,
              child: parts.isEmpty
                  ? ColoredBox(color: c.trackOff)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, (color, sec)) in parts.indexed) ...[
                          if (i > 0) const SizedBox(width: 2),
                          Expanded(
                            flex: flex(sec),
                            child: ColoredBox(color: color),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                col('Z${i + 1}', zs[i], on: i == s.zone - 1),
              if (showGap) col('No HR', gap),
            ],
          ),
        ],
      ),
    );
  }
}

/// The share card for a live session that just ended.
TempoShareCard workoutCard(LiveState s) {
  final miles = !s.metric;
  final unit = miles ? 'mi' : 'km';
  final d = s.distanceM;
  final onFoot = s.onFoot && d != null && d >= 50;
  return TempoShareCard(
    kicker: sportName(s.sport),
    title: s.title,
    hero: onFoot ? distanceText(d, metric: !miles) : '+${n1(s.sessionStrain)}',
    heroUnit: onFoot ? unit : 'strain',
    heroLabel: onFoot
        ? '${mmss(s.elapsed)} · strain +${n1(s.sessionStrain)}'
        : mmss(s.elapsed),
    accent: const Color(0xFFFFB066),
    route: s.route,
    zoneMinutes: [for (final z in s.zoneSeconds) (z / 60).round()],
    stats: [
      if (onFoot && s.paceAvg != null)
        ShareStat(
          'Avg pace',
          sc.paceText(s.paceAvg!, miles: miles),
          unit: ' /$unit',
        ),
      if (onFoot && s.elevationGainM != null && s.elevationGainM! >= 1)
        ShareStat(
          'Climb',
          (miles ? s.elevationGainM! * 3.28084 : s.elevationGainM!)
              .round()
              .toString(),
          unit: miles ? ' ft' : ' m',
        ),
      if (s.avgHr != null) ShareStat('Avg HR', '${s.avgHr}', unit: ' bpm'),
      if (s.maxHr != null) ShareStat('Max HR', '${s.maxHr}', unit: ' bpm'),
      if (s.steps != null) ShareStat('Steps', grouped(s.steps!)),
      ShareStat('Day strain', n1(s.dayStrain)),
    ],
  );
}

/// "3.42": metres as km (or miles), two decimals.
String distanceText(double m, {bool metric = true}) =>
    (m / (metric ? 1000 : 1609.344)).toStringAsFixed(2);

/// Walks and runs: distance, pace now and on average, and the last split.
/// Phone GPS once it has a fix, else the band's own distance counter.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final miles = !s.metric;
    final unit = miles ? 'mi' : 'km';
    String pace(double? v) => v == null ? '—' : sc.paceText(v, miles: miles);
    final d = s.distanceM;
    final splits = s.splits;
    final String? note = switch ((d, s.gps)) {
      (null, GpsState.searching) => 'Finding GPS… stay outside for a moment.',
      (null, GpsState.denied) =>
        s.timerOnly
            ? 'Allow location for Tempo in Settings to see distance and pace.'
            : 'Location is off: distance comes from the band’s steps.',
      (null, _) => 'Distance shows once you’ve covered a few metres.',
      _ => null,
    };
    final big = TempoType.scoreS.copyWith(fontSize: 40, height: 1.05);
    final speed = s.paceNow == null
        ? null
        : 3600 / (s.paceNow! * (miles ? 1.609344 : 1));
    final gain = s.elevationGainM;
    final drawn = s.route.whereType<RoutePoint>().length >= 2;
    return TempoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Overline('Route')),
              GpsChip(s: s),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stat(
                  'Distance',
                  d == null ? '—' : distanceText(d, metric: !miles),
                  unit: ' $unit',
                  valueStyle: big,
                ),
              ),
              Expanded(
                child: Stat(
                  'Pace now',
                  pace(s.paceNow),
                  unit: ' /$unit',
                  valueStyle: big,
                ),
              ),
            ],
          ),
          if (drawn) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 132,
              child: CustomPaint(
                painter: RoutePainter(
                  route: s.route,
                  line: sc0.strain[1],
                  start: c.text3,
                  grid: c.line,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Stat('Avg pace', pace(s.paceAvg), unit: ' /$unit'),
              ),
              Expanded(
                child: Stat(
                  splits.isEmpty ? 'This $unit' : 'Last $unit',
                  splits.isEmpty ? '—' : sc.durationText(splits.last),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Stat(
                  'Speed',
                  speed == null ? '—' : speed.toStringAsFixed(1),
                  unit: miles ? ' mph' : ' km/h',
                ),
              ),
              Expanded(
                child: Stat(
                  'Climb',
                  gain == null
                      ? '—'
                      : (miles ? gain * 3.28084 : gain).round().toString(),
                  unit: gain == null ? null : (miles ? ' ft' : ' m'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            note ??
                (s.distanceSource == DistanceSource.gps
                    ? 'Phone GPS · ${splits.length} ${splits.length == 1 ? 'split' : 'splits'} · the route stays on this phone'
                    : 'From the band’s step counter · an estimate'),
            style: TempoType.caption.c(c.text3),
          ),
        ],
      ),
    );
  }
}

/// GPS state in a pill: a dot (green under 10 m accuracy, amber under 20,
/// red past it, grey while searching) and "GPS ±5 m".
class GpsChip extends StatelessWidget {
  const GpsChip({super.key, required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final acc = s.gpsAccuracyM;
    final (Color dot, String text) = switch (s.gps) {
      GpsState.off => (c.text3, 'No GPS'),
      GpsState.denied => (c.text3, 'GPS off'),
      GpsState.searching => (c.text3, 'Finding GPS'),
      GpsState.on => (
        acc == null || acc > 20
            ? sc0.recLow
            : acc > 10
            ? sc0.recMid
            : sc0.recHigh,
        acc == null ? 'GPS' : 'GPS ±${acc.round()} m',
      ),
    };
    return Semantics(
      label: text,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(TempoRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(text, style: TempoType.caption.c(c.text2).tnum),
          ],
        ),
      ),
    );
  }
}

/// The route's shape, north up, scaled to fit: a faint start dot, the line
/// (broken at pauses and jumps) and a solid dot where you are.
class RoutePainter extends CustomPainter {
  RoutePainter({
    required this.route,
    required this.line,
    required this.start,
    required this.grid,
    this.width = 3,
    this.casing,
    this.frame = true,
  });
  final List<RoutePoint?> route;
  final Color line, start, grid;

  /// Line width; [casing] draws a wider halo under it (the live map).
  final double width;
  final Color? casing;

  /// The rounded outline around the box.
  final bool frame;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = route.whereType<RoutePoint>().toList();
    if (pts.length < 2) return;
    var x0 = pts.first.x, x1 = x0, y0 = pts.first.y, y1 = y0;
    for (final p in pts) {
      x0 = math.min(x0, p.x);
      x1 = math.max(x1, p.x);
      y0 = math.min(y0, p.y);
      y1 = math.max(y1, p.y);
    }
    // At least 100 m across, so a few steps don't fill the box.
    final span = math.max(100.0, math.max(x1 - x0, y1 - y0));
    const pad = 10.0;
    final k = math.min(
      (size.width - 2 * pad) / span,
      (size.height - 2 * pad) / span,
    );
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    Offset at(RoutePoint p) => Offset(
      size.width / 2 + (p.x - cx) * k,
      size.height / 2 - (p.y - cy) * k,
    );
    if (frame) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
        Paint()
          ..color = grid
          ..style = PaintingStyle.stroke,
      );
    }
    final path = Path();
    var pen = false;
    for (final p in route) {
      if (p == null) {
        pen = false;
        continue;
      }
      final o = at(p);
      pen ? path.lineTo(o.dx, o.dy) : path.moveTo(o.dx, o.dy);
      pen = true;
    }
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (casing != null) canvas.drawPath(path, stroke(casing!, width * 2));
    canvas.drawPath(path, stroke(line, width));
    final r = width / 3;
    if (casing != null) {
      canvas.drawCircle(at(pts.first), 6 * r, Paint()..color = casing!);
    }
    canvas.drawCircle(at(pts.first), 4 * r, Paint()..color = start);
    final end = at(pts.last);
    canvas.drawCircle(end, 7 * r, Paint()..color = line.withValues(alpha: .3));
    if (casing != null) {
      canvas.drawCircle(end, 4.5 * r + 2, Paint()..color = casing!);
    }
    canvas.drawCircle(end, 4.5 * r, Paint()..color = line);
  }

  @override
  bool shouldRepaint(RoutePainter o) =>
      o.route.length != route.length ||
      !identical(o.route, route) ||
      o.line != line ||
      o.width != width;
}

/// Heart rate over the last 15 minutes on the zone bands, then steps and
/// cadence on foot, or time above Z1 otherwise.
class _HeartCard extends StatelessWidget {
  const _HeartCard({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final window = math.min(s.elapsed.inSeconds, LiveState.traceWindow);
    final onFoot = s.sport == sc.Sport.walking || s.sport == sc.Sport.running;
    final up = s.zoneSeconds.skip(1).fold(0.0, (a, b) => a + b);
    String? bpm(int? v) => v == null ? null : ' bpm';
    return TempoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.trace.length >= 2) ...[
            Overline(
              window >= LiveState.traceWindow
                  ? 'Heart rate · last 15′'
                  : 'Heart rate',
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 72,
              child: CustomPaint(
                painter: _TracePainter(
                  trace: s.trace,
                  now: s.elapsed.inSeconds,
                  window: math.max(window, 60),
                  hrMax: s.hrMax,
                  zoneRest: s.zoneRest,
                  zones: context.s.zone,
                  line: c.text1,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              if (onFoot) ...[
                Expanded(
                  child: Stat(
                    'Steps',
                    s.steps == null ? '—' : grouped(s.steps!),
                  ),
                ),
                Expanded(
                  child: Stat(
                    'Cadence',
                    s.cadence?.toString() ?? '—',
                    unit: s.cadence == null ? null : ' spm',
                  ),
                ),
              ] else
                Expanded(child: Stat('Z2 and up', '${(up / 60).floor()}′')),
              Expanded(
                child: Stat(
                  'Avg HR',
                  s.avgHr?.toString() ?? '—',
                  unit: bpm(s.avgHr),
                ),
              ),
              if (!onFoot)
                Expanded(
                  child: Stat(
                    'Max HR',
                    s.maxHr?.toString() ?? '—',
                    unit: bpm(s.maxHr),
                  ),
                ),
            ],
          ),
          if (onFoot) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Stat(
                    'Max HR',
                    s.maxHr?.toString() ?? '—',
                    unit: bpm(s.maxHr),
                  ),
                ),
                Expanded(child: Stat('Z2 and up', '${(up / 60).floor()}′')),
                Expanded(
                  child: Stat(
                    'Calories',
                    s.kcal == null ? '—' : grouped(s.kcal!),
                    unit: s.kcal == null ? null : ' kcal',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter({
    required this.trace,
    required this.now,
    required this.window,
    required this.hrMax,
    this.zoneRest,
    required this.zones,
    required this.line,
  });
  final List<(int, int)> trace;
  final int now, window, hrMax;
  final double? zoneRest;
  final List<Color> zones;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    var lo = trace.first.$2, hi = lo;
    for (final (_, b) in trace) {
      lo = math.min(lo, b);
      hi = math.max(hi, b);
    }
    var yLo = lo - 8.0, yHi = hi + 8.0;
    if (yHi - yLo < 30) {
      final mid = (yHi + yLo) / 2;
      yLo = mid - 15;
      yHi = mid + 15;
    }
    double y(num b) => size.height * (1 - (b - yLo) / (yHi - yLo));
    double x(int t) => size.width * (1 - (now - t) / window);

    // Zone bands behind the line.
    for (var z = 1; z <= 5; z++) {
      final r = sc.zoneRange(z, hrMax, hrRest: zoneRest);
      final top = math.max(0.0, y(z == 5 ? yHi : r.hi + 1));
      final bottom = math.min(size.height, y(r.lo));
      if (bottom <= top) continue;
      canvas.drawRect(
        Rect.fromLTRB(0, top, size.width, bottom),
        Paint()..color = zones[z - 1].withValues(alpha: .16),
      );
    }

    // Break the line where readings stop for more than 5 s.
    final path = Path();
    int? prev;
    for (final (t, b) in trace) {
      if (t < now - window) continue;
      if (prev == null || t - prev > 5) {
        path.moveTo(x(t), y(b));
      } else {
        path.lineTo(x(t), y(b));
      }
      prev = t;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final (lt, lb) = trace.last;
    canvas.drawCircle(Offset(x(lt), y(lb)), 3.5, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_TracePainter o) =>
      o.trace != trace || o.now != now || o.line != line;
}

/// Fills over 0.9 s while held, then ends. Letting go early shows a hint.
class _HoldToEnd extends StatefulWidget {
  const _HoldToEnd({
    required this.onEnd,
    required this.onConfirm,
    this.label = 'Hold to end',
    this.quiet = false,
  });
  final Future<Object?> Function() onEnd;
  final VoidCallback onConfirm;

  /// What it says at rest.
  final String label;

  /// A grey button (strength, where Set done is the main action).
  final bool quiet;

  @override
  State<_HoldToEnd> createState() => _HoldToEndState();
}

class _HoldToEndState extends State<_HoldToEnd>
    with SingleTickerProviderStateMixin {
  late final _a =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      )..addStatusListener((st) {
        if (st == AnimationStatus.completed) {
          HapticFeedback.heavyImpact();
          widget.onEnd();
        }
      });
  bool _hint = false;
  Timer? _hintTimer;

  void _release() {
    if (_a.isCompleted) return;
    _a.reverse();
    setState(() => _hint = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'End workout',
      onTap: widget.onConfirm,
      child: ExcludeSemantics(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {
            HapticFeedback.selectionClick();
            _a.forward();
          },
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: AnimatedBuilder(
            animation: _a,
            builder: (context, _) => Container(
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: widget.quiet ? c.surface3 : c.text1,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _a.value,
                    child: ColoredBox(color: context.s.recLow),
                  ),
                  Center(
                    child: Text(
                      _a.value > 0 && _a.status == AnimationStatus.forward
                          ? (widget.quiet ? 'Hold…' : 'Keep holding')
                          : _hint
                          ? (widget.quiet ? 'Hold' : 'Hold a second')
                          : widget.label,
                      style: TextStyle(
                        fontFamily: TempoType.family,
                        fontSize: widget.quiet ? 15 : 17,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.075,
                        color: widget.quiet && _a.value == 0
                            ? c.text1
                            : c.textInverse,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.fill,
    required this.max,
    this.lo,
    this.hi,
    required this.caption,
    this.color,
    this.note,
    this.shaded = false,
  });
  final String label, value, caption;
  final String? note;
  final bool shaded;
  final double fill, max;
  final double? lo, hi;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TempoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Overline(label),
          const SizedBox(height: 6),
          Text(value, style: TempoType.scoreS.c(color ?? c.text1)),
          const SizedBox(height: 6),
          TargetStrip(
            value: fill,
            max: max,
            lo: lo,
            hi: hi,
            color: context.s.strain[1],
            height: 12,
            track: 6,
            marker: false,
            shaded: shaded,
          ),
          const SizedBox(height: 6),
          Text(caption, style: TempoType.caption.c(c.text3)),
          // Always a second line, so both tiles in the row match.
          Text(note ?? '', style: TempoType.caption.c(c.text2)),
        ],
      ),
    );
  }
}

class _Summary extends ConsumerStatefulWidget {
  const _Summary({required this.s});
  final LiveState s;
  @override
  ConsumerState<_Summary> createState() => _SummaryState();
}

class _SummaryState extends ConsumerState<_Summary> {
  int? _rpe;
  static const _words = [
    'Very easy',
    'Easy',
    'Easy',
    'Moderate',
    'Moderate',
    'Somewhat hard',
    'Hard',
    'Very hard',
    'Very hard',
    'Max',
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final c = context.c, sc0 = context.s;
    final zm = [
      for (var i = 0; i < 5; i++)
        i < s.zoneSeconds.length ? (s.zoneSeconds[i] / 60).round() : 0,
    ];
    final effect = ref
        .watch(effectProvider(EffectQuery(s.sport?.name, s.sessionStrain)))
        .value;
    final t = s.target;
    final inTarget = t != null && !t.cap && t.contains(s.dayStrain);
    final n = ref.read(liveSessionProvider.notifier);
    return TempoPage(
      heroCount: 2, // Tempo Air: how it went, on the sky
      skyTint: sc0.strain[2],
      children: [
        SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: Overline('Workout saved · ${clockOf(DateTime.now())}'),
              ),
              Transform.translate(
                offset: const Offset(10, 0),
                child: TempoIconButton(
                  TempoIcons.close,
                  label: 'Close',
                  onTap: () {
                    n.close();
                    Navigator.of(context).maybePop();
                  },
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Overline(s.title),
            const SizedBox(height: 6),
            // v3: how it went, in one line, before the numbers.
            Text(
              sessionHeadline(
                guided: s.guided,
                landed: blocksLanded(s),
                dayStrain: s.dayStrain,
                target: t,
              ),
              key: const ValueKey('session-headline'),
              style: TempoType.pageTitle.c(c.text1),
            ),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  if (s.guided) TextSpan(text: '${_landed(s)} '),
                  const TextSpan(text: 'Day strain is now '),
                  TextSpan(
                    text: n1(s.dayStrain),
                    style: TextStyle(color: c.text1),
                  ),
                  TextSpan(
                    text: t == null
                        ? '.'
                        : t.cap
                        ? ' against a cap of ${t.hi.round()}.'
                        : inTarget
                        ? ' — inside today’s ${t.lo.round()}–${t.hi.round()}.'
                        : ' — today’s target is ${t.lo.round()}–${t.hi.round()}.',
                  ),
                ],
              ),
              style: TempoType.body.c(c.text2),
            ),
          ],
        ),
        if (t != null)
          TargetStrip(
            value: s.dayStrain - s.sessionStrain,
            max: 21,
            lo: t.lo,
            hi: t.hi,
            color: sc0.strain[0],
            extra: s.sessionStrain,
            extraColor: sc0.strain[2],
            height: 14,
            marker: false,
            shaded: true,
          ),
        Row(
          children: [
            Expanded(
              child: Stat(
                'Strain',
                '+${n1(s.sessionStrain)}',
                color: sc0.strain[1],
              ),
            ),
            Expanded(child: Stat('Time', mmss(s.elapsed))),
            Expanded(
              child: Stat(
                'Avg / max',
                '${s.avgHr ?? '—'}',
                unit: ' / ${s.maxHr ?? '—'}',
              ),
            ),
          ],
        ),
        if (s.distanceM != null && s.distanceM! >= 50)
          Row(
            children: [
              Expanded(
                child: Stat(
                  'Distance',
                  distanceText(s.distanceM!, metric: s.metric),
                  unit: s.metric ? ' km' : ' mi',
                ),
              ),
              Expanded(
                child: Stat(
                  'Avg pace',
                  s.paceAvg == null
                      ? '—'
                      : sc.paceText(s.paceAvg!, miles: !s.metric),
                  unit: s.paceAvg == null ? null : (s.metric ? ' /km' : ' /mi'),
                ),
              ),
              Expanded(
                child: Stat('Steps', s.steps == null ? '—' : grouped(s.steps!)),
              ),
            ],
          ),
        Column(
          children: [
            SegmentBar(
              height: 12,
              parts: [for (var i = 0; i < 5; i++) (zm[i], sc0.zone[i])],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 5; i++)
                  Text(
                    'Z${i + 1} ${zm[i]}′',
                    style: TempoType.caption.c(c.text2).tnum,
                  ),
              ],
            ),
          ],
        ),
        TempoCard(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'How hard did that feel?',
                style: TempoType.titleM.c(c.text1),
              ),
              const SizedBox(height: 4),
              Text(
                'Coach compares it with the plan: sessions that keep feeling harder or easier shift the next days.',
                style: TempoType.bodyS.c(c.text2),
              ),
              const SizedBox(height: 14),
              Semantics(
                label: 'Rate of perceived exertion',
                child: Row(
                  children: [
                    for (var i = 1; i <= 10; i++) ...[
                      if (i > 1) const SizedBox(width: 4),
                      Expanded(
                        child: Pressable(
                          label: 'RPE $i',
                          selected: _rpe == i,
                          onTap: () {
                            setState(() => _rpe = i);
                            n.rate(i);
                          },
                          child: AnimatedContainer(
                            duration: TempoMotion.fast,
                            height: 48,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _rpe == i ? c.text1 : c.surface2,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$i',
                              style: TempoType.body
                                  .copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: _rpe == i ? c.textInverse : c.text1,
                                  )
                                  .tnum,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Very easy', style: TempoType.caption.c(c.text3)),
                  if (_rpe != null)
                    Text(
                      '$_rpe · ${_words[_rpe! - 1]}',
                      style: TempoType.caption.copyWith(
                        color: c.text1,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  Text('Max', style: TempoType.caption.c(c.text3)),
                ],
              ),
            ],
          ),
        ),
        // 0.10.0: the coach answers the rating.
        if (_rpe != null) _CoachReplyCard(s: s, rpe: _rpe!),
        if (effect != null && effect.n >= 3)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(TempoRadii.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '■',
                    style: TextStyle(fontSize: 10, color: sc0.recMid),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Likely effect on tomorrow: ',
                              style: TextStyle(color: c.text1),
                            ),
                            TextSpan(
                              text:
                                  'sessions like this have moved your next-day recovery by about ${effect.delta >= 0 ? '+' : '−'}${effect.delta.abs().round()} points on average. Hitting your bedtime usually covers it.',
                            ),
                          ],
                        ),
                        style: TempoType.bodyS.c(c.text2),
                      ),
                      const SizedBox(height: 6),
                      TempoBadge('Est. · ${effect.n} sessions', small: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        // v3 (canvas "After the session"): what it did, beyond strain.
        if (s.workoutId != null) RecoveryHrCard(workoutId: s.workoutId!),
        _NextCard(s: s),
        Row(
          children: [
            Expanded(
              child: TempoButton(
                'Share',
                icon: TempoIcons.share,
                kind: ButtonKind.secondary,
                expand: true,
                onTap: () => shareCard(
                  context,
                  workoutCard(s),
                  name: 'workout',
                  text: '${s.title} on Tempo',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TempoButton(
                'Save',
                expand: true,
                onTap: () {
                  n.close();
                  Navigator.of(context).maybePop();
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _landed(LiveState s) => landedLine(s);
}

// ---------------------------------------------------------------------------
// Live layouts (design canvas, 2026-11-03): walks and runs put the route
// first with a sheet of numbers over it, open or guided; strength logs the
// set in place. Other sports keep the [_Classic] card stack.

/// Picks the layout for the sport.
class _Live extends ConsumerWidget {
  const _Live({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = s.phase == LivePhase.failed;
    if (s.sport == sc.Sport.strength && !failed) {
      return StrengthLogScreen(
        plan: s.plan,
        embedded: true,
        header: _StrengthStrip(s: s),
        controls: (primary) => _Controls(s: s, primary: primary),
      );
    }
    if (s.onFoot && !failed) return _OnFoot(s: s);
    return _Classic(s: s);
  }
}

/// Where the heart rate sits against the target or the next zone, and
/// whether it's in the target.
(String, bool) _hrNote(LiveState s) {
  final z = s.zone;
  final (seg, _) = s.segment;
  final plan = s.plan;
  if (s.phase == LivePhase.connecting) return ('Connecting to band…', false);
  if (s.timerOnly) return ('Timing · HR from Health later', false);
  if (s.signalLost) return ('Signal lost — timer keeps running', false);
  if (z == 0) return ('Below Z1 · warming up', false);
  if (s.guided && seg < plan!.segments.length) {
    final want = plan.segments[seg].zone;
    final r = sc.zoneRange(want, s.hrMax, hrRest: s.zoneRest);
    if (z == want) return ('In target · Z$want ${r.lo}–${r.hi}', true);
    return (
      z < want
          ? 'Push a little · Z$want ${r.lo}–${r.hi}'
          : 'Ease off · Z$want ${r.lo}–${r.hi}',
      false,
    );
  }
  final r = sc.zoneRange(z, s.hrMax, hrRest: s.zoneRest);
  return (
    z == 5
        ? 'Z5 · ${r.lo}+ bpm'
        : 'Z$z ${r.lo}–${r.hi} · Z${z + 1} at ${r.hi + 1}',
    false,
  );
}

/// Pause (round) and Hold to end, or for strength a small End next to the
/// [primary] action (Set done).
class _Controls extends ConsumerWidget {
  const _Controls({required this.s, this.primary});
  final LiveState s;
  final Widget? primary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(liveSessionProvider.notifier);
    final paused = s.phase == LivePhase.paused;
    final connecting = s.phase == LivePhase.connecting;
    final failed = s.phase == LivePhase.failed;
    final bottom = MediaQuery.of(context).padding.bottom;
    Future<void> close() async {
      await n.end();
      n.close();
      if (context.mounted) Navigator.of(context).maybePop();
    }

    Future<void> confirm() async {
      final ok = await confirmSheet(
        context,
        title: 'End workout?',
        body: 'Tempo saves the session and asks how hard it felt.',
        action: 'End and save',
      );
      if (ok) await n.end();
    }

    final Widget end = failed || connecting
        ? TempoButton(
            failed ? 'Close' : 'End',
            height: 64,
            radius: 32,
            fontSize: 17,
            expand: true,
            kind: primary == null ? ButtonKind.primary : ButtonKind.secondary,
            onTap: close,
          )
        // Hold to end: one stray tap mid-run can't end it.
        // Screen readers get the confirm sheet instead.
        : _HoldToEnd(
            onEnd: n.end,
            onConfirm: confirm,
            label: primary == null ? 'Hold to end' : 'End',
            quiet: primary != null,
          );
    return Container(
      color: context.c.bg,
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
      child: Row(
        children: [
          _PauseButton(
            paused: paused,
            onTap: connecting || failed ? null : (paused ? n.resume : n.pause),
          ),
          const SizedBox(width: 12),
          if (primary == null)
            Expanded(child: end)
          else ...[
            SizedBox(width: 96, child: end),
            const SizedBox(width: 12),
            Expanded(child: primary!),
          ],
        ],
      ),
    );
  }
}

class _PauseButton extends StatelessWidget {
  const _PauseButton({required this.paused, this.onTap});
  final bool paused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget bar() => Container(
      width: 5,
      height: 18,
      decoration: BoxDecoration(
        color: c.text1,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Opacity(
      opacity: onTap == null ? .4 : 1,
      child: Pressable(
        label: paused ? 'Resume' : 'Pause',
        onTap: onTap,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: c.surface3, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: paused
              ? TempoIcon(TempoIcons.play, size: 24, color: c.text1)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [bar(), const SizedBox(width: 5), bar()],
                ),
        ),
      ),
    );
  }
}

/// A white 44 px circle for buttons floating over the route.
/// Walks and runs: the route fills the top, a sheet with the numbers sits
/// over it (drag it down to see more of the route, which grows with the
/// sheet frame by frame), controls stay pinned.
class _OnFoot extends StatefulWidget {
  const _OnFoot({required this.s});
  final LiveState s;

  @override
  State<_OnFoot> createState() => _OnFootState();
}

class _OnFootState extends State<_OnFoot> {
  /// The sheet's live size, with the resting size it was dragged from, so a
  /// change of layout (a guided session ending) starts from the new rest.
  final _extent = ValueNotifier<(double, double)?>(null);

  @override
  void dispose() {
    _extent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final c = context.c, sc0 = context.s;
    final top = MediaQuery.of(context).padding.top;
    final paused = s.phase == LivePhase.paused;
    final (seg, _) = s.segment;
    final guided = s.guided && seg < s.plan!.segments.length;
    final run = s.sport == sc.Sport.running;
    final sheet = guided ? .72 : .66;
    final drawn = s.route.whereType<RoutePoint>().length >= 2;
    final String? mapNote = drawn
        ? null
        : switch (s.gps) {
            GpsState.searching => 'Finding GPS… stay outside for a moment.',
            GpsState.denied =>
              s.timerOnly
                  ? 'Allow location for Tempo in Settings to see distance and pace.'
                  : 'Location is off: distance comes from the band’s steps.',
            _ => 'Your route draws here once you’ve covered a few metres.',
          };
    final unit = s.metric ? 'km' : 'mi';
    final air = airTheme(dark: c.dark).extension<TempoColors>()!;
    final title = guided
        ? '${s.plan!.title} · ${mmss(s.elapsed)}'
        : '${run ? 'Run' : 'Walk'} · ${mmss(s.elapsed)}';
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              // Where the sheet is right now: the route, the GPS chip and
              // the paused card follow it while it's dragged or snaps back.
              Widget follow(Widget Function(double ext) child) =>
                  ValueListenableBuilder<(double, double)?>(
                    valueListenable: _extent,
                    builder: (context, v, _) =>
                        child(v != null && v.$1 == sheet ? v.$2 : sheet),
                  );
              return NotificationListener<DraggableScrollableNotification>(
                onNotification: (n) {
                  _extent.value = (sheet, n.extent);
                  return false;
                },
                child: Stack(
                  children: [
                    // Tempo Air: the session runs on the sky, warmed by the
                    // zone; what sits on it uses the sky's ink.
                    Positioned.fill(
                      child: AirSky(
                        height: null,
                        fade: false,
                        tint: s.zone == 0
                            ? sc0.strain[2]
                            : sc0.zoneColor(s.zone),
                      ),
                    ),
                    follow((ext) {
                      final h = box.maxHeight * (1 - ext) - top - 68 - 20;
                      return Theme(
                        data: airTheme(dark: c.dark),
                        child: Positioned(
                          left: 28,
                          right: 28,
                          top: top + 68,
                          height: math.max(40, h),
                          // Fades out as the sheet covers it, not squashed.
                          child: Opacity(
                            opacity: ((h - 40) / 80).clamp(0.0, 1.0),
                            child: drawn
                                ? CustomPaint(
                                    painter: RoutePainter(
                                      route: s.route,
                                      line: sc0.strain[2],
                                      start: air.text3,
                                      grid: air.line,
                                      width: 5,
                                      casing: air.surface2,
                                      frame: false,
                                    ),
                                  )
                                : Center(
                                    child: Text(
                                      mapNote!,
                                      textAlign: TextAlign.center,
                                      style: TempoType.bodyS.c(air.text2),
                                    ),
                                  ),
                          ),
                        ),
                      );
                    }),
                    follow(
                      (ext) => Theme(
                        data: airTheme(dark: c.dark),
                        child: Positioned(
                          left: 16,
                          bottom: box.maxHeight * ext + 12,
                          child: GpsChip(s: s),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 16,
                      right: 16,
                      top: top + 12,
                      child: Row(
                        children: [
                          GlassIconButton(
                            TempoIcons.down,
                            label: 'Minimise',
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                          Expanded(
                            child: Center(
                              child: Glass(
                                radius: TempoRadii.pill,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TempoType.label.c(air.text1).tnum,
                                ),
                              ),
                            ),
                          ),
                          Theme(
                            data: airTheme(dark: c.dark),
                            child: Glass(
                              shape: BoxShape.circle,
                              child: _BandStatus(s: s),
                            ),
                          ),
                        ],
                      ),
                    ),
                    DraggableScrollableSheet(
                      initialChildSize: sheet,
                      minChildSize: .45,
                      maxChildSize: .92,
                      snap: true,
                      snapSizes: [sheet],
                      builder: (context, ctl) => Container(
                        decoration: BoxDecoration(
                          color: c.bg,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(TempoRadii.xl),
                          ),
                          boxShadow: c.shadowFloat,
                        ),
                        child: AnimatedOpacity(
                          duration: TempoMotion.base,
                          opacity: paused ? .35 : 1,
                          child: ListView(
                            controller: ctl,
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                            children: [
                              Center(
                                child: Container(
                                  width: 40,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: c.lineStrong,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (guided)
                                ..._guided(context, s, run: run, unit: unit)
                              else if (run)
                                ..._openRun(context, s, unit: unit)
                              else
                                ..._openWalk(context, s, unit: unit),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (paused)
                      follow(
                        (ext) => Positioned(
                          left: 20,
                          right: 20,
                          top: box.maxHeight * (1 - ext) + 40,
                          child: _PausedCard(s: s),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        _Controls(s: s),
      ],
    );
  }

  static List<Widget> _openWalk(
    BuildContext context,
    LiveState s, {
    required String unit,
  }) {
    final d = s.distanceM;
    return [
      _BigPair(
        ('Time', mmss(s.elapsed), null),
        (
          'Distance',
          d == null ? '—' : distanceText(d, metric: s.metric),
          ' $unit',
        ),
      ),
      const SizedBox(height: 14),
      TempoCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _HrLine(s: s),
            if (!s.timerOnly && s.trace.length >= 2) ...[
              const SizedBox(height: 12),
              _MinuteBars(s: s),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      _StrainRow(s: s),
      const SizedBox(height: 14),
      _StatRow([
        ('Steps', s.steps == null ? '—' : grouped(s.steps!), null),
        (
          'Speed',
          _speed(s) ?? '—',
          _speed(s) == null ? null : (s.metric ? ' km/h' : ' mph'),
        ),
        (
          'Last $unit',
          s.splits.isEmpty ? '—' : sc.durationText(s.splits.last),
          null,
        ),
        (
          'Climb',
          _climb(s) ?? '—',
          _climb(s) == null ? null : (s.metric ? ' m' : ' ft'),
        ),
      ]),
    ];
  }

  static List<Widget> _openRun(
    BuildContext context,
    LiveState s, {
    required String unit,
  }) {
    final d = s.distanceM;
    String pace(double? v) =>
        v == null ? '—' : sc.paceText(v, miles: !s.metric);
    return [
      _BigPair(
        ('Pace now', pace(s.paceNow), ' /$unit'),
        (
          'Distance',
          d == null ? '—' : distanceText(d, metric: s.metric),
          ' $unit',
        ),
      ),
      const SizedBox(height: 12),
      TempoCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: _HrLine(
          s: s,
          trailing: s.cadence == null ? null : '${s.cadence} spm',
        ),
      ),
      if (d != null) ...[
        const SizedBox(height: 8),
        _SplitCard(s: s, unit: unit),
      ],
      const SizedBox(height: 8),
      _StrainRow(s: s),
      const SizedBox(height: 14),
      _StatRow([
        ('Time', mmss(s.elapsed), null),
        ('Avg pace', pace(s.paceAvg), null),
        ('Avg HR', s.avgHr?.toString() ?? '—', null),
        (
          'Climb',
          _climb(s) ?? '—',
          _climb(s) == null ? null : (s.metric ? ' m' : ' ft'),
        ),
      ]),
    ];
  }

  static List<Widget> _guided(
    BuildContext context,
    LiveState s, {
    required bool run,
    required String unit,
  }) {
    final c = context.c;
    final plan = s.plan!;
    final (seg, _) = s.segment;
    final leftAll = math.max(0, plan.minutes * 60 - s.elapsed.inSeconds);
    final d = s.distanceM;
    String label(int i) {
      final l = _Classic._segLabel(plan, i);
      return run ? l : l.replaceFirst('Rep', 'Brisk');
    }

    final next = seg + 1 < plan.segments.length ? plan.segments[seg + 1] : null;
    return [
      _RepCard(s: s, run: run, label: label(seg)),
      const SizedBox(height: 14),
      IntervalBars(
        segments: [for (final g in plan.segments) (g.minutes, g.zone)],
        height: 34,
        base: 10,
        step: 6,
        doneMinutes: s.elapsed.inSeconds / 60,
        playhead: s.elapsed.inSeconds / (plan.minutes * 60),
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Text('Warm-up', style: TempoType.caption.c(c.text3)),
          const Spacer(),
          Text(
            'Cool-down · ~${(leftAll / 60).ceil()}′ left',
            style: TempoType.caption.c(c.text3).tnum,
          ),
        ],
      ),
      const SizedBox(height: 12),
      TempoCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            _ZoneChip(zone: next?.zone ?? 1, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Next', style: TempoType.caption.c(c.text3)),
                  Text(
                    next == null
                        ? 'Last block — finish easy'
                        : '${next.minutes}′ ${next.zone >= 3 ? 'hard' : 'easy'}',
                    style: TempoType.titleM.c(c.text1),
                  ),
                ],
              ),
            ),
            if (seg + 2 < plan.segments.length)
              Text(
                'then\n${label(seg + 2).toLowerCase()}',
                textAlign: TextAlign.right,
                style: TempoType.caption.c(c.text3),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _StatRow([
        (
          'Distance',
          d == null ? '—' : distanceText(d, metric: s.metric),
          ' $unit',
        ),
        ('Avg HR', s.avgHr?.toString() ?? '—', null),
        ('Day strain', n1(s.dayStrain), null),
        ('Session', '+${n1(s.sessionStrain)}', null),
      ]),
    ];
  }

  static String? _speed(LiveState s) => s.paceNow == null
      ? null
      : (3600 / (s.paceNow! * (s.metric ? 1 : 1.609344))).toStringAsFixed(1);

  static String? _climb(LiveState s) {
    final g = s.elevationGainM;
    return g == null ? null : (s.metric ? g : g * 3.28084).round().toString();
  }
}

class _PausedCard extends StatelessWidget {
  const _PausedCard({required this.s});
  final LiveState s;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface3,
        borderRadius: BorderRadius.circular(TempoRadii.lg),
        boxShadow: c.shadowFloat,
      ),
      child: Column(
        children: [
          Text(
            'Paused · ${mmss(s.elapsed)}',
            style: TempoType.titleM.c(c.text1).tnum,
          ),
          const SizedBox(height: 4),
          Text(
            'Strain and the interval clock are on hold.',
            style: TempoType.bodyS.c(c.text2),
          ),
        ],
      ),
    );
  }
}

/// Two big numbers side by side.
class _BigPair extends StatelessWidget {
  const _BigPair(this.a, this.b);
  final (String, String, String?) a, b;
  @override
  Widget build(BuildContext context) {
    final big = TempoType.scoreL.copyWith(fontSize: 52, height: 1.05);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (l, v, u) in [a, b])
          Expanded(
            child: Stat(l, v, unit: u, valueStyle: big),
          ),
      ],
    );
  }
}

/// A row of small numbers.
class _StatRow extends StatelessWidget {
  const _StatRow(this.items);
  final List<(String, String, String?)> items;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (l, v, u) in items)
          Expanded(
            child: Stat(
              l,
              v,
              unit: u,
              valueStyle: TempoType.titleM.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    ),
  );
}

class _ZoneChip extends StatelessWidget {
  const _ZoneChip({required this.zone, this.size});
  final int zone;

  /// A square of this size; null = a small pill.
  final double? size;
  @override
  Widget build(BuildContext context) {
    final sc0 = context.s;
    final z = zone.clamp(1, 5);
    return Container(
      width: size,
      height: size ?? 24,
      padding: size == null ? const EdgeInsets.symmetric(horizontal: 8) : null,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: sc0.zoneColor(z),
        borderRadius: BorderRadius.circular(size == null ? 7 : 12),
      ),
      child: Text(
        'Z$z',
        style: TempoType.label.copyWith(
          fontWeight: FontWeight.w700,
          color: sc0.onZone(z),
        ),
      ),
    );
  }
}

/// Heart, bpm, zone chip and where it sits; [trailing] on the right.
class _HrLine extends StatelessWidget {
  const _HrLine({required this.s, this.trailing});
  final LiveState s;
  final String? trailing;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final (note, _) = _hrNote(s);
    if (s.timerOnly || s.bpm == null) {
      return Row(
        children: [
          TempoIcon(TempoIcons.heart, size: 16, color: c.text3),
          const SizedBox(width: 10),
          Expanded(child: Text(note, style: TempoType.body.c(c.text2))),
        ],
      );
    }
    return Row(
      children: [
        BeatingHeart(
          bpm: s.bpm,
          color: sc0.recLow,
          size: 16,
          active: s.phase == LivePhase.live && !s.signalLost,
        ),
        const SizedBox(width: 8),
        Text('${s.bpm}', style: TempoType.scoreS.c(c.text1)),
        const SizedBox(width: 8),
        if (s.zone > 0) ...[_ZoneChip(zone: s.zone), const SizedBox(width: 8)],
        Expanded(
          child: Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TempoType.caption.c(c.text2).tnum,
          ),
        ),
        if (trailing != null)
          Text(trailing!, style: TempoType.caption.c(c.text2).tnum),
      ],
    );
  }
}

/// Heart rate as one bar a minute over the last 15′, coloured by zone.
class _MinuteBars extends StatelessWidget {
  const _MinuteBars({required this.s});
  final LiveState s;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final sums = <int, (int, int)>{};
    for (final (t, b) in s.trace) {
      final m = t ~/ 60;
      final (sum, n) = sums[m] ?? (0, 0);
      sums[m] = (sum + b, n + 1);
    }
    final keys = sums.keys.toList()..sort();
    final avg = [for (final k in keys) sums[k]!.$1 / sums[k]!.$2];
    if (avg.isEmpty) return const SizedBox.shrink();
    final lo = avg.reduce(math.min) - 8, hi = avg.reduce(math.max) + 4;
    final window = math.min(s.elapsed.inSeconds, LiveState.traceWindow);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label:
              'Heart rate each minute, ${avg.first.round()} to ${avg.last.round()} bpm',
          child: SizedBox(
            height: 52,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, v) in avg.indexed) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(
                    child: FractionallySizedBox(
                      heightFactor: ((v - lo) / (hi - lo)).clamp(.12, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: sc0.zoneColor(
                            math.max(
                              1,
                              sc.zoneFor(
                                v.round(),
                                s.hrMax,
                                hrRest: s.zoneRest,
                              ),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              window >= LiveState.traceWindow ? '15′ ago' : 'Start',
              style: TempoType.caption.c(c.text3),
            ),
            const Spacer(),
            if (s.avgHr != null)
              Text(
                'avg ${s.avgHr}${s.maxHr == null ? '' : ' · max ${s.maxHr}'}',
                style: TempoType.caption.c(c.text3).tnum,
              ),
            const Spacer(),
            Text('now', style: TempoType.caption.c(c.text3)),
          ],
        ),
      ],
    );
  }
}

/// Today's strain in one slim row: the number, a bar with the target and
/// how far off it is.
class _StrainRow extends StatelessWidget {
  const _StrainRow({required this.s});
  final LiveState s;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final t = s.target;
    final String note;
    var good = false;
    if (t == null || s.timerOnly) {
      note = '+${n1(s.sessionStrain)} now';
    } else if (t.cap) {
      final m = s.minutesTo(t.hi);
      note = s.dayStrain >= t.hi
          ? 'Past the cap'
          : m == null
          ? 'cap ${t.hi.round()}'
          : '≈ $m′ to the cap';
    } else if (s.dayStrain > t.hi) {
      note = 'Above target';
    } else if (s.dayStrain >= t.lo) {
      note = 'In range';
      good = true;
    } else {
      final m = s.minutesTo(t.lo);
      note = m == null
          ? 'target ${t.lo.round()}–${t.hi.round()}'
          : '≈ $m′ to ${t.lo.round()}–${t.hi.round()}';
    }
    return TempoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Text('Strain', style: TempoType.caption.c(c.text3)),
          const SizedBox(width: 10),
          Text(n1(s.dayStrain), style: TempoType.titleM.c(c.text1).tnum),
          const SizedBox(width: 12),
          Expanded(
            child: TargetStrip(
              value: s.dayStrain,
              max: 21,
              lo: t?.cap == true ? null : t?.lo,
              hi: t?.hi,
              color: sc0.strain[2],
              height: 12,
              track: 6,
              marker: false,
              shaded: true,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            note,
            style: good
                ? TempoType.label.c(sc0.recHigh)
                : TempoType.caption.c(c.text2).tnum,
          ),
        ],
      ),
    );
  }
}

/// The km (or mile) you're in and the splits so far, the best one dark.
class _SplitCard extends StatelessWidget {
  const _SplitCard({required this.s, required this.unit});
  final LiveState s;
  final String unit;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final per = s.metric ? 1000.0 : 1609.344;
    final d = s.distanceM!;
    final k = (d / per).floor() + 1;
    final frac = (d % per) / per;
    final splits = s.splits;
    final shown = splits.length > 5
        ? splits.sublist(splits.length - 5)
        : splits;
    final first = splits.length - shown.length;
    final best = splits.isEmpty ? null : splits.reduce(math.min);
    final into = s.metric
        ? '${(d % per).round()} m in'
        : '${((d % per) / per).toStringAsFixed(2)} mi in';
    return TempoCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${unit == 'km' ? 'Km' : 'Mile'} $k',
                style: TempoType.label.c(c.text1),
              ),
              const Spacer(),
              Text(
                s.paceNow == null
                    ? into
                    : '$into · on track for ${sc.paceText(s.paceNow!, miles: !s.metric)}',
                style: TempoType.caption.c(c.text2).tnum,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 8,
              backgroundColor: c.surface2,
              color: sc0.strain[2],
            ),
          ),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (i, v) in shown.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: v == best ? c.text1 : c.surface2,
                        borderRadius: BorderRadius.circular(TempoRadii.sm),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${first + i + 1}',
                            style: TempoType.caption.c(
                              v == best ? c.textInverse : c.text3,
                            ),
                          ),
                          Text(
                            sc.durationText(v),
                            style: TempoType.label
                                .c(v == best ? c.textInverse : c.text1)
                                .tnum,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The block you're in: zone, label, countdown with a bar, and the
/// numbers to hold (pace on a run; steps a minute and speed on a walk).
class _RepCard extends StatelessWidget {
  const _RepCard({required this.s, required this.run, required this.label});
  final LiveState s;
  final bool run;
  final String label;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final plan = s.plan!;
    final (seg, left) = s.segment;
    final g = plan.segments[seg];
    final r = sc.zoneRange(g.zone, s.hrMax, hrRest: s.zoneRest);
    final (note, inTarget) = _hrNote(s);
    final total = g.minutes * 60;
    final unit = s.metric ? 'km' : 'mi';
    final tag = inTarget
        ? 'In target'
        : s.zone == 0 || s.timerOnly || s.signalLost
        ? null
        : s.zone < g.zone
        ? 'Push a little'
        : 'Ease off';
    final speed = _OnFootState._speed(s);
    return TempoCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _ZoneChip(zone: g.zone),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: TempoType.label.c(c.text1))),
              if (tag != null)
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: inTarget ? sc0.tintRecHigh : c.surface2,
                    borderRadius: BorderRadius.circular(TempoRadii.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (inTarget) ...[
                        TempoIcon(
                          TempoIcons.check,
                          size: 14,
                          color: sc0.recHigh,
                          stroke: 2.6,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        tag,
                        style: TempoType.label.c(
                          inTarget ? sc0.recHigh : c.text1,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                mmss(Duration(seconds: left)),
                textScaler: TextScaler.noScaling,
                style: TempoType.hero.c(c.text1),
              ),
              const SizedBox(width: 10),
              Text(
                'left of ${mmss(Duration(seconds: total))}',
                style: TempoType.body.c(c.text2).tnum,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : (1 - left / total).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: c.surface2,
              color: sc0.zoneColor(g.zone),
            ),
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stat(
                  s.timerOnly ? 'Heart rate' : 'HR · aim ${r.lo}–${r.hi}',
                  s.bpm?.toString() ?? '—',
                ),
              ),
              if (run)
                Expanded(
                  child: Stat(
                    'Pace',
                    s.paceNow == null
                        ? '—'
                        : sc.paceText(s.paceNow!, miles: !s.metric),
                    unit: ' /$unit',
                  ),
                )
              else ...[
                Expanded(
                  child: Stat('Steps/min', s.cadence?.toString() ?? '—'),
                ),
                Expanded(
                  child: Stat(
                    'Speed',
                    speed ?? '—',
                    unit: speed == null ? null : (s.metric ? ' km/h' : ' mph'),
                  ),
                ),
              ],
            ],
          ),
          if (!inTarget && tag == null) ...[
            const SizedBox(height: 8),
            Text(note, style: TempoType.caption.c(c.text2)),
          ],
        ],
      ),
    );
  }
}

/// Strength: minimise, then time · heart rate · strain in one pill, then
/// the band.
class _StrengthStrip extends StatelessWidget {
  const _StrengthStrip({required this.s});
  final LiveState s;
  @override
  Widget build(BuildContext context) {
    final c = context.c, sc0 = context.s;
    final top = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, top + 8, 10, 0),
      child: Row(
        children: [
          GlassIconButton(
            TempoIcons.down,
            label: 'Minimise',
            size: 40,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: c.surface1.withValues(alpha: .62),
                borderRadius: BorderRadius.circular(TempoRadii.pill),
                border: Border.all(color: c.line),
              ),
              child: Row(
                children: [
                  Text(mmss(s.elapsed), style: TempoType.label.c(c.text1).tnum),
                  const SizedBox(width: 14),
                  if (s.bpm != null && !s.timerOnly) ...[
                    BeatingHeart(
                      bpm: s.bpm,
                      color: sc0.recLow,
                      size: 14,
                      active: s.phase == LivePhase.live && !s.signalLost,
                    ),
                    const SizedBox(width: 5),
                    Text('${s.bpm}', style: TempoType.label.c(c.text1).tnum),
                  ] else
                    Flexible(
                      child: Text(
                        _hrNote(s).$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TempoType.caption.c(c.text2),
                      ),
                    ),
                  const Spacer(),
                  Text('Strain ', style: TempoType.caption.c(c.text2)),
                  Text(
                    '+${n1(s.sessionStrain)}',
                    style: TempoType.label.c(sc0.strain[3]).tnum,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          _BandStatus(s: s),
        ],
      ),
    );
  }
}

/// After the session: the rest of today, tonight's bedtime and tomorrow.
class _NextCard extends ConsumerWidget {
  const _NextCard({required this.s});
  final LiveState s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = ref.watch(todayProvider).value;
    final tomorrow = ref.watch(tomorrowPlanProvider).value;
    final lines = [
      sessionNext(dayStrain: s.dayStrain, target: s.target),
      if (t != null) 'Lights out by ${clock12(t.bedtimeMinute)} tonight.',
      if (tomorrow != null)
        tomorrow.isRest
            ? 'Tomorrow: rest.'
            : 'Tomorrow: ${tomorrow.title.toLowerCase()}.',
    ];
    return Container(
      key: const ValueKey('session-next'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(TempoRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Next', style: TempoType.caption.c(c.text2)),
          const SizedBox(height: 4),
          Text(lines.join(' '), style: TempoType.bodyS.c(c.text1)),
        ],
      ),
    );
  }
}

/// The coach's effort trend with the session just rated counted (it reads
/// saved ratings, so it updates once the rating is written).
final _effortProvider = FutureProvider.autoDispose<sc.Effort>((ref) {
  ref.watch(dbTickProvider);
  final n = DateTime.now();
  return CoachService(ref.watch(dbProvider))
      .effort(DateTime(n.year, n.month, n.day + 1));
});

/// After the rating: the coach's one-line answer and what it will do.
class _CoachReplyCard extends ConsumerWidget {
  const _CoachReplyCard({required this.s, required this.rpe});
  final LiveState s;
  final int rpe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, sc0 = context.s;
    final trend = ref.watch(_effortProvider).value ?? sc.Effort.unknown;
    final planned = s.plan?.intensity ?? sc.intensityForStrain(s.sessionStrain);
    final r = sc.sessionReply(rpe: rpe, planned: planned, trend: trend);
    return Container(
      key: const ValueKey('coach-reply'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface1,
        borderRadius: BorderRadius.circular(TempoRadii.lg),
        border: Border.all(color: sc0.loadBuilding.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CoachLabel('Coach'),
          const SizedBox(height: 8),
          Text(r.line, style: TempoType.titleM.c(c.text1)),
          if (r.next != null) ...[
            const SizedBox(height: 6),
            Text(r.next!, style: TempoType.bodyS.c(c.text2)),
          ],
        ],
      ),
    );
  }
}
