import Foundation
import Observation

/// Single source of truth for the UI. Owns the bike connection, the FTMS broadcast,
/// the Health workout and the Live Activity.
@MainActor
@Observable
final class RideModel {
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

    @ObservationIgnored private let bike = BikeCentral()
    @ObservationIgnored private let ftms = FTMSPeripheral()
    @ObservationIgnored private let health = HealthRecorder()
    @ObservationIgnored private let liveActivity = LiveActivityController()

    // Crank data for Cycling Power (same approach as qdomyos-zwift inspirebike.cpp).
    @ObservationIgnored private var crankRevolutions: UInt16 = 0
    @ObservationIgnored private var lastCrankEventTime: UInt16 = 0
    @ObservationIgnored private var lastSampleAt: Date?

    // Amounts not yet sent to Health.
    @ObservationIgnored private var pendingDistanceKm = 0.0
    @ObservationIgnored private var pendingKcal = 0.0
    @ObservationIgnored private var lastHealthFlush = Date.distantPast

    init() {
        let saved = UserDefaults.standard.double(forKey: "weightKg")
        weightKg = saved > 0 ? saved : 75

        bike.onState = { [weak self] state in
            self?.bikeState = state
            if case .connected = state {} else { self?.clearLiveMetrics() }
        }
        bike.onSample = { [weak self] sample in self?.ingest(sample, at: Date()) }
        bike.onDiscovered = { [weak self] device in self?.nearbyDevices[device.id] = device }
        ftms.onSubscribersChanged = { [weak self] connected in self?.appConnected = connected }
        ftms.dataProvider = { [weak self] in
            guard let self else { return BroadcastData(speedKmh: 0, cadence: 0, resistance: 0, watts: 0,
                                                       crankRevolutions: 0, lastCrankEventTime: 0) }
            return BroadcastData(speedKmh: speedKmh, cadence: cadence, resistance: resistance, watts: watts,
                                 crankRevolutions: crankRevolutions, lastCrankEventTime: lastCrankEventTime)
        }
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
        guard isRiding, deltaMs >= 0, deltaMs <= 3000 else { return }
        let dKm = speedKmh / 3_600_000 * deltaMs
        let dKcal = InspireProtocol.kcal(watts: watts, weightKg: weightKg, deltaMs: deltaMs)
        distanceKm += dKm
        kcal += dKcal
        pendingDistanceKm += dKm
        pendingKcal += dKcal

        if now.timeIntervalSince(lastHealthFlush) >= 5 {
            flushHealth(at: now)
        }
        liveActivity.update(activityState)
    }

    private func clearLiveMetrics() {
        cadence = 0
        watts = 0
        speedKmh = 0
        lastSampleAt = nil
    }

    private func flushHealth(at now: Date) {
        health.add(watts: watts, cadence: cadence, speedKmh: speedKmh,
                   distanceKm: pendingDistanceKm, kcal: pendingKcal, at: now)
        pendingDistanceKm = 0
        pendingKcal = 0
        lastHealthFlush = now
    }

    private var activityState: RideAttributes.ContentState {
        .init(watts: watts, cadence: cadence, resistance: resistance, speedKmh: speedKmh, distanceKm: distanceKm)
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
        liveActivity.start(at: now, state: activityState)

        Task {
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
        flushHealth(at: now)
        isRiding = false
        liveActivity.end(activityState)
        Task {
            do {
                try await health.finish(at: now)
                if healthMessage == nil { healthMessage = "Ride saved to Health." }
            } catch {
                healthMessage = "Couldn't save to Health: \(error.localizedDescription)"
            }
        }
    }
}
