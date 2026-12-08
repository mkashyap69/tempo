import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/focus.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'coach_replies.dart' show CoachLabel;
import 'checkups.dart' show FocusReviewCard;
import 'nav.dart';

/// The running focus, or null.
final focusViewProvider = FutureProvider<FocusView?>((ref) {
  ref.watch(dbTickProvider);
  return loadFocusView(ref.watch(dbProvider));
});

/// What Tempo would suggest working on now.
final focusCandidatesProvider = FutureProvider<List<sc.FocusCandidate>>((ref) {
  ref.watch(dbTickProvider);
  return focusCandidates(ref.watch(dbProvider));
});

String evidenceWord(sc.FocusEvidence e) => switch (e) {
  sc.FocusEvidence.clear => 'clear in your data',
  sc.FocusEvidence.fair => 'fairly clear',
  sc.FocusEvidence.oneTest => 'one test',
};

String _kindWord(sc.FocusKind k) => switch (k) {
  sc.FocusKind.sleepTiming || sc.FocusKind.sleepLength => 'sleep',
  sc.FocusKind.strength => 'strength',
  sc.FocusKind.aerobic => 'fitness',
  sc.FocusKind.blood => 'blood',
};

Color _kindColor(BuildContext context, sc.FocusKind k) => switch (k) {
  sc.FocusKind.sleepTiming ||
  sc.FocusKind.sleepLength => context.s.sleepChannel,
  sc.FocusKind.strength => context.s.strain[2],
  sc.FocusKind.aerobic => context.s.recHigh,
  sc.FocusKind.blood => context.s.recLow,
};

/// v3 Focus (0.15.0): one card under the call while a focus runs. On
/// Health with [offer], a card to pick one when none runs.
class FocusCard extends ConsumerWidget {
  const FocusCard({super.key, this.offer = false});
  final bool offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(focusViewProvider).value;
    final c = context.c, s = context.s;
    if (v == null) {
      if (!offer) return const SizedBox.shrink();
      final cands = ref.watch(focusCandidatesProvider).value ?? const [];
      if (cands.isEmpty) return const SizedBox.shrink();
      return TempoCard(
        key: const ValueKey('focus-offer'),
        label: 'Pick one thing to work on',
        onTap: () => push(context, const FocusPickScreen()),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CoachLabel('Coach · your next 90 days'),
                  const SizedBox(height: 6),
                  Text(
                    'Pick one thing to work on',
                    style: TempoType.titleM.c(c.text1),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Biggest in your data: ${cands.first.title.toLowerCase()}.',
                    style: TempoType.bodyS.c(c.text2),
                  ),
                ],
              ),
            ),
            Text('›', style: TempoType.titleM.c(c.text3)),
          ],
        ),
      );
    }
    final strip = v.nights.isNotEmpty;
    return TempoCard(
      key: const ValueKey('focus-card'),
      label: 'Your focus',
      onTap: () => push(context, const FocusDetailScreen()),
      border: s.loadBuilding.withValues(alpha: .35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: CoachLabel(
                  v.done
                      ? 'Your focus · time to review'
                      : 'Your focus · day ${v.day + 1} of ${v.plan.lengthDays}',
                ),
              ),
              Text('›', style: TempoType.titleM.c(c.text3)),
            ],
          ),
          const SizedBox(height: 8),
          Text(v.line, style: TempoType.label.c(c.text1)),
          const SizedBox(height: 10),
          if (strip)
            Row(
              key: const ValueKey('focus-strip'),
              children: [
                for (final (i, n) in v.nights.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: n == true
                            ? s.recHigh
                            : n == false
                            ? c.lineStrong
                            : c.surface3,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ],
            )
          else if (v.progress != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: v.progress,
                minHeight: 6,
                backgroundColor: c.trackOff,
                color: s.recHigh,
              ),
            ),
          const SizedBox(height: 8),
          Text(v.sub, style: TempoType.caption.c(c.text2)),
        ],
      ),
    );
  }
}

/// Pick your focus: the candidates, biggest first; tap one to see what
/// changes, then start it.
class FocusPickScreen extends ConsumerStatefulWidget {
  const FocusPickScreen({super.key});

  @override
  ConsumerState<FocusPickScreen> createState() => _FocusPickState();
}

class _FocusPickState extends ConsumerState<FocusPickScreen> {
  int _pick = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cands = ref.watch(focusCandidatesProvider).value;
    final running = ref.watch(focusViewProvider).value;
    if (cands == null) return Scaffold(backgroundColor: c.bg);
    final pick = cands.isEmpty ? null : cands[_pick.clamp(0, cands.length - 1)];
    return TempoPage(
      heroCount: 3, // Tempo Air: the lead on the sky
      children: [
        const DetailHeader(title: 'Your focus'),
        const CoachLabel('Coach · your next 90 days'),
        Text('One thing first', style: TempoType.titleL.c(c.text1)),
        Text(
          'Fixing everything at once fixes nothing. These hold you back most, biggest first. Pick one; the coach works on it for 90 days, then you retest.',
          style: TempoType.body.c(c.text2),
        ),
        if (cands.isEmpty)
          TempoCard(
            child: Text(
              'Nothing stands out in your data right now: your sleep timing, sleep, strength and activity are all near where they should be. Tempo checks again as data comes in.',
              style: TempoType.bodyS.c(c.text2),
            ),
          ),
        for (final (i, x) in cands.indexed)
          _Option(
            key: ValueKey('focus-option-$i'),
            c: x,
            rank: i == 0
                ? 'Biggest · ${_kindWord(x.kind)}'
                : 'Next · ${_kindWord(x.kind)}',
            selected: i == _pick,
            onTap: () => setState(() => _pick = i),
          ),
        if (pick != null) ...[
          TempoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Overline('What changes for 90 days'),
                const SizedBox(height: 8),
                for (final a in pick.actions) _Bullet(a),
                const SizedBox(height: 4),
                Text(
                  'Everything else keeps running: your plan, the call and Body check.',
                  style: TempoType.caption.c(c.text2),
                ),
              ],
            ),
          ),
          TempoButton(
            running == null ? 'Start this focus' : 'Switch to this focus',
            key: const ValueKey('focus-start'),
            expand: true,
            onTap: () async {
              await startFocus(ref.read(dbProvider), pick);
              if (!context.mounted) return;
              showTempoToast(context, 'Focus started · 90 days');
              Navigator.pop(context);
            },
          ),
        ],
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.c,
    required this.rank,
    required this.selected,
    required this.onTap,
  });
  final sc.FocusCandidate c;
  final String rank;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cc = context.c;
    final col = _kindColor(context, c.kind);
    return Pressable(
      label: c.title,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cc.surface1,
          gradient: selected
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .8],
                  colors: [
                    Color.alphaBlend(
                      context.s.loadBuilding.withValues(alpha: .10),
                      cc.surface1,
                    ),
                    cc.surface1,
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(TempoRadii.lg),
          border: Border.all(
            color: selected ? context.s.loadBuilding : cc.line,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Overline(rank, color: col)),
                Text(
                  evidenceWord(c.evidence),
                  style: TempoType.caption.c(cc.text2),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(c.title, style: TempoType.titleM.c(cc.text1)),
            const SizedBox(height: 4),
            Text(c.why, style: TempoType.bodyS.c(cc.text2)),
          ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 10),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: context.s.loadBuilding,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(child: Text(text, style: TempoType.bodyS.c(context.c.text1))),
      ],
    ),
  );
}

/// The focus screen: how far in, the measure week by week against the
/// two weeks before, what the coach does, what waits.
class FocusDetailScreen extends ConsumerStatefulWidget {
  const FocusDetailScreen({super.key});

  @override
  ConsumerState<FocusDetailScreen> createState() => _FocusDetailState();
}

class _FocusDetailState extends ConsumerState<FocusDetailScreen> {
  bool _recovery = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c, s = context.s;
    final v = ref.watch(focusViewProvider).value;
    if (v == null) {
      return TempoPage(
        children: [
          const DetailHeader(title: 'Your focus'),
          Text('No focus running.', style: TempoType.body.c(c.text2)),
          TempoButton(
            'Pick one',
            expand: true,
            onTap: () => push(context, const FocusPickScreen()),
          ),
        ],
      );
    }
    final m = v.measure;
    final showRec = _recovery || m == null;
    final vals = [for (final w in v.weeks) showRec ? w.recovery : w.value];
    final present = [for (final x in vals) ?x];
    final top = present.isEmpty ? 1.0 : present.reduce(math.max);
    final end = v.plan.start.add(Duration(days: v.plan.lengthDays));
    return TempoPage(
      heroCount: 2, // Tempo Air: the lead on the sky
      children: [
        DetailHeader(
          title: 'Your focus',
          subtitle: 'Started ${_dm(v.plan.start)} · retest ${_dm(end)}',
        ),
        Text(v.title, style: TempoType.titleL.c(c.text1)),
        if (v.done) FocusReviewCard(v: v),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    v.done
                        ? 'Day ${v.plan.lengthDays} · time to review'
                        : 'Day ${v.day + 1} of ${v.plan.lengthDays}',
                    style: TempoType.caption.c(c.text2),
                  ),
                ),
                Text(
                  v.done ? '' : '${v.plan.lengthDays - v.day - 1} days left',
                  style: TempoType.caption.c(c.text2),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ((v.day + 1) / v.plan.lengthDays).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: c.trackOff,
                color: s.loadBuilding,
              ),
            ),
          ],
        ),
        TempoCard(
          key: const ValueKey('focus-chart'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Overline(
                      showRec ? 'Recovery, by week' : '${m.label}, by week',
                    ),
                  ),
                  if (m != null)
                    SizedBox(
                      width: 170,
                      child: TempoSegmented<bool>(
                        values: const [false, true],
                        labels: [m.label.split(' ').first, 'Recovery'],
                        selected: _recovery,
                        height: 32,
                        onChanged: (x) => setState(() => _recovery = x),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 130,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, w) in v.weeks.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              vals[i] == null
                                  ? '—'
                                  : showRec
                                  ? '${vals[i]!.round()}'
                                  : focusValue(v.plan.kind, vals[i]!),
                              style: TempoType.caption.c(c.text1).tnum,
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height: vals[i] == null
                                  ? 3
                                  : math.max(3, 84 * vals[i]! / top),
                              decoration: BoxDecoration(
                                color: i == 0
                                    ? c.lineStrong
                                    : showRec
                                    ? s.recHigh
                                    : _kindColor(context, v.plan.kind),
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(w.label, style: TempoType.caption.c(c.text2)),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                showRec
                    ? 'Average recovery each week against the 2 weeks before you started.'
                    : m.target == null
                    ? 'Each week against the 2 weeks before you started.'
                    : 'Target: ${m.lower ? 'under ' : ''}${focusValue(v.plan.kind, m.target!)}${m.unit == 'min' || m.unit == 'h' ? '' : ' ${m.unit}'}. Each week against the 2 weeks before you started.',
                style: TempoType.caption.c(c.text2),
              ),
            ],
          ),
        ),
        TempoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Overline('What the coach does for this'),
              const SizedBox(height: 8),
              for (final a in v.actions) _Bullet(a),
            ],
          ),
        ),
        if (sc.focusInsightKinds(v.plan.kind) != null)
          TempoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Overline('Waiting while you focus'),
                const SizedBox(height: 6),
                Text(
                  'Today’s insights stick to your focus, plus body signals and wins. The rest come back when it ends. Your plan, the call and Body check carry on as normal.',
                  style: TempoType.bodyS.c(c.text2),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TempoButton(
                'Change focus',
                kind: ButtonKind.secondary,
                onTap: () => push(context, const FocusPickScreen()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TempoButton(
                'End focus',
                key: const ValueKey('focus-end'),
                kind: ButtonKind.secondary,
                onTap: () async {
                  final ok = await confirmSheet(
                    context,
                    title: 'End this focus?',
                    body: 'Tempo puts back what it changed for it. The bedtime nudge stays on.',
                    action: 'End focus',
                  );
                  if (!ok) return;
                  await endFocus(ref.read(dbProvider));
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _dm(DateTime d) {
  const m = [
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
  return '${d.day} ${m[d.month - 1]}';
}
