import Flutter
import HealthKit
import UIKit

/// Apple Health wakes Tempo when it has new data (0.14.0).
///
/// `HKObserverQuery` per type plus `enableBackgroundDelivery`: iOS launches
/// or resumes Tempo in the background when sleep, a workout, heart rate or
/// steps are written. Each wake-up starts a headless Flutter engine on
/// `healthDeliveryMain` (lib/src/core/background.dart), which reads Health
/// as the background sync does and calls `done` on
/// `tempo/health_delivery_run`. The observer's completion handler is called
/// then, or after 25 s, whichever is first; HealthKit backs off an app that
/// never calls it.
///
/// Observers must be set up during launch to get deliveries, so whether
/// they're on is kept in UserDefaults (Dart sets it through
/// `tempo/health_delivery` when the source is Apple Health).
///
/// TODO(verify) on a real iPhone: delivery frequency per type, and that data
/// written while the phone is locked arrives after unlock.
final class HealthDelivery {
  static let shared = HealthDelivery()

  private let store = HKHealthStore()
  private let enabledKey = "tempo.healthDelivery.enabled"
  private let lastRunKey = "tempo.healthDelivery.lastRun"
  /// Wake-ups closer together than this share the last run's read.
  private let minGap: TimeInterval = 10 * 60
  private let budget: TimeInterval = 25

  private var queries: [HKObserverQuery] = []
  private var engine: FlutterEngine?
  private var waiting: [HKObserverQueryCompletionHandler] = []
  private var task: UIBackgroundTaskIdentifier = .invalid

  /// Sleep and workouts as soon as they land (they move the morning's
  /// numbers); the rest at most hourly (steps can't be faster anyway).
  private var types: [(HKSampleType, HKUpdateFrequency)] {
    var t: [(HKSampleType, HKUpdateFrequency)] = []
    if let s = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { t.append((s, .immediate)) }
    t.append((HKObjectType.workoutType(), .immediate))
    for id in [
      HKQuantityTypeIdentifier.restingHeartRate, .heartRateVariabilitySDNN, .heartRate, .stepCount,
    ] {
      if let q = HKObjectType.quantityType(forIdentifier: id) { t.append((q, .hourly)) }
    }
    return t
  }

  var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

  /// At launch: back on if Dart turned it on before.
  func startIfEnabled() {
    if enabled { start() }
  }

  func setEnabled(_ on: Bool) {
    UserDefaults.standard.set(on, forKey: enabledKey)
    if on {
      start()
    } else {
      stop()
    }
  }

  private func start() {
    guard HKHealthStore.isHealthDataAvailable(), queries.isEmpty else { return }
    for (type, frequency) in types {
      let q = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
        guard let self = self, error == nil else {
          completion()
          return
        }
        DispatchQueue.main.async { self.fire(completion) }
      }
      store.execute(q)
      queries.append(q)
      store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
    }
  }

  private func stop() {
    for q in queries { store.stop(q) }
    queries.removeAll()
    store.disableAllBackgroundDelivery { _, _ in }
  }

  /// On the main queue.
  private func fire(_ completion: @escaping HKObserverQueryCompletionHandler) {
    // Open: the app syncs on its own when it comes forward.
    if UIApplication.shared.applicationState == .active {
      completion()
      return
    }
    // A read is running: this wake-up rides on it.
    if engine != nil {
      waiting.append(completion)
      return
    }
    let now = Date().timeIntervalSince1970
    if now - UserDefaults.standard.double(forKey: lastRunKey) < minGap {
      completion()
      return
    }
    UserDefaults.standard.set(now, forKey: lastRunKey)
    waiting.append(completion)
    task = UIApplication.shared.beginBackgroundTask(withName: "tempo.health") { [weak self] in
      self?.finish()
    }
    let e = FlutterEngine(name: "tempo.health", project: nil, allowHeadlessExecution: true)
    let channel = FlutterMethodChannel(
      name: "tempo/health_delivery_run", binaryMessenger: e.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      result(nil)
      if call.method == "done" { self?.finish() }
    }
    engine = e
    guard
      e.run(
        withEntrypoint: "healthDeliveryMain",
        libraryURI: "package:tempo/src/core/background.dart")
    else {
      finish()
      return
    }
    GeneratedPluginRegistrant.register(with: e)
    DispatchQueue.main.asyncAfter(deadline: .now() + budget) { [weak self, weak e] in
      // Only the engine this timer was set for.
      if let e = e, self?.engine === e { self?.finish() }
    }
  }

  private func finish() {
    engine?.destroyContext()
    engine = nil
    let done = waiting
    waiting.removeAll()
    for c in done { c() }
    if task != .invalid {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
}

/// `tempo/health_delivery` (lib/src/core/health_delivery.dart).
enum HealthDeliveryChannel {
  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "TempoHealthDelivery") else { return }
    let channel = FlutterMethodChannel(
      name: "tempo/health_delivery", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "enable":
        HealthDelivery.shared.setEnabled(true)
        result(nil)
      case "disable":
        HealthDelivery.shared.setEnabled(false)
        result(nil)
      case "enabled":
        result(HealthDelivery.shared.enabled)
      case "refreshStatus":
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: result("available")
        case .denied: result("denied")
        case .restricted: result("restricted")
        @unknown default: result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
