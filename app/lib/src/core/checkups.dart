import 'dart:convert';

import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart' as st;

import 'coach_service.dart' show dayOf;
import 'longevity_service.dart' show loadLabs;
import 'profile.dart';

/// One check-up as the screen shows it.
final class CheckupRow {
  const CheckupRow(this.def, this.last, this.due, this.state, {this.auto});
  final sc.CheckupDef def;
  final DateTime? last, due;
  final sc.CheckupState state;

  /// Where the date came from when Tempo read it ("from Blood markers").
  final String? auto;
}

Future<Map<String, DateTime>> _marks(st.TempoDb db) async {
  try {
    final j = jsonDecode(
      await db.setting(Keys.checkups) ?? '{}',
    ) as Map<String, dynamic>;
    return {
      for (final e in j.entries)
        e.key: ?DateTime.tryParse('${e.value}'),
    };
  } on Object {
    return {};
  }
}

/// Marks [k] done on [day] (today by default).
Future<void> markCheckup(
  st.TempoDb db,
  sc.CheckupKind k, {
  DateTime? day,
}) async {
  final m = await _marks(db);
  m[k.name] = dayOf(day ?? DateTime.now());
  await db.putSetting(
    Keys.checkups,
    jsonEncode({for (final e in m.entries) e.key: st.dateKey(e.value)}),
  );
}

/// Every check-up with its last date: the blood test from Blood markers,
/// the rest as you marked them. Due first.
Future<List<CheckupRow>> loadCheckups(st.TempoDb db, {DateTime? now}) async {
  final today = dayOf(now ?? DateTime.now());
  final marks = await _marks(db);
  final labs = await loadLabs(db);
  final rows = <CheckupRow>[];
  for (final d in sc.checkupDefs) {
    DateTime? last = marks[d.kind.name];
    String? auto;
    if (d.kind == sc.CheckupKind.blood && labs.isNotEmpty) {
      final l = dayOf(labs.first.date);
      if (last == null || l.isAfter(last)) {
        last = l;
        auto = 'from Blood markers';
      }
    }
    final s = sc.checkupStatus(d.kind, last, today);
    rows.add(CheckupRow(d, last, s.due, s.state, auto: auto));
  }
  return rows;
}

/// How many are due now (never-done ones don't count; they're optional
/// until you start).
int dueCount(List<CheckupRow> rows) =>
    rows.where((r) => r.state == sc.CheckupState.due).length;
