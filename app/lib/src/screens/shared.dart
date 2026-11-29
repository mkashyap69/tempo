import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/format.dart';
import '../core/today.dart';
import '../design/tokens.dart';

/// One recovery input against its 30-day baseline.
class Contributor {
  const Contributor({
    required this.key,
    required this.name,
    required this.proxy,
    required this.value,
    required this.base,
    required this.verdict,
    required this.glyph,
    required this.color,
    required this.left,
    required this.width,
    required this.effect,
    this.points,
  });
  final String key, name, value, base, verdict, glyph;

  /// What this input moved today's score, in points (P2); null when the
  /// score didn't use it.
  final double? points;
  final bool proxy;
  final Color color;
  final double left, width;

  /// Signed weighted z: + helped, − hurt. 0 when unknown.
  final double effect;
}

List<Contributor> contributors(BuildContext context, TodayData t) {
  final s = context.s, c = context.c;
  final score = t.score;
  final calib = t.calibrating;
  final pts = calib
      ? const <String, double>{}
      : sc.recoveryPoints(t.recoveryShares);
  // Algo 13: when your usual night runs past your need, last night is
  // judged against the need itself, so the row talks about the need.
  final sleepAtNeed =
      (t.recoveryShares.where((x) => x.key == 'sleep').firstOrNull?.normal ??
          0) >=
      sc.sleepNormalCap - .5;
  Contributor make(
    String key,
    String name,
    bool proxy,
    double? v,
    sc.Baseline? b,
    double weight,
    bool lowerBetter,
    String Function(double) fmt,
    String Function(double z, double diff) say,
  ) {
    if (v == null) {
      return Contributor(
        key: key,
        name: name,
        proxy: proxy,
        value: '—',
        base: b == null ? 'learning' : fmt(b.mean),
        verdict: 'No data last night',
        glyph: '',
        color: c.text3,
        left: .5,
        width: 0,
        effect: 0,
      );
    }
    // V5: the z the score itself used (minimum spread, ±2.5 cap), so this
    // list can't disagree with the number; the local z only as a fallback.
    final share = t.recoveryShares.where((x) => x.key == key).firstOrNull;
    if (share == null && (calib || b == null || b.sd == 0)) {
      return Contributor(
        key: key,
        name: name,
        proxy: proxy,
        value: fmt(v),
        base: 'learning',
        verdict: '${t.nights} of 14 nights',
        glyph: '',
        color: c.text3,
        left: .5,
        width: 0,
        effect: 0,
      );
    }
    var z = share?.z ?? (v - b!.mean) / b.sd;
    if (share == null && lowerBetter) z = -z;
    final normal = key == 'hrv' || share == null ? b?.mean ?? v : share.normal;
    final w = math.min(.42, z.abs() * .14);
    final color = z > .4
        ? s.recHigh
        : z < -.4
        ? s.recLow
        : s.recMid;
    final glyph = z > .4
        ? '▲'
        : z < -.4
        ? '▼'
        : '■';
    return Contributor(
      key: key,
      name: name,
      proxy: proxy,
      value: fmt(v),
      base: fmt(normal),
      verdict: say(z, v - normal),
      glyph: glyph,
      color: color,
      left: z >= 0 ? .5 : .5 - w,
      width: w,
      effect: z * weight,
      points: pts[key],
    );
  }

  // Band: the stress index stands in for HRV. Health: real HRV when the
  // watch measures it; neither on a Health source without HRV.
  final health = t.source != sc.bandSource;
  final list = [
    if (!health)
      make(
        'stress',
        'Stress index, overnight',
        true,
        score?.hrvProxy,
        t.stressBase,
        .4,
        true,
        (x) => '${x.round()}',
        (z, d) => z > .4
            ? 'Calmer than usual · helped'
            : z < -.4
            ? 'Higher than usual · hurt'
            : 'About usual',
      ),
    if (health && (score?.hrv != null || t.hrvBase != null))
      make(
        'hrv',
        score?.hrvKind == 'rmssd' ? 'HRV (RMSSD), overnight' : 'HRV, overnight',
        false,
        score?.hrv,
        t.hrvBase,
        .4,
        false,
        (x) => '${x.round()} ms',
        (z, d) => z > .4
            ? '${d.abs().round()} ms above · helped'
            : z < -.4
            ? '${d.abs().round()} ms below · hurt'
            : 'Near baseline',
      ),
    make(
      'rhr',
      'Resting heart rate',
      false,
      score?.rhr,
      t.rhrBase,
      .3,
      true,
      (x) => '${x.round()} bpm',
      (z, d) => z > .4
          ? '${d.abs().round()} bpm below · helped'
          : z < -.4
          ? '${d.abs().round()} bpm above · hurt'
          : 'Near baseline',
    ),
    make(
      'sleep',
      'Sleep',
      false,
      t.sufficiency,
      t.sleepBase,
      .3,
      false,
      (x) => '${x.round()}%',
      (z, d) {
        // Against the base need, as Recovery judges it (algo 10).
        final short = t.slept != null && t.slept! < t.baseNeed
            ? hmSpaced(t.baseNeed - t.slept!)
            : null;
        if (z < -.4) {
          return short == null
              ? 'Below your usual · hurt'
              : '$short short · hurt';
        }
        if (z > .4) {
          return sleepAtNeed
              ? 'Past your need · helped'
              : 'More than usual · helped';
        }
        if (short != null) return 'Slightly short · held it back';
        return sleepAtNeed ? 'Met your need' : 'About usual';
      },
    ),
  ];
  final si = list.indexWhere((x) => x.key == 'sleep');
  if (t.sufficiency != null && !calib && si >= 0) {
    final sl = list[si];
    list[si] = Contributor(
      key: sl.key,
      name: sl.name,
      proxy: false,
      value: '${t.sufficiency!.round()}% of base need',
      // Judged against the need: "normal 100 %" would only repeat it.
      base: sleepAtNeed ? '' : sl.base,
      verdict: sl.verdict,
      glyph: sl.glyph,
      color: sl.color,
      left: sl.left,
      width: sl.width,
      effect: sl.effect,
      points: sl.points,
    );
  }
  // Name the biggest mover.
  if (!calib) {
    final top = list.reduce((a, b) => a.effect.abs() >= b.effect.abs() ? a : b);
    if (top.effect.abs() > .2) {
      final i = list.indexOf(top);
      list[i] = Contributor(
        key: top.key,
        name: top.name,
        proxy: top.proxy,
        value: top.value,
        base: top.base,
        verdict: top.verdict.replaceFirst(
          RegExp(r'· (helped|hurt)$'),
          '· ${top.effect > 0 ? 'helped' : 'hurt'} most',
        ),
        glyph: top.glyph,
        color: top.color,
        left: top.left,
        width: top.width,
        effect: top.effect,
        points: top.points,
      );
    }
  }
  return list;
}

/// "−10 points" / "+4 points"; null under half a point.
String? pointsLabel(double? p) => p == null || p.abs() < .5
    ? null
    : '${p > 0 ? '+' : '−'}${p.abs().round()} ${p.abs().round() == 1 ? 'point' : 'points'}';

/// Points from the parts the input rows don't show (HRV trend, recent
/// sleep, yesterday's load), as one line, or null when none moved it.
String? otherPointsLine(TodayData t) {
  if (t.calibrating) return null;
  final pts = sc.recoveryPoints(t.recoveryShares);
  final named = {
    'trend': 'HRV trend',
    'balance': 'recent sleep',
    'load': 'yesterday’s load',
  };
  final parts = [
    for (final e in named.entries)
      if (pointsLabel(pts[e.key]) case final l?) '${e.value} $l',
  ];
  if (parts.isEmpty) return null;
  final line = parts.join(' · ');
  return '${line[0].toUpperCase()}${line.substring(1)}';
}

/// Plain-language "why" for a recovery score.
String recoveryWhy(TodayData t, List<Contributor> cs) {
  final health = t.source != sc.bandSource;
  if (t.calibrating) {
    return 'Tempo needs 14 nights to learn your normal resting HR, ${health ? 'HRV' : 'stress'} and sleep. Until then there’s no recovery score — anything else would be a guess.';
  }
  if (t.recovery == null) {
    return health
        ? 'No recovery yet for today. Once your watch has synced last night to Health, open Tempo again.'
        : 'No recovery yet for today. Sync after waking so Tempo can read last night.';
  }
  final parts = <String>[];
  final rhr = t.rhrDelta, st = t.stressDelta;
  final hrv = t.score?.hrv, hb = t.hrvBase;
  if (hrv != null && hb != null && hb.sd > 0) {
    final z = (hrv - hb.mean) / hb.sd;
    parts.add(
      z > .4
          ? 'your overnight HRV was higher than usual'
          : z < -.4
          ? 'your overnight HRV was lower than usual'
          : 'your overnight HRV was about usual',
    );
  }
  if (rhr != null) {
    parts.add(
      rhr.abs() < 1
          ? 'your resting heart rate was right on your baseline'
          : 'your resting heart rate was ${rhr.abs().round()} bpm ${rhr < 0 ? 'below' : 'above'} your baseline',
    );
  }
  if (st != null) {
    parts.add(
      st < -2
          ? 'the band’s overnight stress index was calmer than usual'
          : st > 2
          ? 'overnight stress ran high'
          : 'overnight stress was about usual',
    );
  }
  var s = parts.isEmpty
      ? 'Recovery uses last night against your 30-day baseline'
      : parts.join(' and ');
  s = s[0].toUpperCase() + s.substring(1);
  s += '.';
  if (t.sleepPerf != null && t.slept != null && t.need != null) {
    s += t.sleepPerf! >= 100
        ? ' You slept your full need.'
        : ' You slept ${t.sleepPerf!.round()}% of your need (${hmShort(t.slept!)} against ${hmShort(t.need!)}).';
  }
  return s;
}

/// Today's one-line coaching: (lead, lead colour, rest).
(String, Color, String) coachLine(
  BuildContext context,
  TodayData t, {
  bool noBand = false,
  bool noPermission = false,
  bool health = false,
}) {
  final call = callFor(t, noData: noBand || noPermission, health: health);
  return (call.lead, callColor(context, call.tone), call.rest);
}

/// Colour for a call's lead words.
Color callColor(BuildContext context, sc.CallTone tone) => switch (tone) {
  sc.CallTone.good => context.s.recHigh,
  sc.CallTone.mid => context.s.recMid,
  sc.CallTone.low => context.s.recLow,
  sc.CallTone.plain => context.c.text1,
  sc.CallTone.muted => context.c.text2,
};

/// Strain status against today's target.
(String, String) strainStatus(TodayData t, {double? planAdds}) {
  final s = t.strain, tg = t.target;
  if (tg.cap) {
    return s <= tg.hi
        ? (
            'Under cap',
            '${(tg.hi - s).toStringAsFixed(1)} left before the cap. A walk adds about 2.',
          )
        : ('Over cap', 'Past today’s cap — keep the rest of the day easy.');
  }
  if (s < tg.lo) {
    final adds = planAdds == null
        ? ''
        : ' Today’s ${t.plan?.isHard == true ? 'intervals' : 'session'} add about ${planAdds.round()}.';
    return (
      'Below range',
      '${(tg.lo - s).toStringAsFixed(1)} to reach your ${tg.general ? 'general ' : ''}range.$adds',
    );
  }
  if (s <= tg.hi) {
    return (
      'In range',
      'Inside today’s ${tg.lo.round()}–${tg.hi.round()}. Anything more is optional.',
    );
  }
  return ('Above range', 'Above today’s range — take it easy from here.');
}

double planAdds(TodayData t) {
  final p = t.plan;
  if (p == null || p.isRest) return 0;
  return sc.sessionStrain(
    p,
    hrMax: t.hrMax,
    hrRest: t.score?.rhr ?? 60,
    dayTrimp: t.score?.trimp ?? 0,
  );
}

Color loadColor(BuildContext context, sc.LoadStatus s) => switch (s) {
  sc.LoadStatus.learning => context.c.text2,
  sc.LoadStatus.detraining => context.s.loadDetraining,
  sc.LoadStatus.maintaining => context.s.loadMaintaining,
  sc.LoadStatus.building => context.s.loadBuilding,
  sc.LoadStatus.overreaching => context.s.loadOverreaching,
};

/// Learning: how far along the worn days are, whichever gate is short.
String loadProgress(sc.CardioLoad l) => l.chronicDays < sc.loadMinDays
    ? '${l.chronicDays} of ${sc.loadMinDays} worn days'
    : '${l.acuteDays} of ${sc.loadMinAcuteDays} worn days this week';

/// "This week's load 12% above your 6-week normal"
String loadSub(sc.CardioLoad l) {
  if (l.status == sc.LoadStatus.learning) return loadProgress(l);
  final p = l.percentVsNormal;
  if (p.abs() < 3) return 'This week’s load matches your 6-week normal';
  return 'This week’s load ${p.abs()}% ${p > 0 ? 'above' : 'below'} your 6-week normal';
}
