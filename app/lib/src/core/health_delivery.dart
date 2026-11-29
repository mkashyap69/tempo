import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// iOS: HealthKit wakes Tempo when Apple Health gets new sleep, workouts,
/// heart rate or steps (`HKObserverQuery` + background delivery), and a
/// headless run of [healthDeliveryMain] reads it. Native side:
/// ios/Runner/HealthDelivery.swift. Android has no such thing; the hourly
/// WorkManager run is all there is.
///
/// TODO(verify) on a real iPhone: how often deliveries arrive, and that a
/// delivery for data written while the phone was locked arrives after
/// unlock (Health is unreadable while locked).
abstract final class HealthDelivery {
  static const _ch = MethodChannel('tempo/health_delivery');

  /// On for Apple Health as the source, off otherwise. Remembered natively
  /// so the observers are back at every launch, before Dart runs.
  static Future<void> setEnabled(bool on) async {
    if (!Platform.isIOS) return;
    try {
      await _ch.invokeMethod<void>(on ? 'enable' : 'disable');
    } catch (_) {}
  }

  /// iOS's Background App Refresh for Tempo: true on, false off (by the
  /// user, Low Power Mode or a restriction), null where it doesn't apply.
  static Future<bool?> backgroundRefresh() async {
    if (!Platform.isIOS) return null;
    try {
      final s = await _ch.invokeMethod<String>('refreshStatus');
      return s == null ? null : s == 'available';
    } catch (_) {
      return null;
    }
  }

  /// Whether the observers are running (iOS, Apple Health as the source).
  static Future<bool> get enabled async {
    if (!Platform.isIOS) return false;
    try {
      return await _ch.invokeMethod<bool>('enabled') ?? false;
    } catch (_) {
      return false;
    }
  }
}
