@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/demo.dart';
import 'package:tempo/src/core/health_sync.dart';
import 'package:tempo/src/screens/coach.dart';
import 'package:tempo/src/screens/journal.dart';
import 'package:tempo/src/screens/longevity.dart';
import 'package:tempo/src/screens/recovery.dart';
import 'package:tempo/src/screens/sleep.dart';
import 'package:tempo/src/screens/strain.dart';
import 'package:tempo/src/screens/stress.dart';
import 'package:tempo/src/screens/today.dart';
import 'package:tempo/src/screens/trends.dart';
import 'package:tempo/src/screens/weekly_review.dart';
import 'package:tempo/src/screens/workout_detail.dart';

import 'support/harness.dart';
import 'support/seed.dart';

/// Screens for the landing page, rendered from demo mode's data.
/// Not part of the normal suite: run with
///   flutter test --run-skipped -t shots test/marketing_shots_test.dart
/// and set SHOTS_DIR to where the PNGs should go.
void main() {
  setUpAll(loadFonts);
  final out = Platform.environment['SHOTS_DIR'] ?? 'build/shots';

  final screens = <String, Widget Function()>{
    'today': () => const TodayScreen(),
    'plan': () => const CoachScreen(standalone: true),
    'workout': () => const WorkoutDetailScreen(),
    'recovery': () => const RecoveryScreen(),
    'strain': () => const StrainScreen(),
    'sleep': () => const SleepScreen(),
    'stress': () => const StressScreen(),
    'progress': () => const TrendsScreen(tab: true),
    'longevity': () => const LongevityScreen(),
    'journal': () => const JournalScreen(),
    'week': () => const WeeklyReviewScreen(),
    'today-evening': () => const TodayScreen(),
    'strain-evening': () => const StrainScreen(),
  };

  for (final b in Brightness.values) {
    for (final e in screens.entries) {
      testWidgets(
        '${e.key} (${b.name})',
        (t) async {
          final db = (await t.runAsync(() async {
            final db = TempoDb(NativeDatabase.memory());
            await seedDemo(db);
            await HealthSyncService(
              db,
              reader: DemoHealthReader(apple: true),
              useLock: false,
            ).run();
            return db;
          }))!;
          t.view.physicalSize = const Size(390 * 3, 844 * 3);
          t.view.devicePixelRatio = 3;
          addTearDown(t.view.reset);
          testHour = e.key.endsWith('-evening') ? 19 : 9;
          addTearDown(() => testHour = 9);
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: harness(db, e.value(), b: b),
            ),
          );
          await settle(t, frames: 40);
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final bytes = (await t.runAsync(() async {
            final img = await boundary.toImage(pixelRatio: 3);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            return data!.buffer.asUint8List();
          }))!;
          File('$out/${e.key}-${b.name}.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes);
          await teardown(t, db);
        },
        skip: true,
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }
  }
}
