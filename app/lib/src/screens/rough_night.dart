import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;

import '../core/format.dart' show clock12;
import '../core/rough_night.dart';
import '../core/today.dart' show TodayData;
import '../design/components.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/providers.dart';
import 'coach_replies.dart' show CoachLabel;

final _ticksProvider = FutureProvider.family<Set<String>, DateTime>((ref, day) {
  ref.watch(dbTickProvider);
  return loadRoughTicks(ref.watch(dbProvider), day);
});

/// v3 Rough-night plan (0.17.0): on Today after a short or late night,
/// five steps instead of sleeping in. The wake-up ticks itself.
class RoughNightCard extends ConsumerWidget {
  const RoughNightCard({super.key, required this.t});
  final TodayData t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = roughPlanFor(t);
    if (steps == null) return const SizedBox.shrink();
    final c = context.c, s = context.s;
    final ticks = ref.watch(_ticksProvider(t.day)).value ?? const <String>{};
    bool done(sc.RoughStep x) => x.done ?? ticks.contains(x.id);
    final count = steps.where(done).length;
    return TempoCard(
      key: const ValueKey('rough-night'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: CoachLabel('Rough-night plan')),
              Text(
                '$count of ${steps.length}',
                style: TempoType.caption.c(c.text2),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final x in steps)
            Pressable(
              key: ValueKey('rough-${x.id}'),
              label: x.title,
              onTap: x.done != null
                  ? null
                  : () => tickRough(
                      ref.read(dbProvider),
                      t.day,
                      x.id,
                      !ticks.contains(x.id),
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: done(x) ? s.recHigh : null,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: done(x) ? s.recHigh : c.lineStrong,
                          width: 1.5,
                        ),
                      ),
                      child: done(x)
                          ? Icon(Icons.check, size: 14, color: c.bg)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(x.title, style: TempoType.label.c(c.text1)),
                          Text(x.detail, style: TempoType.caption.c(c.text2)),
                        ],
                      ),
                    ),
                    if (x.at != null)
                      Text(
                        clock12(x.at!),
                        style: TempoType.caption.c(c.text3).tnum,
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Why not sleep in? A late wake-up moves tonight’s sleepiness later too, so tomorrow starts short as well.',
            style: TempoType.caption.c(c.text2),
          ),
        ],
      ),
    );
  }
}
