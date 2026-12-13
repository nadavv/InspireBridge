import Foundation
import Observation

/// Single source of truth for the UI. Owns the bike connection, the FTMS broadcast,
/// the Health workout and the Live Activity.
@MainActor
@Observable
final class RideModel {
    /// With no packet from the bike for this long, live values drop to zero so a
    /// stale reading is never shown or sent to Zwift (same 3 s as qdomyos-zwift).
    static let dataTimeout: TimeInterval = 3

    // Live metrics
    private(set) var cadence = 0
    private(set) var resistance = 0
    private(set) var watts = 0
    private(set) var speedKmh = 0.0

    // Ride totals (only while a ride is running)
    private(set) var isRiding = false
    private(set) var rideStart: Date?
    private(set) var distanceKm = 0.0
    private(set) var kcal = 0.0

    // Status
    private(set) var bikeState: BikeCentral.State = .searching
    private(set) var appConnected = false
    private(set) var healthMessage: String?
    private(set) var nearbyDevices: [UUID: BikeCentral.NearbyDevice] = [:]

    var weightKg: Double {
        didSet { UserDefaults.standard.set(weightKg, forKey: "weightKg") }
    }

    /// Stats window over other apps. Opens by itself when leaving the app.
    var floatingStatsOn: Bool {
        didSet {
            UserDefaults.standard.set(floatingStatsOn, forKey: "floatingStatsOn")
            floatingMessage = nil
            floatingStats?.setEnabled(floatingStatsOn)
            updateFloatingStats(at: Date())
        }
    }
    private(set) var floatingMessage: String?
    /// Nil when the device has no Picture in Picture (and in unit tests).
    @ObservationIgnored let floatingStats: FloatingStats?

    @ObservationIgnored private let bike: BikeCentral?
    @ObservationIgnored private let ftms: FTMSPeripheral?
    @ObservationIgnored private let health = HealthRecorder()
    @ObservationIgnored private let liveActivity: LiveActivityController?
    @ObservationIgnored private var watchdog: Timer?

    // Crank data for Cycling Power (same approach as qdomyos-zwift inspirebike.cpp).
    @ObservationIgnored private var crankRevolutions: UInt16 = 0
    @ObservationIgnored private var lastCrankEventTime: UInt16 = 0
    @ObservationIgnored private var lastSampleAt: Date?

    // Amounts not yet sent to Health.
    @ObservationIgnored private var pendingDistanceKm = 0.0
    @ObservationIgnored private var pendingKcal = 0.0
    @ObservationIgnored private var lastHealthFlush = Date.distantPast
    /// Health start/finish run one after another, so a quick Start→Stop can't
    /// finish before the workout has started.
    @ObservationIgnored private var healthTask: Task<Void, Never>?

    /// `connectHardware: false` is for unit tests: no Bluetooth, no Live Activity.
    init(connectHardware: Bool = true) {
        let saved = UserDefaults.standard.double(forKey: "weightKg")
        weightKg = saved > 0 ? saved : 75
        floatingStatsOn = UserDefaults.standard.bool(forKey: "floatingStatsOn")
        floatingStats = connectHardware && FloatingStats.isSupported ? FloatingStats() : nil
        bike = connectHardware ? BikeCentral() : nil
        ftms = connectHardware ? FTMSPeripheral() : nil
        liveActivity = connectHardware ? LiveActivityController() : nil
        guard connectHardware else { return }

        bike?.onState = { [weak self] state in
            self?.bikeState = state
            if case .connected = state {} else { self?.clearLiveMetrics() }
        }
        bike?.onSample = { [weak self] sample in self?.ingest(sample, at: Date()) }
        bike?.onDiscovered = { [weak self] device in self?.recordNearby(device) }
        ftms?.onSubscribersChanged = { [weak self] connected in self?.appConnected = connected }
        ftms?.dataProvider = { [weak self] in
            guard let self else { return BroadcastData(speedKmh: 0, cadence: 0, resistance: 0, watts: 0,
                                                       crankRevolutions: 0, lastCrankEventTime: 0) }
            return BroadcastData(speedKmh: speedKmh, cadence: cadence, resistance: resistance, watts: watts,
                                 crankRevolutions: crankRevolutions, lastCrankEventTime: lastCrankEventTime)
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkForStaleData(at: Date())
                self?.updateFloatingStats(at: Date())
            }
        }
        floatingStats?.onError = { [weak self] message in self?.floatingMessage = message }
        floatingStats?.setEnabled(floatingStatsOn)
    }

    // MARK: Samples

    func ingest(_ sample: InspireSample, at now: Date) {
        let deltaMs = lastSampleAt.map { now.timeIntervalSince($0) * 1000 } ?? -1
        lastSampleAt = now

        cadence = sample.cadence
        resistance = sample.resistance
        speedKmh = InspireProtocol.speedKmh(cadence: cadence)
        watts = InspireProtocol.watts(cadence: cadence, resistance: resistance)

        if cadence > 0 {
            crankRevolutions &+= 1
            lastCrankEventTime &+= UInt16(clamping: Int(1024.0 / (Double(cadence) / 60.0)))
        }

        // Ignore gaps over 3 s (stale data), like the original driver.
        guard isRiding, deltaMs >= 0, deltaMs <= Self.dataTimeout * 1000 else { return }
        let dKm = speedKmh / 3_600_000 * deltaMs
        let dKcal = InspireProtocol.kcal(watts: watts, weightKg: weightKg, deltaMs: deltaMs)
        distanceKm += dKm
        kcal += dKcal
        pendingDistanceKm += dKm
        pendingKcal += dKcal

        if now.timeIntervalSince(lastHealthFlush) >= 5 {
            flushHealth(at: now)
        }
        liveActivity?.update(activityState(at: now))
    }

    /// Called every second. If the bike stopped sending, zero the live values so
    /// Zwift and the lock screen don't keep showing the last reading.
    func checkForStaleData(at now: Date) {
        guard let last = lastSampleAt, now.timeIntervalSince(last) > Self.dataTimeout else { return }
        if cadence != 0 || watts != 0 || speedKmh != 0 {
            clearLiveMetrics()
        }
        // Keep the Live Activity fresh while the app is alive, so it only goes
        // stale (frozen timer) if the app itself stops running.
        if isRiding { liveActivity?.update(activityState(at: now)) }
    }

    private func clearLiveMetrics() {
        cadence = 0
        watts = 0
        speedKmh = 0
        // Keep `resistance`: the knob position is still valid.
        lastSampleAt = nil
    }

    private func updateFloatingStats(at now: Date) {
        guard floatingStatsOn else { return }
        let seconds = isRiding ? rideStart.map { max(0, Int(now.timeIntervalSince($0))) } : nil
        floatingStats?.show(.init(watts: watts, cadence: cadence, resistance: resistance, rideSeconds: seconds))
    }

    private func recordNearby(_ device: BikeCentral.NearbyDevice) {
        // Scanning reports each device many times a second; redraw at most once a second per device.
        if let previous = nearbyDevices[device.id], device.lastSeen.timeIntervalSince(previous.lastSeen) < 1 {
            return
        }
        nearbyDevices[device.id] = device
    }

    private func flushHealth(at now: Date) {
        health.add(watts: watts, cadence: cadence, speedKmh: speedKmh,
                   distanceKm: pendingDistanceKm, kcal: pendingKcal, at: now)
        pendingDistanceKm = 0
        pendingKcal = 0
        lastHealthFlush = now
    }

    private func activityState(at now: Date, endDate: Date? = nil) -> RideAttributes.ContentState {
        .init(watts: watts, cadence: cadence, resistance: resistance, speedKmh: speedKmh,
              distanceKm: distanceKm, updatedAt: now, endDate: endDate)
    }

    // MARK: Ride control

    func toggleRide() {
        if isRiding { stopRide() } else { startRide() }
    }

    private func startRide() {
        let now = Date()
        isRiding = true
        rideStart = now
        distanceKm = 0
        kcal = 0
        pendingDistanceKm = 0
        pendingKcal = 0
        lastHealthFlush = now
        healthMessage = nil
        liveActivity?.start(at: now, state: activityState(at: now))

        let previous = healthTask
        healthTask = Task {
            await previous?.value
            guard await health.requestAuthorization() else {
                healthMessage = "Health not available. The ride won't be saved."
                return
            }
            do {
                try await health.start(at: now)
            } catch {
                healthMessage = "Couldn't start Health workout: \(error.localizedDescription)"
            }
        }
    }

    private func stopRide() {
        let now = Date()
        isRiding = false
        liveActivity?.end(activityState(at: now, endDate: now))

        let starting = healthTask
        let lastDistance = pendingDistanceKm
        let lastKcal = pendingKcal
        pendingDistanceKm = 0
        pendingKcal = 0
        healthTask = Task {
            // Wait until the workout has really started, then add the final samples and save.
            await starting?.value
            guard health.isRecording else { return }
            health.add(watts: watts, cadence: cadence, speedKmh: speedKmh,
                       distanceKm: lastDistance, kcal: lastKcal, at: now)
            do {
                try await health.finish(at: now)
                healthMessage = "Ride saved to Health."
            } catch {
                healthMessage = "Couldn't save to Health: \(error.localizedDescription)"
            }
        }
    }
}
