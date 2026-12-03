import Foundation
import HealthKit

/// Records one indoor cycling workout in Apple Health.
final class HealthRecorder {
    private let store = HKHealthStore()
    private var builder: HKWorkoutBuilder?
    private var lastFlush: Date?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    /// True between a successful `start` and `finish`.
    var isRecording: Bool { builder != nil }

    private var shareTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.cyclingPower),
            HKQuantityType(.cyclingCadence),
            HKQuantityType(.cyclingSpeed),
            HKQuantityType(.distanceCycling),
            HKQuantityType(.activeEnergyBurned),
        ]
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: [])
            return true
        } catch {
            return false
        }
    }

    func start(at date: Date) async throws {
        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: date)
        self.builder = builder
        lastFlush = date
    }

    /// Adds samples for the interval since the last call. `distanceKm` and `kcal`
    /// are the amounts gained during that interval.
    func add(watts: Int, cadence: Int, speedKmh: Double, distanceKm: Double, kcal: Double, at now: Date) {
        guard let builder, let from = lastFlush, now > from else { return }
        lastFlush = now
        func sample(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double) -> HKQuantitySample {
            HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: value),
                             start: from, end: now)
        }
        var samples = [
            sample(.cyclingPower, .watt(), Double(watts)),
            sample(.cyclingCadence, .count().unitDivided(by: .minute()), Double(cadence)),
            sample(.cyclingSpeed, .meter().unitDivided(by: .second()), speedKmh / 3.6),
        ]
        if distanceKm > 0 { samples.append(sample(.distanceCycling, .meter(), distanceKm * 1000)) }
        if kcal > 0 { samples.append(sample(.activeEnergyBurned, .kilocalorie(), kcal)) }
        builder.add(samples) { _, _ in }
    }

    func finish(at date: Date) async throws {
        guard let builder else { return }
        self.builder = nil
        try await builder.endCollection(at: date)
        _ = try await builder.finishWorkout()
    }
}
