import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store/store.dart';
import 'package:tempo/src/core/profile.dart';
import 'package:tempo/src/screens/coach_settings.dart';
import 'package:tempo/src/screens/settings.dart';

import 'support/harness.dart';
import 'support/health_fake.dart';
import 'support/seed.dart';

/// 0.20.0: You regrouped for v3, quiet hours and the notification preview.
void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester t, TempoDb db, Widget w) async {
    t.view.physicalSize = const Size(390, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(harness(db, w));
    await settle(t);
  }

  testWidgets('You on Health: profile, search, six categories, no band', (
    t,
  ) async {
    final db = (await t.runAsync(() => healthDb(nights: 20)))!;
    await show(t, db, const SettingsScreen());
    expect(find.byKey(const ValueKey('you-profile')), findsOneWidget);
    expect(find.byKey(const ValueKey('you-search')), findsOneWidget);
    for (final g in [
      'You and goals',
      'Training',
      'Coach and reminders',
      'Health data',
      'Privacy and backups',
      'Help and app',
    ]) {
      expect(find.text(g), findsOneWidget, reason: g);
    }
    // The rows live a level down, in their category's page.
    expect(find.text('Week template'), findsNothing);
    final pages = {
      YouSection.goals: ['Goal', 'Your focus', 'Seasons', 'Food targets'],
      YouSection.training: ['Week template', 'Race time for paces', 'Pause'],
      YouSection.coach: [
        'Notifications and quiet hours',
        'Check-in questions',
        'Weather on Today',
      ],
      YouSection.data: ['Data source', 'Background sync', 'Check-ups'],
      YouSection.privacy: ['Privacy and network calls', 'Backups', 'Export'],
      YouSection.help: ['How Tempo works', 'Send feedback', 'Appearance'],
    };
    for (final e in pages.entries) {
      await t.tap(find.byKey(ValueKey('you-cat-${e.key.name}')));
      await settle(t);
      expect(find.byKey(ValueKey('you-${e.key.name}')), findsOneWidget);
      for (final r in e.value) {
        expect(find.text(r), findsOneWidget, reason: r);
      }
      // Band settings only with the band.
      expect(find.byKey(const ValueKey('you-band')), findsNothing);
      Navigator.of(t.element(find.text(e.value.first))).pop();
      await settle(t);
    }
    expect(find.text('1 a day · Bedtime to wake'), findsNothing);

    // Search finds a row by name, wherever it lives.
    await t.enterText(find.byKey(const ValueKey('you-search')), 'quiet');
    await settle(t);
    expect(find.text('Notifications and quiet hours'), findsOneWidget);
    expect(find.text('Training'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('you-search')), '');
    await settle(t);

    await t.tap(find.byKey(const ValueKey('you-profile')));
    await settle(t);
    expect(find.text('About you'), findsWidgets);
    expect(find.text('Max heart rate'), findsOneWidget);
    expect(find.text('Units'), findsOneWidget);
    await teardown(t, db);
  });

  testWidgets('You with the band: Band settings is its own page', (t) async {
    final db = (await t.runAsync(() => seededDb(days: 20)))!;
    await show(t, db, const SettingsScreen(section: YouSection.data));
    expect(find.byKey(const ValueKey('you-band')), findsOneWidget);
    expect(find.text('Re-pair or change band'), findsOneWidget);
    expect(find.text('Sleep detection'), findsNothing);
    await t.tap(find.byKey(const ValueKey('you-band')));
    await settle(t);
    expect(find.text('Sleep detection'), findsOneWidget);
    expect(find.text('Worn on'), findsOneWidget);
    await teardown(t, db);
  });

  testWidgets('quiet hours and the morning preview', (t) async {
    final db = (await t.runAsync(() => seededDb(days: 20)))!;
    await t.runAsync(() => db.putSetting(Keys.quietHours, '22:30-06:30'));
    await show(t, db, const CoachSettingsScreen());
    expect(find.text('Coach and notifications'), findsOneWidget);
    expect(find.byKey(const ValueKey('notif-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('quiet-hours')), findsOneWidget);
    expect(find.text('10:30 pm – 6:30 am'), findsOneWidget);
    await teardown(t, db);
  });

  test('parseQuietHours', () {
    expect(parseQuietHours('22:30-06:30'), (1350, 390));
    expect(parseQuietHours(null), isNull);
    expect(parseQuietHours('nope'), isNull);
    expect(parseQuietHours('22:00-22:00'), isNull);
    expect(quietLabel(null), 'Bedtime to wake');
  });
}
