import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/checkups.dart';
import '../core/focus.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'balance.dart' show BalanceScreen;
import 'coach_replies.dart' show CoachLabel;
import 'focus.dart'
    show FocusPickScreen, focusCandidatesProvider, focusViewProvider;
import 'labs.dart' show LabsScreen;
import 'nav.dart';

final checkupsProvider = FutureProvider<List<CheckupRow>>((ref) {
  ref.watch(dbTickProvider);
  return loadCheckups(ref.watch(dbProvider));
});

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
String _dm(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// v3 Check-ups (0.18.0): what to retest and when; the focus review on
/// top once a focus reaches its end.
class CheckupsScreen extends ConsumerWidget {
  const CheckupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final rows = ref.watch(checkupsProvider).value;
    final focus = ref.watch(focusViewProvider).value;
    if (rows == null) return Scaffold(backgroundColor: c.bg);
    Widget group(String title, Iterable<CheckupRow> rs) => Section(
      title: title,
      child: CardList(children: [for (final r in rs) _CheckupRow(r)]),
    );
    return TempoPage(
      heroCount: 2, // Tempo Air: the lead on the sky
      children: [
        const DetailHeader(title: 'Check-ups'),
        Text(
          'Your watch covers every day. These cover the slow numbers it can’t see, and feed Tempo Age, the balance check and your next focus.',
          style: TempoType.body.c(c.text2),
        ),
        if (focus != null && focus.done) FocusReviewCard(v: focus),
        group('Every 3 months', [
          for (final r in rows)
            if (r.def.everyDays == 91) r,
        ]),
        group('Monthly', [
          for (final r in rows)
            if (r.def.everyDays == 30) r,
        ]),
        group('Once a year · optional', [
          for (final r in rows)
            if (r.def.everyDays == 365) r,
        ]),
        TempoButton(
          'Balance check',
          kind: ButtonKind.secondary,
          expand: true,
          onTap: () => push(context, const BalanceScreen()),
        ),
      ],
    );
  }
}

class _CheckupRow extends ConsumerWidget {
  const _CheckupRow(this.r);
  final CheckupRow r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, s = context.s;
    final (word, col) = switch (r.state) {
      sc.CheckupState.never => ('never done', c.text2),
      sc.CheckupState.due => ('due now', s.recMid),
      sc.CheckupState.soon => ('due ${_dm(r.due!)}', s.recMid),
      sc.CheckupState.onTrack => ('next ${_dm(r.due!)}', s.recHigh),
    };
    final blood = r.def.kind == sc.CheckupKind.blood;
    return ListRow(
      r.def.name,
      sub: r.last == null
          ? r.def.what
          : 'Last ${_dm(r.last!)}${r.auto == null ? '' : ' · ${r.auto}'}',
      value: word,
      color: col,
      onTap: () async {
        if (blood) {
          push(context, const LabsScreen());
          return;
        }
        final ok = await confirmSheet(
          context,
          title: 'Mark “${r.def.name}” done today?',
          body: r.def.what,
          action: 'Done today',
        );
        if (ok) await markCheckup(ref.read(dbProvider), r.def.kind);
      },
    );
  }
}

/// The review at the end of a focus: before and now, the verdict, and
/// what next (the next candidate, or 30 more days).
class FocusReviewCard extends ConsumerWidget {
  const FocusReviewCard({super.key, required this.v});
  final FocusView v;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, s = context.s;
    final r = focusReview(v);
    final next = [
      for (final x in ref.watch(focusCandidatesProvider).value ?? const [])
        if (x.kind != v.plan.kind) x,
    ];
    String val(double? x) => x == null ? '—' : focusValue(v.plan.kind, x);
    final verdict = switch (r.verdict) {
      sc.FocusVerdict.worked =>
        'It worked. Keep the habit; Tempo stops leading with it.',
      sc.FocusVerdict.partly =>
        'It moved, not all the way. Another 30 days, or the next thing.',
      sc.FocusVerdict.notYet =>
        'Not yet. Another 30 days, or try a different focus.',
      sc.FocusVerdict.noData =>
        'Not enough data to judge it. Check in with how it felt.',
    };
    Widget stat(String label, String now, String was) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TempoType.caption.c(c.text2)),
            Text(now, style: TempoType.titleM.c(c.text1).tnum),
            Text('was $was', style: TempoType.caption.c(c.text2)),
          ],
        ),
      ),
    );
    return TempoCard(
      key: const ValueKey('focus-review'),
      border: s.loadBuilding.withValues(alpha: .35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CoachLabel('Day ${v.plan.lengthDays} · focus review'),
          const SizedBox(height: 6),
          Text(v.title, style: TempoType.titleM.c(c.text1)),
          const SizedBox(height: 10),
          Row(
            children: [
              if (v.measure != null) ...[
                stat(v.measure!.label, val(r.after), val(r.before)),
                const SizedBox(width: 8),
              ],
              stat(
                'Recovery',
                r.recAfter == null ? '—' : '${r.recAfter!.round()}',
                r.recBefore == null ? '—' : '${r.recBefore!.round()}',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(verdict, style: TempoType.bodyS.c(c.text1)),
          const SizedBox(height: 12),
          if (next.isNotEmpty)
            TempoButton(
              'Next: ${next.first.title.toLowerCase()}',
              key: const ValueKey('focus-next'),
              expand: true,
              onTap: () async {
                await startFocus(ref.read(dbProvider), next.first);
                if (context.mounted) {
                  showTempoToast(context, 'Next focus started');
                }
              },
            )
          else
            TempoButton(
              'Pick the next focus',
              expand: true,
              onTap: () => push(context, const FocusPickScreen()),
            ),
          const SizedBox(height: 8),
          TempoButton(
            'Keep this one 30 more days',
            key: const ValueKey('focus-extend'),
            kind: ButtonKind.secondary,
            expand: true,
            onTap: () => extendFocus(ref.read(dbProvider), 30),
          ),
          const SizedBox(height: 8),
          TempoButton(
            'End without a new one',
            kind: ButtonKind.secondary,
            expand: true,
            onTap: () => endFocus(ref.read(dbProvider)),
          ),
        ],
      ),
    );
  }
}
