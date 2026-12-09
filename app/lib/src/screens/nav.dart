import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import '../core/day_tags.dart' show addQuickTag;
import '../core/format.dart' show clockOf;
import '../core/profile.dart';
import '../core/today.dart' show TodayData;
import '../design/components.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/type.dart';
import '../state/live_session.dart';
import '../state/providers.dart';
import 'add_activity.dart';
import 'journal.dart';
import 'live_workout.dart';
import 'pairing.dart';
import 'strength_log.dart';
import 'today_parts.dart' show showPauseSheet;

/// The selected tab (0 Today, 1 Plan, 2 Progress, 3 You).
/// The shell follows it, so any screen can switch tabs.
final shellTab = ValueNotifier<int>(0);

/// True while the tab shell is on screen (tests render screens alone).
var shellMounted = false;

Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(CupertinoPageRoute(builder: (_) => page));

/// Full-screen modal (m-slow, slides up).
Future<T?> present<T>(BuildContext context, Widget page) =>
    Navigator.of(context, rootNavigator: true).push<T>(
      PageRouteBuilder<T>(
        fullscreenDialog: true,
        transitionDuration: TempoMotion.slow,
        reverseTransitionDuration: TempoMotion.base,
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, a, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: a, curve: TempoMotion.easeInOut)),
          child: child,
        ),
      ),
    );

/// Starts (or reopens) a workout. Handles no band / no permission first.
Future<void> openLive(
  BuildContext context,
  WidgetRef ref, {
  sc.Session? plan,
  sc.Sport? sport,
  bool ask = false,
}) async {
  final live = ref.read(liveSessionProvider);
  if (live != null && live.phase != LivePhase.failed) {
    await present(context, const LiveWorkoutScreen());
    return;
  }
  final paired = ref.read(pairedProvider).value;
  if (paired == null) {
    final go = await confirmSheet(
      context,
      title: 'Pair your band first',
      body: 'Live heart rate comes straight from your Mi Band 6. Pairing takes about 45 seconds.',
      action: 'Pair band',
    );
    if (go && context.mounted) await push(context, const PairingScreen());
    return;
  }
  // A Health source has no band: the session is timed (LiveSession).
  final adapter = ref.read(dataSourceProvider).isHealth
      ? null
      : ref.read(adapterProvider).value;
  if (adapter == BluetoothAdapterState.unauthorized ||
      adapter == BluetoothAdapterState.off) {
    await showTempoSheet<void>(
      context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            adapter == BluetoothAdapterState.off
                ? 'Turn on Bluetooth'
                : 'Bluetooth access needed',
            style: TempoType.titleL.c(ctx.c.text1),
          ),
          const SizedBox(height: 8),
          Text(
            'Tempo reads your band directly over Bluetooth. All data stays on this phone.',
            style: TempoType.body.c(ctx.c.text2),
          ),
          const SizedBox(height: 20),
          TempoButton(
            'Allow',
            expand: true,
            onTap: () async {
              Navigator.pop(ctx);
              await requestBluetooth();
            },
          ),
        ],
      ),
    );
    return;
  }
  if (plan == null && sport == null && ask) {
    if (!context.mounted) return;
    final pick = await pickWorkout(context, ref);
    if (pick == null) return;
    plan = pick.$1;
    sport = pick.$2;
  }
  if (!context.mounted) return;
  // start() reads the database (and may ask for location) before the
  // session exists; the screen closes itself on no session, which left only
  // the minimised bar. Open it full screen once the session is there: on a
  // band it is "connecting", so the screen doesn't wait for the band.
  final ready = Completer<void>();
  final sub = ref.listenManual(liveSessionProvider, (_, s) {
    if (s != null && !ready.isCompleted) ready.complete();
  });
  unawaited(
    ref
        .read(liveSessionProvider.notifier)
        .start(plan: plan, sport: sport)
        .whenComplete(() {
          if (!ready.isCompleted) ready.complete();
        }),
  );
  await ready.future;
  sub.close();
  if (!context.mounted || ref.read(liveSessionProvider) == null) return;
  await present(context, const LiveWorkoutScreen());
}

/// Triggers the OS Bluetooth prompt: a short scan on Android (it requests
/// SCAN + CONNECT), reading the adapter state on iOS.
Future<void> requestBluetooth() async {
  try {
    await FlutterBluePlus.adapterState.first;
    if (await FlutterBluePlus.isSupported) {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 1));
    }
  } catch (_) {}
}

/// Up to three sports for one-tap quick start (D3): the ones you did most
/// in the last 30 days, else the ones you like. Strength opens the log, so
/// it isn't offered here.
Future<List<sc.Sport>> quickStartSports(WidgetRef ref) =>
    _quickStart(ref.read(dbProvider), () => ref.read(todayProvider.future));

/// [quickStartSports] from a provider.
Future<List<sc.Sport>> quickStartSportsFor(Ref ref) =>
    _quickStart(ref.read(dbProvider), () => ref.read(todayProvider.future));

Future<List<sc.Sport>> _quickStart(
  st.TempoDb db,
  Future<TodayData> Function() today,
) async {
  final now = DateTime.now();
  final count = <sc.Sport, int>{};
  try {
    for (final w in await db.workoutsBetween(
      now.subtract(const Duration(days: 30)),
      now,
    )) {
      final sp = sc.Sport.values.asNameMap()[w.sport];
      if (sp == null || sp == sc.Sport.strength) continue;
      count[sp] = (count[sp] ?? 0) + 1;
    }
  } catch (_) {}
  final ranked = count.keys.toList()
    ..sort((a, b) => count[b]!.compareTo(count[a]!));
  if (ranked.length < 3) {
    final t = await today();
    for (final s in sportOrder) {
      if (ranked.length >= 3) break;
      if (s != sc.Sport.strength &&
          t.profile.likes.contains(s) &&
          !ranked.contains(s)) {
        ranked.add(s);
      }
    }
  }
  return ranked.take(3).toList();
}

/// FAB sheet: today's suggested session or an open session by sport.
Future<(sc.Session?, sc.Sport?)?> pickWorkout(
  BuildContext context,
  WidgetRef ref,
) async {
  final t = await ref.read(todayProvider.future);
  final likes = t.profile.likes.isEmpty ? sportOrder.toSet() : t.profile.likes;
  if (!context.mounted) return null;
  return showTempoSheet<(sc.Session?, sc.Sport?)>(
    context,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Start a workout', style: TempoType.titleL.c(ctx.c.text1)),
        const SizedBox(height: 16),
        if (t.plan != null && !t.plan!.isRest) ...[
          TempoCard(
            color: ctx.c.surface1,
            onTap: () => Navigator.pop(ctx, (t.plan, t.plan!.sport)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Overline('Suggested for today'),
                const SizedBox(height: 6),
                Text(t.plan!.title, style: TempoType.titleM.c(ctx.c.text1)),
                Text(
                  '${t.plan!.minutes} min · ${t.plan!.zones} · guided',
                  style: TempoType.bodyS.c(ctx.c.text2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        const Overline('Open session'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in sportOrder.where(likes.contains))
              TempoChip(
                sportLabel(s),
                selected: false,
                onTap: () => Navigator.pop(ctx, (null, s)),
              ),
            TempoChip(
              'Other',
              selected: false,
              onTap: () => Navigator.pop(ctx, (null, null)),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    ),
  );
}

/// The start sheet's quick-start sports, kept between opens.
final _quickSports = ValueNotifier<List<sc.Sport>>(const []);

/// The centre button: start a workout (today's suggestion or an open
/// session), log a lift, check in, or say "not today".
Future<void> showStartSheet(BuildContext context, WidgetRef ref) async {
  // Open at once, even mid-sync: the database is busy then and Today is
  // being recomputed, so nothing here waits on either. The quick-start
  // row shows what it knew last (or the sports you like) and updates
  // when the query comes back.
  if (_quickSports.value.isEmpty) {
    final likes = ref.read(todayProvider).value?.profile.likes;
    _quickSports.value = [
      for (final s in sportOrder)
        if (s != sc.Sport.strength && (likes?.contains(s) ?? false)) s,
    ].take(3).toList();
  }
  unawaited(
    quickStartSports(ref).then((v) => _quickSports.value = v, onError: (_) {}),
  );
  final pick = await showTempoSheet<String>(
    context,
    builder: (ctx) {
      final c = ctx.c;
      final sx = ctx.s;
      final plan = ref.read(todayProvider).value?.plan;
      final planned = plan != null && !plan.isRest ? plan.title : null;
      final r = ref.read(todayProvider).value?.recovery;
      final tint = r == null ? sx.recHigh : sx.recoveryFor(r);
      // Tempo Air: a tile for each thing to log, icon over two lines.
      Widget tile(String key, String icon, String title, String sub) =>
          Expanded(
            child: Pressable(
              label: title,
              onTap: () => Navigator.pop(ctx, key),
              child: Container(
                height: 96,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.surface3,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TempoIcon(icon, size: 20, color: c.text1),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TempoType.label.c(c.text1),
                    ),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TempoType.caption.c(c.text3),
                    ),
                  ],
                ),
              ),
            ),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Start or log', style: TempoType.titleL.c(c.text1)),
          const SizedBox(height: 16),
          // Today's session first, as one card with the play button.
          Pressable(
            label: 'Start a workout',
            onTap: () => Navigator.pop(ctx, 'start'),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(tint.withValues(alpha: .28), c.surface3),
                    c.surface3,
                  ],
                ),
                border: Border.all(color: tint.withValues(alpha: .35)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Overline(
                          planned == null ? 'Open session' : 'Today’s plan',
                          color: tint,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          planned ?? 'Start a workout',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TempoType.titleM.c(c.text1),
                        ),
                        if (planned != null)
                          Text(
                            'Start a workout',
                            style: TempoType.caption.c(c.text2),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: c.text1,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: TempoIcon(
                      TempoIcons.play,
                      size: 20,
                      color: c.textInverse,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<List<sc.Sport>>(
            valueListenable: _quickSports,
            builder: (ctx, quick, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (quick.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  // D3: one tap starts an open session of what you do most.
                  Row(
                    children: [
                      for (final (i, sp) in quick.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: Pressable(
                            label: sportLabel(sp),
                            onTap: () => Navigator.pop(ctx, 'quick:${sp.name}'),
                            child: Container(
                              height: 44,
                              decoration: BoxDecoration(
                                color: c.surface3,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TempoIcon(
                                    sportIcon(sp.name),
                                    size: 16,
                                    color: c.text1,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      sportLabel(sp),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TempoType.label.c(c.text1),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Overline('Log'),
          const SizedBox(height: 8),
          Row(
            children: [
              tile(
                'strength',
                TempoIcons.strength,
                'Log strength',
                'Sets, reps, weight',
              ),
              const SizedBox(width: 8),
              tile(
                'add',
                TempoIcons.edit,
                'Add an activity',
                'Your watch missed it',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              tile(
                'checkin',
                TempoIcons.journal,
                'Check in',
                'Yesterday’s journal',
              ),
              const SizedBox(width: 8),
              tile(
                'pause',
                TempoIcons.calendar,
                'Not today',
                'Ill or travelling',
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Overline('Tag now'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in sc.QuickTag.values)
                TempoChip(
                  sc.quickTagName(tag),
                  height: 40,
                  selected: false,
                  onTap: () => Navigator.pop(ctx, 'tag:${tag.name}'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Goes in today’s journal at this time, for the insights.',
            style: TempoType.caption.c(c.text3),
          ),
          const SizedBox(height: 8),
        ],
      );
    },
  );
  if (pick == null || !context.mounted) return;
  if (sc.QuickTag.values.asNameMap()[pick.replaceFirst('tag:', '')]
      case final tag? when pick.startsWith('tag:')) {
    final db = ref.read(dbProvider);
    final now = DateTime.now();
    final bed = ref.read(todayProvider).value?.bedtimeMinute ?? 23 * 60;
    final undo = await addQuickTag(db, tag, now, bedtime: bed);
    TempoHaptics.light();
    if (context.mounted) {
      showTempoToast(
        context,
        '${sc.quickTagName(tag)} at ${clockOf(now)}',
        action: 'Undo',
        onAction: undo,
      );
    }
    return;
  }
  if (pick.startsWith('quick:')) {
    final sp = sc.Sport.values.asNameMap()[pick.substring(6)];
    if (sp != null) await openLive(context, ref, sport: sp);
    return;
  }
  switch (pick) {
    case 'start':
      await openLive(context, ref, ask: true);
    case 'strength':
      await push(context, const StrengthLogScreen());
    case 'add':
      await push(context, const AddActivityScreen());
    case 'checkin':
      await push(context, const JournalScreen(standalone: true));
    case 'pause':
      await showPauseSheet(context);
  }
}

/// Info button that opens an explainer sheet.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TempoIconButton(
    TempoIcons.info,
    label: label,
    onTap: onTap,
    stroke: 1.75,
  );
}
