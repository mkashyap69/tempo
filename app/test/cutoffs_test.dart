import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/coach_service.dart' show dayOf;
import 'package:tempo/src/core/journal.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/screens/cutoffs.dart';

import 'support/harness.dart';
import 'support/seed.dart' show loadFonts;

/// 0.19.0: cut-offs tested on you.
void main() {
  setUpAll(loadFonts);
  final today = dayOf(DateTime.now());

  test('a saved journal list gets the late-meal entry once', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    await db.putSetting(Keys.journalEntries, jsonEncode(['alcohol']));
    expect((await loadJournalConfig(db)).enabled, contains('auto_late_meal'));
    await setEntryEnabled(db, 'auto_late_meal', false);
    expect(
      (await loadJournalConfig(db)).enabled,
      isNot(contains('auto_late_meal')),
    );
  });

  test('the logged last meal feeds auto_late_meal', () async {
    final db = TempoDb(NativeDatabase.memory());
    addTearDown(db.close);
    final day = today.subtract(const Duration(days: 1));
    await db.upsertScore(
      DailyScoresCompanion.insert(
        date: dateKey(today),
        strain: 5,
        trimp: 40,
        hrMax: 190,
        calibrating: false,
        algoVersion: 13,
        sleepStart: Value(toTs(day.add(const Duration(hours: 23)))),
        sleepEnd: Value(toTs(today.add(const Duration(hours: 7)))),
      ),
    );
    await db
        .into(db.journal)
        .insert(
          JournalCompanion.insert(
            date: dateKey(day),
            tag: 'last_meal',
            value: true,
            amount: const Value(21 * 60 + 30),
          ),
        );
    final f = await autoFactsFor(db, day);
    expect(f.lastMeal, day.add(const Duration(hours: 21, minutes: 30)));
  });

  testWidgets('the card shows times against the cut-offs', (t) async {
    final db = TempoDb(NativeDatabase.memory());
    await t.pumpWidget(
      harness(
        db,
        const Scaffold(
          body: SingleChildScrollView(
            child: CutoffsCard(
              amounts: {'last_caffeine': 15 * 60.0, 'last_meal': 19 * 60.0},
            ),
          ),
        ),
      ),
    );
    await settle(t);
    expect(find.byKey(const ValueKey('cutoffs')), findsOneWidget);
    expect(find.textContaining('After your cut-off of'), findsOneWidget);
    expect(find.textContaining('Before your cut-off of'), findsOneWidget);
    expect(find.text('What your data says'), findsOneWidget);
    await teardown(t, db);
  });
}
