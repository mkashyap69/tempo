import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/background_guard.dart';
import 'core/health_delivery.dart';
import 'core/band_link.dart' show deviceIdKey;
import 'core/coach_extras.dart' show stepsToday;
import 'core/coach_notifier.dart';
import 'core/data_source.dart';
import 'core/demo.dart';
import 'core/home_widgets.dart';
import 'core/notifications.dart';
import 'core/profile.dart';
import 'core/workout_presence.dart';
import 'design/components.dart';
import 'design/icons.dart';
import 'design/theme.dart';
import 'design/tokens.dart';
import 'design/type.dart';
import 'screens/coach.dart';
import 'screens/journal.dart';
import 'screens/live_workout.dart';
import 'screens/nav.dart';
import 'screens/onboarding.dart';
import 'screens/recovery.dart';
import 'screens/settings.dart';
import 'screens/sleep.dart';
import 'screens/strain.dart';
import 'screens/today.dart';
import 'screens/trends.dart';
import 'screens/weekly_review.dart';
import 'screens/workouts.dart';
import 'state/live_session.dart';
import 'state/providers.dart';

class TempoApp extends ConsumerWidget {
  const TempoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Tempo',
    debugShowCheckedModeBanner: false,
    theme: tempoTheme(Brightness.light),
    darkTheme: tempoTheme(Brightness.dark),
    themeMode: ref.watch(themeModeProvider),
    // Body text follows the system scale up to 1.35×.
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(
          textScaler: mq.textScaler.clamp(maxScaleFactor: 1.35),
        ),
        child: child!,
      );
    },
    home: const Root(),
  );
}

/// Seeds the demo database once ([seedDemo]); only watched in demo builds.
final _demoSeedProvider = FutureProvider<void>((ref) async {
  try {
    await seedDemo(ref.watch(dbProvider));
  } catch (e) {
    debugPrint('demo: $e');
  }
  ref.invalidate(settingProvider(Keys.onboarded));
});

/// Splash count-in → onboarding (first run) → tabs.
class Root extends ConsumerStatefulWidget {
  const Root({super.key});
  @override
  ConsumerState<Root> createState() => _RootState();
}

class _RootState extends ConsumerState<Root> {
  bool _splashDone = false;

  @override
  Widget build(BuildContext context) {
    final onboarded = ref.watch(settingProvider(Keys.onboarded));
    final paired = ref.watch(settingProvider(deviceIdKey));
    // P7: a demo build sets itself up before the first screen.
    final seeded = !demoMode || ref.watch(_demoSeedProvider).hasValue;
    final ready = onboarded.hasValue && paired.hasValue && seeded;
    Widget body;
    if (!_splashDone || !ready) {
      body = Splash(
        ready: ready,
        onDone: () => setState(() => _splashDone = true),
      );
    } else if (onboarded.value != '1' && (paired.value ?? '').isEmpty) {
      body = const OnboardingScreen();
    } else {
      body = const Shell();
    }
    return AnimatedSwitcher(
      duration: TempoMotion.base,
      child: KeyedSubtree(key: ValueKey(body.runtimeType), child: body),
    );
  }
}

/// motion.splashCountIn: the four strokes light in sequence at 100 bpm
/// (600 ms a beat). Light haptic on beat 1 only. Once data is ready by
/// beat 4 it hands over; otherwise the bar loops quietly.
class Splash extends StatefulWidget {
  const Splash({super.key, required this.ready, required this.onDone});
  final bool ready;
  final VoidCallback onDone;
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  int _beat = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    HapticFeedback.lightImpact();
    _t = Timer.periodic(TempoMotion.splashBeat, (_) {
      if (!mounted) return;
      setState(() => _beat = (_beat + 1) % 4);
      if (_beat == 3 && widget.ready) {
        _t?.cancel();
        Future.delayed(TempoMotion.splashBeat, widget.onDone);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.reduceMotion && widget.ready) {
        _t?.cancel();
        widget.onDone();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final o = [
      for (var i = 0; i < 4; i++)
        i <= _beat ? 1.0 : (i == _beat + 1 ? .55 : .22),
    ];
    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(
        children: [
          Center(child: TempoMark(size: 72, opacities: o)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 58 + MediaQuery.of(context).padding.bottom / 2,
            child: Text(
              'tempo',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: TempoType.family,
                fontSize: 20,
                fontWeight: FontWeight.w500,
                letterSpacing: -1,
                color: c.text2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tab {
  const _Tab(this.label, this.icon);
  final String label, icon;
}

/// v3 tabs by question: how am I today, am I getting fitter, am I healthy,
/// me and my data.
const _tabs = [
  _Tab('Today', TempoIcons.today),
  _Tab('Train', TempoIcons.coach),
  _Tab('Health', TempoIcons.heart),
  _Tab('You', TempoIcons.profile),
];

/// Four tabs (Today, Train, Health, You) around the start / log button.
/// Syncs on open and on resume (the iOS fallback, since background wakes
/// are not guaranteed).
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int get _tab => shellTab.value;
  StreamSubscription<Uri?>? _widgetTaps;
  StreamSubscription<String>? _notifTaps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shellMounted = true;
    shellTab.addListener(_onTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onOpen());
    _widgetTaps = listenWidgetTaps(_openFromWidget);
    // Coach notifications: buttons change the plan, taps open Coach.
    final db = ref.read(dbProvider);
    TempoNotifications.instance.onResponse = (payload, action) =>
        handleNudgeResponse(db, payload, action);
    _notifTaps = notificationTaps.stream.listen(_openFromNotification);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      // A Live Activity left by a crash or force-quit: no session now.
      if (ref.read(liveSessionProvider) == null) {
        unawaited(WorkoutPresence.endStale());
      }
      unawaited(
        repairLiveZones(db)
            .catchError((Object e) => debugPrint('live zones repair: $e')),
      );
      TempoNotifications.instance
          .launchTarget()
          .then((t) {
            if (t != null) _openFromNotification(t);
          })
          .catchError((Object _) {});
    }
  }

  Future<void> _openFromNotification(String target) async {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    // Each nudge lands on the part of the day it's about: Today for the
    // call, the session and the evening; Progress for the week review.
    select(target == 'review' ? 2 : 0);
    switch (target) {
      case 'workouts':
        await push(context, const WorkoutsScreen());
      case 'review':
        await push(context, const WeeklyReviewScreen());
      case 'journal':
        await push(context, const JournalScreen(standalone: true));
      case 'workout':
        // The ongoing workout's notification or Live Activity.
        if (ref.read(liveSessionProvider) != null) {
          await present(context, const LiveWorkoutScreen());
        }
      case 'start':
        // Today's session as planned now — the evening version if it was
        // moved or rescued — started guided.
        final t = await ref.read(todayProvider.future);
        if (!mounted) return;
        final plan = t.plan;
        await openLive(
          context,
          ref,
          plan: plan == null || plan.isRest ? null : plan,
        );
    }
  }

  void _onTab() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    shellTab.removeListener(_onTab);
    shellMounted = false;
    _widgetTaps?.cancel();
    _notifTaps?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Home-screen widget tap: Today tab, then the matching detail screen.
  void _openFromWidget(String target) {
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (target == 'coach' || target == 'start' || target == 'workout') {
      _openFromNotification(target);
      return;
    }
    select(0);
    final Widget? screen = switch (target) {
      'recovery' => const RecoveryScreen(),
      'strain' => const StrainScreen(),
      'sleep' => const SleepScreen(),
      _ => null,
    };
    if (screen != null) push(context, screen);
  }

  /// Android: ask to be left out of battery optimisation, which can stop
  /// overnight syncs. Asked again after 14 days while still restricted,
  /// three times at most (0.14.0); You → Sync health asks any time.
  Future<void> _askBatteryOnce() async {
    final db = ref.read(dbProvider);
    final source = await loadDataSource(db);
    // iOS: keep Apple Health's new-data wake-up in step with the source.
    await HealthDelivery.setEnabled(source == DataSource.appleHealth);
    final healthConnect = source == DataSource.healthConnect;
    if (!healthConnect && (await db.setting(deviceIdKey) ?? '').isEmpty) {
      return;
    }
    if (await BackgroundGuard.batteryExempt) return;
    if (!batteryAskDue(
      asked: await db.setting(Keys.batteryPrompted) == '1',
      count: int.tryParse(await db.setting(Keys.batteryPromptCount) ?? ''),
      at: DateTime.tryParse(await db.setting(Keys.batteryPromptedAt) ?? ''),
      now: DateTime.now(),
    )) {
      return;
    }
    final count =
        int.tryParse(await db.setting(Keys.batteryPromptCount) ?? '') ??
        (await db.setting(Keys.batteryPrompted) == '1' ? 1 : 0);
    await db.putSetting(Keys.batteryPrompted, '1');
    await db.putSetting(Keys.batteryPromptCount, '${count + 1}');
    await db.putSetting(
      Keys.batteryPromptedAt,
      DateTime.now().toIso8601String(),
    );
    if (!mounted) return;
    final ok = await confirmSheet(
      context,
      title: 'Keep syncing overnight?',
      body: healthConnect
          ? 'Android’s battery optimisation can stop Tempo reading Health Connect in the background, so mornings start with old data. Allow Tempo to run in the background?'
          : 'Android’s battery optimisation can stop Tempo syncing in the background, so mornings start with old data. Allow Tempo to run in the background?',
      action: 'Allow',
    );
    if (ok) await BackgroundGuard.requestBatteryExemption();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _markOpened();
      _sync();
      // Rebuild the pending set even if the sync can't reach the band.
      unawaited(rescheduleNotifications(ref.read(dbProvider)));
    }
  }

  /// For the come-back notification and the insight one (N2): written
  /// before notifications are rebuilt, so neither fires while Tempo is in
  /// use.
  void _markOpened() => unawaited(
    ref
        .read(dbProvider)
        .putSetting(Keys.lastOpened, DateTime.now().toIso8601String())
        .catchError((Object _) {}),
  );

  Future<void> _onOpen() async {
    _markOpened();
    final db = ref.read(dbProvider);
    // Keep widgets, the plan and notifications current even before a sync.
    unawaited(
      ref
          .read(todayProvider.future)
          .then((t) async {
            await updateHomeWidgets(
              t,
              steps: await stepsToday(db, DateTime.now()).catchError((_) => 0),
            );
            await rescheduleNotifications(db, t);
          })
          .catchError((Object _) {}),
    );
    _sync();
    unawaited(_askBatteryOnce());
  }

  void _sync() {
    final live = ref.read(liveSessionProvider);
    if (live != null && !live.timerOnly) {
      return; // the workout holds the band
    }
    ref.read(syncProvider.notifier).syncNow();
  }

  void select(int i) {
    if (i != _tab) TempoHaptics.selection();
    shellTab.value = i;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bottom = MediaQuery.of(context).padding.bottom;
    final live = ref.watch(liveSessionProvider);
    // Success haptic once a day when strain enters today's target range.
    ref.listen(todayProvider, (prev, next) {
      final t = next.value;
      if (t == null || t.target.cap || t.target.general) return;
      if (!t.target.contains(t.strain)) return;
      final db = ref.read(dbProvider);
      final key = '${t.day.year}-${t.day.month}-${t.day.day}';
      db.setting(Keys.rangeHaptic).then((last) {
        if (last == key) return;
        TempoHaptics.success();
        db.putSetting(Keys.rangeHaptic, key);
      });
    });
    ref.listen(syncProvider, (prev, next) {
      if (next.message != null && prev?.message != next.message) {
        showTempoToast(
          context,
          next.message!,
          action: _tab == 0 ? null : 'View',
          onAction: () => select(0),
        );
        ref.read(syncProvider.notifier).clearMessage();
      }
    });
    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(
        children: [
          // Tempo Air: pages run to the bottom edge and the tab bar floats
          // over them, so each page's bottom inset makes room for the pill.
          Positioned.fill(
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: MediaQuery.of(context).padding
                    .copyWith(bottom: bottom + _navClearance),
              ),
              child: IndexedStack(
                index: _tab,
                children: [
                  TodayScreen(onTab: select),
                  const CoachScreen(),
                  const TrendsScreen(tab: true),
                  const SettingsScreen(),
                ],
              ),
            ),
          ),
          if (live != null && live.phase != LivePhase.ended)
            Positioned(
              left: 20,
              right: 20,
              bottom: _navClearance + bottom + 4,
              child: _LivePill(state: live),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: bottom + (bottom > 0 ? 4 : 14),
            child: _NavBar(
              tab: _tab,
              onTab: select,
              onAdd: () {
                TempoHaptics.light();
                showStartSheet(context, ref);
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Room the floating tab bar takes above the system inset.
const double _navClearance = 84;

/// Tempo Air's tab bar: a dark pill floating over the page, labelled tabs
/// around a white rounded-square start / log button.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.tab, required this.onTab, required this.onAdd});
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFFFFFFF);
    const dim = Color(0x8CFFFFFF);
    Widget item(int i) {
      final t = _tabs[i];
      final on = i == tab;
      return Expanded(
        child: Pressable(
          label: t.label,
          selected: on,
          onTap: () => onTab(i),
          child: SizedBox(
            height: 64,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TempoIcon(t.icon, size: 22, color: on ? ink : dim),
                const SizedBox(height: 3),
                Text(
                  t.label,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: TempoType.family,
                    fontSize: 10,
                    height: 1.2,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                    letterSpacing: .1,
                    color: on ? ink : dim,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(34),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: const Color(0xE6121417),
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: const Color(0x1FFFFFFF)),
          ),
          child: Row(
            children: [
              item(0),
              item(1),
              Expanded(
                child: Center(
                  child: Pressable(
                    label: 'Start or log',
                    onTap: onAdd,
                    // The one solid white thing in the bar.
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: ink,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      alignment: Alignment.center,
                      child: const TempoIcon(
                        TempoIcons.plus,
                        size: 22,
                        color: Color(0xFF121417),
                        stroke: 2.4,
                      ),
                    ),
                  ),
                ),
              ),
              item(2),
              item(3),
            ],
          ),
        ),
      ),
    );
  }
}

/// A running workout, minimised: tap to reopen.
class _LivePill extends ConsumerWidget {
  const _LivePill({required this.state});
  final LiveState state;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final z = state.zone;
    return Pressable(
      label: 'Return to workout',
      onTap: () => present(context, const LiveWorkoutScreen()),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: c.surface3,
          borderRadius: BorderRadius.circular(TempoRadii.pill),
          boxShadow: c.shadowFloat,
        ),
        child: Row(
          children: [
            if (z > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: context.s.zoneColor(z),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Z$z',
                  style: TempoType.label.c(context.s.onZone(z)),
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                state.phase == LivePhase.paused
                    ? 'Paused · ${state.title}'
                    : '${state.bpm ?? '—'} bpm · ${state.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TempoType.label.c(c.text1).tnum,
              ),
            ),
            TempoIcon(TempoIcons.chevron, size: 16, color: c.text3, stroke: 2),
          ],
        ),
      ),
    );
  }
}
