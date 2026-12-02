import 'dart:convert';

import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import 'today.dart' show TodayData;

int _clock(DateTime t) => t.hour * 60 + t.minute;

/// Last night as the rough-night rule reads it, from Today's numbers.
bool roughNightFor(TodayData t) {
  final s = t.score;
  if (s == null || t.stale || t.calibrating) return false;
  return sc.isRoughNight(
    sleptHours: s.sleptHours,
    needHours: s.needHours,
    bedtime: s.sleepStart == null ? null : _clock(st.fromTs(s.sleepStart!)),
    usualBed: t.usualBedMinute,
  );
}

/// Today's steps (0.17.0), or null when last night wasn't rough.
List<sc.RoughStep>? roughPlanFor(TodayData t) {
  if (!roughNightFor(t)) return null;
  final s = t.score!;
  return sc.roughNightPlan(
    usualWake: t.usualWakeMinute ?? t.wakeMinute,
    usualBed: t.usualBedMinute ?? t.bedtimeMinute % 1440,
    wokeAt: s.sleepEnd == null ? null : _clock(st.fromTs(s.sleepEnd!)),
  );
}

/// When today's nap nudge fires, or null.
DateTime? napAtFor(TodayData t) {
  if (!roughNightFor(t)) return null;
  final m = sc.napMinute(t.usualWakeMinute ?? t.wakeMinute);
  return DateTime(t.day.year, t.day.month, t.day.day, 0, m);
}

String _key(DateTime day) => 'rough_ticks_${st.dateKey(day)}';

Future<Set<String>> loadRoughTicks(st.TempoDb db, DateTime day) async {
  try {
    return ((jsonDecode(
      await db.setting(_key(day)) ?? '[]',
    ) as List).cast<String>()).toSet();
  } on Object {
    return {};
  }
}

Future<void> tickRough(st.TempoDb db, DateTime day, String id, bool on) async {
  final s = await loadRoughTicks(db, day);
  on ? s.add(id) : s.remove(id);
  await db.putSetting(_key(day), jsonEncode(s.toList()));
}
