import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/coach_service.dart' show CoachService, dayOf, mondayOf;
import '../core/profile.dart';
import '../core/seasons.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'coach_replies.dart' show CoachLabel;
import 'nav.dart';

final balanceProvider = FutureProvider<List<sc.AreaScore>>((ref) {
  ref.watch(dbTickProvider);
  return loadBalance(ref.watch(dbProvider));
});

final seasonsProvider = FutureProvider<List<sc.Season>>((ref) {
  ref.watch(dbTickProvider);
  return loadSeasons(ref.watch(dbProvider));
});

Color _scoreColor(BuildContext context, int? s) => s == null
    ? context.c.text3
    : s <= 3
    ? context.s.recLow
    : s <= 5
    ? context.s.recMid
    : context.s.recHigh;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _mon(DateTime d) => _months[d.month - 1];
String _dm(DateTime d) => '${d.day} ${_mon(d)}';

/// v3 Balance check (0.16.0): five kinds of fitness, 1–10 each, from your
/// workouts; mobility you rate yourself.
class BalanceScreen extends ConsumerWidget {
  const BalanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, s = context.s;
    final scores = ref.watch(balanceProvider).value;
    if (scores == null) return Scaffold(backgroundColor: c.bg);
    final low = sc.lowestArea(scores);
    return TempoPage(
      heroCount: 3, // Tempo Air: the lead on the sky
      children: [
        const DetailHeader(title: 'Balance check', subtitle: 'Last 6 weeks'),
        const CoachLabel('Coach · balance check'),
        Text('Where you stand', style: TempoType.titleL.c(c.text1)),
        Text(
          'Five kinds of fitness. Most people train the one or two they’re already good at. Scores come from your workouts; rate mobility yourself.',
          style: TempoType.body.c(c.text2),
        ),
        TempoCard(
          key: const ValueKey('balance-areas'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, a) in scores.indexed) ...[
                if (i > 0) Divider(height: 24, color: c.line),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        sc.areaName(a.area),
                        style: TempoType.label.c(c.text1),
                      ),
                    ),
                    Text(
                      a.score == null ? '—' : '${a.score}',
                      style: TempoType.titleM
                          .c(_scoreColor(context, a.score))
                          .tnum,
                    ),
                    Text(' / 10', style: TempoType.caption.c(c.text3)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (a.score ?? 0) / 10,
                    minHeight: 8,
                    backgroundColor: c.trackOff,
                    color: _scoreColor(context, a.score),
                  ),
                ),
                const SizedBox(height: 6),
                Text(a.from, style: TempoType.caption.c(c.text2)),
                if (a.self) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var n = 1; n <= 10; n++) ...[
                        if (n > 1) const SizedBox(width: 3),
                        Expanded(
                          child: Pressable(
                            key: ValueKey('mobility-$n'),
                            label: 'Mobility $n',
                            onTap: () => ref
                                .read(dbProvider)
                                .putSetting(Keys.mobilitySelf, '$n'),
                            child: Container(
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: a.score == n ? c.text1 : c.surface2,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: c.line),
                              ),
                              child: Text(
                                '$n',
                                style: TempoType.caption.c(
                                  a.score == n ? c.bg : c.text2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
        if (low != null)
          TempoCard(
            border: s.strain[2].withValues(alpha: .4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Overline(
                  'Lowest: ${sc.areaName(low.area).toLowerCase()}',
                  color: s.strain[2],
                ),
                const SizedBox(height: 6),
                Text(
                  low.area == sc.FitnessArea.mobility
                      ? 'A season can’t build mobility alone. A yoga session a week and a warm-up before each session help; add yoga to the sports you like.'
                      : 'Seasons push one area for 12 weeks at a time, lowest first, and keep the rest ticking over.',
                  style: TempoType.bodyS.c(c.text1),
                ),
                const SizedBox(height: 12),
                TempoButton(
                  'Plan seasons',
                  key: const ValueKey('balance-seasons'),
                  expand: true,
                  onTap: () => push(context, const SeasonsScreen()),
                ),
              ],
            ),
          ),
        Text(
          'How each is scored: strength from strength sessions; muscular endurance from circuits and HIIT, plus lifting; speed from sessions with 5+ minutes in zones 4–5; aerobic endurance from VO₂ max against your age, else your moderate minutes.',
          style: TempoType.caption.c(c.text3),
        ),
      ],
    );
  }
}

/// v3 Seasons (0.16.0): four 12-week seasons, lowest area first; tap one
/// for the week it builds. A race block comes first.
class SeasonsScreen extends ConsumerStatefulWidget {
  const SeasonsScreen({super.key});

  @override
  ConsumerState<SeasonsScreen> createState() => _SeasonsState();
}

class _SeasonsState extends ConsumerState<SeasonsScreen> {
  int _pick = 0;
  List<sc.Season>? _draft;
  (sc.BlockGoal, DateTime)? _race;
  Profile _profile = const Profile();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(dbProvider);
    final saved = await loadSeasons(db);
    final race = await raceAhead(db);
    final p = await loadAppProfile(db) ?? const Profile();
    final draft = saved.isNotEmpty
        ? saved
        : sc.planSeasons(await loadBalance(db), await firstSeasonMonday(db));
    if (!mounted) return;
    setState(() {
      _draft = draft;
      _race = race;
      _profile = p;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final draft = _draft;
    final saved = ref.watch(seasonsProvider).value ?? const [];
    if (draft == null) return Scaffold(backgroundColor: c.bg);
    final cur = draft[_pick.clamp(0, draft.length - 1)];
    final week = sc.weekPlan(sc.prefsForSeason(_profile.prefs, cur.area));
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return TempoPage(
      heroCount: 3, // Tempo Air: the lead on the sky
      children: [
        const DetailHeader(title: 'Seasons'),
        const CoachLabel('Coach · your year'),
        Text('Train in seasons', style: TempoType.titleL.c(c.text1)),
        Text(
          'You can’t push everything at once. Each season pushes one area for 12 weeks and keeps the rest ticking over. Tap a season to see its week.',
          style: TempoType.body.c(c.text2),
        ),
        if (_race != null)
          TempoCard(
            child: Text(
              'Your race on ${_dm(_race!.$2)} comes first. Seasons start two weeks after it.',
              style: TempoType.bodyS.c(c.text2),
            ),
          ),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.9,
          children: [
            for (final (i, x) in draft.indexed)
              Pressable(
                key: ValueKey('season-$i'),
                label: sc.areaName(x.area),
                onTap: () => setState(() => _pick = i),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.surface1,
                    borderRadius: BorderRadius.circular(TempoRadii.lg),
                    border: Border.all(
                      color: i == _pick ? s.loadBuilding : c.line,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Overline(
                        '${_mon(x.start)} – ${_mon(x.end.subtract(const Duration(days: 1)))}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sc.areaName(x.area),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TempoType.label.c(c.text1),
                      ),
                      Text(
                        'from ${_dm(x.start)}',
                        style: TempoType.caption.c(c.text2),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        TempoCard(
          key: const ValueKey('season-week'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Overline(
                'A week in the ${sc.areaName(cur.area).toLowerCase()} season',
              ),
              const SizedBox(height: 6),
              Text(sc.seasonLine(cur.area), style: TempoType.bodyS.c(c.text2)),
              const SizedBox(height: 8),
              for (var i = 0; i < 7; i++)
                SizedBox(
                  height: 30,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: Text(
                          days[i],
                          style: TempoType.caption.c(c.text2),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          week[i].isRest
                              ? 'Rest'
                              : '${week[i].title} · ${week[i].minutes} min',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TempoType.bodyS.c(
                            week[i].isRest
                                ? c.text3
                                : week[i].isHard
                                ? s.strain[2]
                                : c.text1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        TempoButton(
          saved.isEmpty ? 'Use these seasons' : 'Seasons are on',
          key: const ValueKey('seasons-save'),
          expand: true,
          onTap: saved.isNotEmpty
              ? null
              : () async {
                  final db = ref.read(dbProvider);
                  await saveSeasons(db, draft);
                  final today = dayOf(DateTime.now());
                  if (draft.first.activeOn(today)) {
                    await CoachService(db)
                        .ensureWeek(mondayOf(today), rebuild: true);
                  }
                  if (context.mounted) {
                    showTempoToast(
                      context,
                      'Seasons start ${_dm(draft.first.start)}',
                    );
                  }
                },
        ),
        if (saved.isNotEmpty)
          TempoButton(
            'Stop seasons',
            kind: ButtonKind.secondary,
            expand: true,
            onTap: () async {
              await endSeasons(ref.read(dbProvider));
              if (context.mounted) Navigator.pop(context);
            },
          ),
        Text(
          'Seasons change your week’s lift days, hard sessions and sports; your available days and minutes stay yours. A race block always comes first.',
          style: TempoType.caption.c(c.text3),
        ),
      ],
    );
  }
}

/// Train: the season you're in (or the next one), one line.
class SeasonCard extends ConsumerWidget {
  const SeasonCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seasons = ref.watch(seasonsProvider).value ?? const [];
    if (seasons.isEmpty) return const SizedBox.shrink();
    final today = dayOf(DateTime.now());
    sc.Season? cur, next;
    for (final x in seasons) {
      if (x.activeOn(today)) cur = x;
      if (next == null && x.start.isAfter(today)) next = x;
    }
    final c = context.c, s = context.s;
    final show = cur ?? next;
    if (show == null) return const SizedBox.shrink();
    final week = cur == null ? null : cur.weekOf(today) + 1;
    return TempoCard(
      key: const ValueKey('season-card'),
      label: '${sc.areaName(show.area)} season',
      onTap: () => push(context, const SeasonsScreen()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${sc.areaName(show.area)} season',
                  style: TempoType.label.c(c.text1),
                ),
              ),
              Text(
                week == null
                    ? 'starts ${_dm(show.start)}'
                    : 'week $week of ${sc.seasonWeeks}',
                style: TempoType.caption.c(c.text2),
              ),
            ],
          ),
          if (week != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: week / sc.seasonWeeks,
                minHeight: 6,
                backgroundColor: c.trackOff,
                color: s.strain[2],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(sc.seasonLine(show.area), style: TempoType.caption.c(c.text2)),
        ],
      ),
    );
  }
}
