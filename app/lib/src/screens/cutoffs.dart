import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/format.dart' show clock12;
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'journal.dart' show confidenceWord, effectText, impactsProvider;

/// Behaviours the cut-offs card reports on, in order.
const cutoffKeys = [
  'auto_late_meal',
  'late_meal',
  'caffeine_late',
  'daylight',
  'auto_late_workout',
];

/// v3 Evening cut-offs (0.19.0): your last caffeine and last meal against
/// their cut-offs, and what your own nights say about each habit.
class CutoffsCard extends ConsumerWidget {
  const CutoffsCard({super.key, required this.amounts});

  /// The check-in's time entries (minutes after midnight).
  final Map<String, double?> amounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c, s = context.s;
    final t = ref.watch(todayProvider).value;
    final bed = t?.usualBedMinute ?? (t?.bedtimeMinute ?? 23 * 60) % 1440;
    final mealCut = (bed - sc.mealCutoffMinutes) % 1440;
    final caffeine = amounts['last_caffeine']?.round();
    final meal = amounts['last_meal']?.round();
    final imp = ref.watch(impactsProvider(sc.Outcome.recovery)).value;
    final found = <sc.Impact>[
      for (final k in cutoffKeys)
        for (final i in imp?.$1 ?? const <sc.Impact>[])
          if (i.key == k) i,
    ];
    String name(String k) => imp?.$2.def(k)?.name ?? k;

    Widget bar(String label, int? at, int cut, String cutWord) {
      final over = at != null && at > cut;
      // Track from 06:00 to 24:00.
      double x(int m) => ((m - 6 * 60) / (18 * 60)).clamp(0.0, 1.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: TempoType.label.c(c.text1))),
              Text(
                at == null ? 'not logged' : clock12(at),
                style: TempoType.bodyS.c(at == null ? c.text3 : c.text1).tnum,
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (ctx, box) => SizedBox(
              height: 14,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    top: 3,
                    bottom: 3,
                    child: Container(
                      decoration: BoxDecoration(
                        color: c.surface3,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  if (at != null)
                    Positioned(
                      left: 0,
                      top: 3,
                      bottom: 3,
                      width: box.maxWidth * x(at),
                      child: Container(
                        decoration: BoxDecoration(
                          color: over ? s.recMid : s.recHigh,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  Positioned(
                    left: box.maxWidth * x(cut) - 1,
                    top: 0,
                    bottom: 0,
                    width: 2,
                    child: Container(color: c.text1),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            at == null
                ? 'Your cut-off: $cutWord'
                : over
                ? 'After your cut-off of $cutWord'
                : 'Before your cut-off of $cutWord',
            style: TempoType.caption.c(over ? s.recMid : c.text2),
          ),
        ],
      );
    }

    return TempoCard(
      key: const ValueKey('cutoffs'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Overline('Cut-offs'),
          const SizedBox(height: 10),
          bar(
            'Last caffeine',
            caffeine,
            sc.caffeineCutoffMinute,
            clock12(sc.caffeineCutoffMinute),
          ),
          const SizedBox(height: 14),
          bar(
            'Last meal',
            meal,
            mealCut,
            '${clock12(mealCut)}, 3 h before bed',
          ),
          const SizedBox(height: 16),
          Text('What your data says', style: TempoType.label.c(c.text1)),
          const SizedBox(height: 4),
          if (found.isEmpty)
            Text(
              'Log your last meal and caffeine, and tick daylight. After a few weeks Tempo tells you what they do to your recovery.',
              style: TempoType.caption.c(c.text2),
            )
          else
            for (final i in found)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name(i.key), style: TempoType.bodyS.c(c.text1)),
                          Text(
                            '${confidenceWord(i.confidence)} · ${i.nYes} days',
                            style: TempoType.caption.c(c.text2),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      i.confidence.index < sc.ImpactConfidence.low.index
                          ? '—'
                          : effectText(sc.Outcome.recovery, i.effect),
                      style: TempoType.bodyS
                          .c(
                            i.confidence.index < sc.ImpactConfidence.low.index
                                ? c.text3
                                : i.helps
                                ? s.recHigh
                                : s.recLow,
                          )
                          .tnum,
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 4),
          Text(
            'Tested on your own nights, not a rule from the internet. Late workouts come from your sessions; you never tag them.',
            style: TempoType.caption.c(c.text3),
          ),
        ],
      ),
    );
  }
}
