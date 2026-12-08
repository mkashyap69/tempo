// Tempo Air (0.21.0): Today's top on the sky. The day and the sync on the
// first line, then the call word with its reason beside the three rings in
// a glass circle, then three numbers in glass pills.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import '../core/demo.dart' show demoMode;
import '../core/format.dart';
import '../core/today.dart';
import '../design/air.dart';
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import 'nav.dart';
import 'recovery.dart';
import 'shared.dart';
import 'sleep.dart';
import 'strain.dart';
import 'today_charts.dart';
import 'today_more.dart' show todayBackProvider, todayBackMax;

class AirTodayHero extends ConsumerWidget {
  const AirTodayHero({
    super.key,
    required this.t,
    required this.noData,
    required this.dim,
    required this.health,
    required this.syncText,
    required this.rings,
    this.onSync,
    this.onWhy,
    this.past = 0,
    this.title,
    this.waiting = false,
    this.night = false,
  });
  final TodayData t;
  final bool noData, dim, health;
  final String syncText;

  /// [TodayRings] in its air form, inside the mini-rings anchor.
  final Widget rings;
  final VoidCallback? onSync, onWhy;

  /// Days back (0 = today). An earlier day shows its own title, ‹ › in
  /// place of the sync chip, and its numbers don't open today's pages.
  final int past;
  final String? title;

  /// Last night isn't in yet. [night]: it's still before your wake time
  /// (just after midnight), so the hero is about tonight's sleep; else
  /// the morning sync hasn't brought the night in.
  final bool waiting, night;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final call = callFor(t, noData: noData, health: health);
    final word = callWordFor(t, noData: noData, health: health);
    final tone = callColor(context, call.tone);
    final chips = noData || t.calibrating
        ? const <Contributor>[]
        : ([
            for (final x in contributors(context, t))
              if (x.effect != 0) x,
          ]..sort((a, b) => b.effect.abs().compareTo(a.effect.abs())));
    final reason = chips.isEmpty
        ? (onWhy == null ? null : 'Why this call')
        : '${_short(chips.first.name)} ${chips.first.effect > 0 ? 'helped' : 'held it back'}';

    final sp = t.sleepScore;
    final hrv = t.score?.hrv;
    final hrvBase = t.hrvBase?.mean;
    final tg = t.target;
    // After midnight an evening bedtime has already gone by.
    final clock = appNow();
    final nowMin = clock.hour * 60 + clock.minute;
    final bedPassed =
        night && (t.bedtimeMinute >= 12 * 60 || nowMin >= t.bedtimeMinute);
    final yesterday = t.history
        .where(
          (d) => d.date == st.dateKey(t.day.subtract(const Duration(days: 1))),
        )
        .firstOrNull;
    final stats = noData
        ? const <GlassStat>[]
        : waiting
        ? [
            GlassStat(
              clock12(t.bedtimeMinute),
              'BEDTIME',
              icon: TempoIcons.bedtime,
              color: s.sleepChannel,
              onTap: () => push(context, const SleepScreen()),
            ),
            GlassStat(
              hmShort(t.needTonight),
              'NEED',
              icon: TempoIcons.sleep,
              color: s.sleepChannel,
              onTap: () => push(context, const SleepScreen()),
            ),
            GlassStat(
              yesterday == null ? n1(t.strain) : n1(yesterday.strain),
              yesterday == null ? 'STRAIN' : 'YESTERDAY',
              sub: yesterday == null ? null : 'strain',
              icon: TempoIcons.zone,
              color: s.strain[2],
              onTap: () => push(context, const StrainScreen()),
            ),
          ]
        : [
            GlassStat(
              t.slept == null ? '—' : hmShort(t.slept!),
              'SLEEP',
              sub: sp == null ? null : '${sp.round()}%',
              icon: TempoIcons.sleep,
              color: s.sleepChannel,
              onTap: past > 0 ? null : () => push(context, const SleepScreen()),
            ),
            if (hrv != null)
              GlassStat(
                '${hrv.round()}',
                'HRV',
                sub: hrvBase == null
                    ? 'ms'
                    : '${hrv >= hrvBase ? '▲' : '▼'}${(hrv - hrvBase).abs().round()}',
                icon: TempoIcons.heartRate,
                color: s.recHigh,
                onTap: past > 0
                    ? null
                    : () => push(context, const RecoveryScreen()),
              )
            else
              GlassStat(
                t.score?.rhr == null ? '—' : '${t.score!.rhr!.round()}',
                'REST HR',
                sub: 'bpm',
                icon: TempoIcons.heartRate,
                color: s.recHigh,
                onTap: past > 0
                    ? null
                    : () => push(context, const RecoveryScreen()),
              ),
            GlassStat(
              n1(t.strain),
              'STRAIN',
              sub: t.firstDay
                  ? null
                  : past > 0
                  ? '${tg.lo.round()}–${tg.hi.round()}'
                  : tg.cap
                  ? 'cap ${tg.hi.round()}'
                  : t.strain < tg.lo
                  ? '${n1(tg.lo - t.strain)} to go'
                  : '${tg.lo.round()}–${tg.hi.round()}',
              icon: TempoIcons.zone,
              color: s.strain[2],
              onTap: past > 0
                  ? null
                  : () => push(context, const StrainScreen()),
            ),
          ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 10,
        20,
        22,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dayLong(t.day).toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TempoType.overline.c(context.c.text3),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title ?? 'Today',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TempoType.titleM.c(context.c.text1),
                          ),
                        ),
                        // P7: never mistaken for real data.
                        if (demoMode) ...[
                          const SizedBox(width: 8),
                          const TempoBadge('Demo', small: true),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (past > 0) ...[
                GlassIconButton(
                  TempoIcons.back,
                  label: 'Earlier day',
                  size: 36,
                  onTap: past >= todayBackMax
                      ? null
                      : () {
                          TempoHaptics.selection();
                          ref.read(todayBackProvider.notifier).set(past + 1);
                        },
                ),
                const SizedBox(width: 8),
                GlassIconButton(
                  TempoIcons.chevron,
                  label: 'Later day',
                  size: 36,
                  onTap: () {
                    TempoHaptics.selection();
                    ref.read(todayBackProvider.notifier).set(past - 1);
                  },
                ),
              ] else if (!noData) ...[
                GlassIconButton(
                  TempoIcons.back,
                  label: 'Earlier day',
                  size: 36,
                  onTap: () {
                    TempoHaptics.selection();
                    ref.read(todayBackProvider.notifier).set(1);
                  },
                ),
                const SizedBox(width: 8),
              ],
              if (past == 0)
                GlassChip(
                  syncText,
                  icon: health ? TempoIcons.heartRate : TempoIcons.bandPill,
                  onTap: onSync,
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      waiting
                          ? (night ? 'TONIGHT' : 'LAST NIGHT')
                          : past > 0
                          ? 'THE DAY’S CALL'
                          : 'TODAY’S CALL',
                      style: TempoType.overline.c(
                        word == null
                            ? context.c.text3
                            : Color.lerp(tone, context.c.text1, .35)!,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Tap the word for Why, as the v3 call card did.
                    Pressable(
                      label: 'Why today’s call',
                      onTap: waiting ? null : onWhy,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          waiting
                              ? (night ? 'Sleep' : 'Not in yet')
                              : word != null
                              ? sc.callWordLabel(word)
                              : noData
                              ? 'Connect'
                              : t.calibrating
                              ? 'Learning'
                              : '—',
                          key: word != null && past == 0
                              ? const ValueKey('call-word')
                              : null,
                          maxLines: 1,
                          style: TempoType.hero.copyWith(
                            fontSize: 60,
                            height: 1,
                            fontWeight: FontWeight.w300,
                            color: dim ? context.c.text2 : context.c.text1,
                          ),
                        ),
                      ),
                    ),
                    if (waiting) ...[
                      const SizedBox(height: 12),
                      GlassChip(
                        night
                            ? (bedPassed
                                  ? 'Past bedtime'
                                  : 'In bed by ${clock12(t.bedtimeMinute)}')
                            : health
                            ? 'Waiting on your watch'
                            : 'Sync for last night',
                        dot: s.sleepChannel,
                        chevron: true,
                        onTap: night
                            ? () => push(context, const SleepScreen())
                            : onSync ??
                                  () => push(context, const SleepScreen()),
                      ),
                    ] else if (reason != null) ...[
                      const SizedBox(height: 12),
                      GlassChip(
                        reason,
                        dot: chips.isEmpty ? null : chips.first.color,
                        chevron: onWhy != null,
                        onTap: onWhy,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              rings,
            ],
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 20),
            GlassStats(stats),
          ],
        ],
      ),
    );
  }
}

String _short(String name) => name
    .replaceAll(', overnight', '')
    .replaceAll('Resting heart rate', 'Resting HR')
    .replaceAll('Heart rate variability', 'HRV');
