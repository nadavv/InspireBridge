import SwiftUI

struct ContentView: View {
    @Environment(RideModel.self) private var model
    @State private var showSettings = false
    @State private var showNearby = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusRow
                    if !isBikeConnected {
                        Button("Can't find your bike? Show nearby Bluetooth devices") { showNearby = true }
                            .font(.footnote)
                    }
                    metricsGrid
                    if model.isRiding, let start = model.rideStart {
                        totals(since: start)
                    }
                    startStopButton
                    if let floating = model.floatingStats { floatingStatsCard(floating) }
                    if let message = model.healthMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    pairingHint
                }
                .padding()
            }
            .navigationTitle("Inspire Bridge")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showNearby) { NearbyDevicesView() }
        }
    }

    private func floatingStatsCard(_ floating: FloatingStats) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            Toggle("Floating stats", isOn: $model.floatingStatsOn).font(.headline)
            if model.floatingStatsOn {
                HStack(spacing: 12) {
                    FloatingStatsPreview(stats: floating)
                        .frame(width: 144, height: 81)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Opens over YouTube and other apps when you leave this app.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Open now", action: floating.openNow).font(.footnote.bold())
                    }
                }
            }
            if let message = model.floatingMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusRow: some View {
        HStack {
            StatusPill(title: bikeTitle, ok: isBikeConnected)
            StatusPill(title: model.appConnected ? "Zwift connected" : "Waiting for Zwift", ok: model.appConnected)
        }
    }

    private var isBikeConnected: Bool {
        if case .connected = model.bikeState { return true }
        return false
    }

    private var bikeTitle: String {
        switch model.bikeState {
        case .bluetoothOff: return "Bluetooth off"
        case .searching: return "Searching for bike…"
        case .connecting(let name): return "Connecting \(name)…"
        case .connected(let name): return name
        }
    }

    private var metricsGrid: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                MetricTile(label: "Power", value: "\(model.watts)", unit: "W")
                MetricTile(label: "Cadence", value: "\(model.cadence)", unit: "rpm")
            }
            GridRow {
                MetricTile(label: "Resistance", value: "\(model.resistance)", unit: "/ \(InspireProtocol.maxResistance)")
                MetricTile(label: "Speed", value: String(format: "%.1f", model.speedKmh), unit: "km/h")
            }
        }
    }

    private func totals(since start: Date) -> some View {
        HStack {
            Label { Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit() }
                icon: { Image(systemName: "timer") }
            Spacer()
            Text(String(format: "%.2f km", model.distanceKm)).monospacedDigit()
            Spacer()
            Text(String(format: "%.0f kcal", model.kcal)).monospacedDigit()
        }
        .font(.headline)
        .padding(.horizontal, 4)
    }

    private var startStopButton: some View {
        Button(action: model.toggleRide) {
            Text(model.isRiding ? "Stop ride" : "Start ride")
                .font(.title2.bold())
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(model.isRiding ? .red : .green)
    }

    private var pairingHint: some View {
        Text("Keep this app open while you pair \"\(FTMSPeripheral.advertisedName)\" in Zwift or MyWhoosh on your iPad. Once it's paired, you can lock the iPhone.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }
}

private struct StatusPill: View {
    let title: String
    let ok: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(title).font(.subheadline).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.quaternary, in: Capsule())
    }
}

private struct MetricTile: View {
    let label: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                Text(unit).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Diagnostics: everything the iPhone hears while searching, strongest signal first.
private struct NearbyDevicesView: View {
    @Environment(RideModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.nearbyDevices.values.sorted { $0.rssi > $1.rssi }) { device in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.localName ?? device.gapName ?? "(no name)").font(.headline)
                            Text("advertised: \(device.localName ?? "-")   device: \(device.gapName ?? "-")")
                            Text("services: \(device.services.isEmpty ? "-" : device.services.joined(separator: ", "))")
                            Text("signal: \(device.rssi) dBm   seen \(device.lastSeen.formatted(date: .omitted, time: .standard))")
                        }
                        .font(.caption)
                        .textSelection(.enabled)
                    }
                } footer: {
                    Text("Pedal so the bike is awake, then hold the phone next to it. The bike is usually the entry with the strongest signal (the number closest to 0).")
                }
            }
            .overlay {
                if model.nearbyDevices.isEmpty { Text("Nothing heard yet…").foregroundStyle(.secondary) }
            }
            .navigationTitle("Nearby devices")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct SettingsView: View {
    @Environment(RideModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $model.weightKg, in: 30...200, step: 1) {
                        Text("Weight: \(Int(model.weightKg)) kg")
                    }
                } footer: {
                    Text("Used to estimate calories.")
                }
                Section {
                    Text("Power and speed are estimates calculated from cadence and resistance. The Inspire bike doesn't measure them.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
