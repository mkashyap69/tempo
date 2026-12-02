import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scoring/scoring.dart' as sc;
import 'package:store/store.dart';
import 'package:tempo/src/core/checkups.dart';
import 'package:tempo/src/core/coach_service.dart' show dayOf;
import 'package:tempo/src/core/focus.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/screens/checkups.dart';

import 'support/harness.dart';
import 'support/seed.dart' show loadFonts;

/// 0.18.0: check-ups and the focus review.
void main() {
  setUpAll(loadFonts);
  final today = dayOf(DateTime.now());

  test('marks and due dates', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    var rows = await loadCheckups(db);
    expect(rows, hasLength(5));
    expect(rows.every((r) => r.state == sc.CheckupState.never), isTrue);
    expect(dueCount(rows), 0);

    await markCheckup(
      db,
      sc.CheckupKind.runTest,
      day: today.subtract(const Duration(days: 100)),
    );
    await markCheckup(db, sc.CheckupKind.bodyMeasures);
    rows = await loadCheckups(db);
    final run = rows.firstWhere((r) => r.def.kind == sc.CheckupKind.runTest);
    expect(run.state, sc.CheckupState.due);
    expect(
      rows.firstWhere((r) => r.def.kind == sc.CheckupKind.bodyMeasures).state,
      sc.CheckupState.onTrack,
    );
    expect(dueCount(rows), 1);
  });

  Future<TempoDb> doneFocus() async {
    final db = TempoDb(NativeDatabase.memory());
    final plan = FocusPlan(
      kind: sc.FocusKind.strength,
      start: today.subtract(const Duration(days: 92)),
    );
    await db.putSetting(Keys.focus, jsonEncode(plan.toJson()));
    return db;
  }

  test('a focus past its end is done; 30 more days reopens it', () async {
    final db = await doneFocus();
    addTearDown(db.close);
    expect((await loadFocusView(db))!.done, isTrue);
    final r = focusReview((await loadFocusView(db))!);
    expect(r.verdict, isNot(sc.FocusVerdict.worked)); // no lifts logged
    await extendFocus(db, 30);
    final v = (await loadFocusView(db))!;
    expect(v.done, isFalse);
    expect(v.plan.lengthDays, 120);
  });

  testWidgets('Check-ups shows the review and the groups', (t) async {
    final db = await t.runAsync(doneFocus);
    await t.pumpWidget(harness(db!, const CheckupsScreen()));
    await settle(t);
    expect(find.byKey(const ValueKey('focus-review')), findsOneWidget);
    expect(find.byKey(const ValueKey('focus-extend')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('focus-extend')));
    await settle(t);
    expect(find.byKey(const ValueKey('focus-review')), findsNothing);
    await t.dragUntilVisible(
      find.text('Blood test'),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    expect(find.text('Blood test'), findsOneWidget);
    await teardown(t, db);
  });
}
