import SwiftUI
import CoreBluetooth

struct BatterySettings: View {
    @ObservedObject var radio: Radio
    let item: BatteryRecord
    @Binding var ampLimit: Int
    @AppStorage("extraWideCover") private var extraWideCover = false
    @AppStorage("settingsInHeader") private var settingsInHeader = true
    @State private var rating = ""
    @State private var limitEntry = ""
    @AppStorage("useCelsius") private var celsius = false
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    private struct LimitChange: Identifiable {
        let id = UUID()
        let watts: Int
        let previous: Int
        let session: ObjectIdentifier
        let expires: Date
    }
    @State private var limitChange: LimitChange?
    @Environment(\.scenePhase) private var phase
    private var device: CBPeripheral? {
        radio.active?.identifier == item.id ? radio.active : nil
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Battery name",text:$name).textInputAutocapitalization(.words)
                        .autocorrectionDisabled().onChange(of:name) { _,v in
                            if v.count > 40 { name = String(v.prefix(40)) }
                        }
                } header: { Text("Battery name") } footer: { Text("Saved on this iPhone · Up to 40 characters") }
                ReadingSettings(id:item.id,points:radio.logs[item.id] ?? []).id(item.id)
                Section {
                    Toggle("Record every 5 seconds",isOn:$radio.auto)
                    Button { radio.request() } label: {
                        Label(radio.waiting ? "Reading…" : "Refresh now",systemImage:"arrow.clockwise")
                    }.disabled(radio.waiting)
                } header: { Text("Live readings") } footer: {
                    Text("Connect to refresh or record. iOS may pause background readings while locked.")
                }.disabled(device == nil || !radio.available || radio.capturing)
                ThemeSettings(id:item.id,brand:item.brand).id(item.id)
                Section("Display") {
                    Toggle("Extra Wide Cover Screen",isOn:$extraWideCover)
                    Text("Extend the dashboard below the status icons for all batteries. Settings and Add stay at the top in portrait on the cover screen.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Toggle("Settings in Header",isOn:$settingsInHeader)
                    Text("Applies to all batteries. Turn off to restore the original settings button and spacing.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Picker("Temperature",selection:$celsius) {
                        Text("Fahrenheit °F").tag(false)
                        Text("Celsius °C").tag(true)
                    }.pickerStyle(.segmented)
                }
                if item.brand == .redodo { HeatingSettings(id:item.id,celsius:celsius) }
                if item.brand == .anker {
                    Section("AC charging limit") {
                        TimelineView(.periodic(from:.now,by:1)) { tick in
                            let live = device != nil && phase == .active && radio.available &&
                                (0...10).contains(tick.date.timeIntervalSince(radio.station?.date ?? .distantPast))
                            let current = live ? radio.station?.chargeLimit : nil
                            VStack(spacing:10) {
                                HStack(spacing:6) {
                                    ForEach(StationReading.chargeLimits,id:\.self) { watts in
                                        Button {
                                            guard let current else { return }
                                            limitChange = LimitChange(watts:watts,previous:current,session:radio.stationSession,expires:Date().addingTimeInterval(12))
                                        } label: {
                                            Text(String(watts) + " W").font(.subheadline.bold())
                                                .lineLimit(1).minimumScaleFactor(0.7)
                                                .frame(maxWidth:.infinity,minHeight:44)
                                                .foregroundStyle(current == watts ? Color.black : Color.accentColor)
                                                .background(Color.accentColor.opacity(current == watts ? 1 : 0.12),in:RoundedRectangle(cornerRadius:10))
                                        }.buttonStyle(.plain).disabled(!radio.stationReady || current == nil || current == watts)
                                    }
                                }
                                if current == nil {
                                    Text(live ? "Limit unavailable" : "Connect to change the limit").font(.caption)
                                } else if !radio.stationNotice.isEmpty {
                                    Text(radio.stationNotice).font(.caption)
                                }
                            }
                        }
                        .alert(item:$limitChange) { change in
                            Alert(title:Text("Set AC charging limit to " + String(change.watts) + " W?"),
                                  primaryButton:.default(Text("Confirm")) {
                                    guard Date() < change.expires, phase == .active else { return }
                                    radio.setStation(item.id,op:68,value:change.watts,expected:change.previous,session:change.session)
                                  },secondaryButton:.cancel())
                        }
                        .onChange(of:phase) { _, state in if state != .active { limitChange = nil } }
                    }
                } else {
                Section {
                    HStack {
                        Text("Continuous limit")
                        Spacer()
                        TextField("Amps",text:$limitEntry).keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing).frame(width:78)
                            .onChange(of:limitEntry) { _,v in
                                if let n = Int(v), (1...9999).contains(n) { ampLimit = n }
                            }
                        Text("A").foregroundStyle(.secondary)
                    }
                    if !(1...9999).contains(Int(limitEntry) ?? 0) {
                        Text("Enter 1–9999 A. The scale remains at \(ampLimit) A.").foregroundStyle(startOrange)
                    }
                } header: { Text("Current chart") } footer: {
                    Text("Manual scale for this pack. Defaults to 100 A. Use the continuous BMS rating. Cranking ratings are short bursts. This setting only changes the chart.")
                }
                }
                if item.brand == .elite {
                    Section {
                        TextField("Rated capacity in Ah",text:$rating).keyboardType(.numberPad)
                            .onChange(of:rating) { _,value in
                                if value.isEmpty { UserDefaults.standard.removeObject(forKey:"ratedAh." + item.id.uuidString) }
                                else if let ah = Int(value), (1...10000).contains(ah) {
                                    UserDefaults.standard.set(Double(ah),forKey:"ratedAh." + item.id.uuidString)
                                }
                            }
                    } header: { Text("Capacity · Ah") } footer: {
                        Text("Use the capacity on this pack’s label to estimate remaining Ah. Clear to disable.")
                    }
                }
                if item.brand != .anker {
                    if let sample = radio.dashboard(item,ratedAh:Double(rating) ?? 0) {
                        Section("Controller flags") {
                            if let flags = sample.protection {
                                LabeledContent("Protection",value:String(format:"0x%08X",flags))
                            } else { Text("Elite live block · Protection flags unavailable").font(.caption) }
                            if let r = sample.redodo { LabeledContent("Fault",value:String(format:"0x%08X",r.fault)) }
                            if let mask = sample.redodo?.balance ?? sample.epoch?.balanceMask {
                                LabeledContent("Balance",value:String(format:"0x%08X",mask))
                            }
                        }
                    } else {
                        Section("Controller flags") { Text("No reading yet").foregroundStyle(.secondary) }
                    }
                }
                Section("Bluetooth connection") {
                    LabeledContent("Controller",value:item.brand.title)
                    LabeledContent("Status",value:device == nil ? "Disconnected" : radio.status)
                    if let device {
                        LabeledContent("Bluetooth name",value:device.name ?? "Unavailable")
                        if !radio.firmware.isEmpty { LabeledContent("Firmware",value:radio.firmware) }
                        LabeledContent("Notifications",value:radio.notificationState)
                        LabeledContent("Recording",value:radio.auto ? "5 s target" : "Off")
                    }
                    if let point = radio.logs[item.id]?.last {
                        LabeledContent("Timestamp",value:point.date.formatted(date:.numeric,time:.standard))
                    }
                    VStack(alignment:.leading,spacing:5) {
                        Text("Peripheral ID")
                        Text(item.id.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                Section {
                    NavigationLink {
                        DiagnosticsView(radio:radio,log:radio.field,item:item)
                    } label: { Label("Diagnostics",systemImage:"waveform.path.ecg") }
                }
                if radio.traceID == item.id {
                    Section("Bluetooth details") {
                        ShareLink(item:radio.report) { Label("Share Bluetooth test",systemImage:"square.and.arrow.up") }
                        DisclosureGroup("Services and characteristics") {
                            Text(radio.details.sorted().joined(separator:"\n")).font(.caption2.monospaced()).textSelection(.enabled)
                            ShareLink("Share service IDs",item:radio.details.sorted().joined(separator:"\n"))
                        }
                        if !radio.response.isEmpty {
                            DisclosureGroup("Last response") {
                                Text(radio.response).font(.caption2.monospaced()).textSelection(.enabled)
                                ShareLink("Share last response",item:radio.response)
                            }
                        }
                    }
                }
                Text("WireBAT " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""))
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity).listRowBackground(Color.clear)
            }.navigationTitle("Battery settings").navigationBarTitleDisplayMode(.inline)
             .toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button("Done") { dismiss() }
                }
             }
        }.onAppear { name = item.name
             limitEntry = String(ampLimit)
             let ah = UserDefaults.standard.integer(forKey:"ratedAh." + item.id.uuidString)
             rating = ah > 0 ? String(ah) : "" }
         .onDisappear { if name != item.name { radio.rename(item,name) } }
         .presentationDragIndicator(.visible)
    }
}

private struct ReadingSettings: View {
    let points:[BatteryPoint]
    @AppStorage private var threshold:Int

    init(id:UUID,points:[BatteryPoint]) {
        self.points = points
        _threshold = AppStorage(wrappedValue:25,"warning." + id.uuidString)
    }

    var body:some View {
        Section {
            LabeledContent {
                Text("\(threshold)%").monospacedDigit().foregroundStyle(lime)
            } label: {
                Label("Low battery warning",systemImage:"bell.badge")
            }
            Slider(value:Binding(get:{Double(threshold)},set:{threshold = Int($0.rounded())}),in:1...99,step:1)
                .tint(lime).accessibilityLabel("Low battery warning").accessibilityValue("\(threshold) percent")
        } footer: {
            Text("Shows a warning on this battery’s dashboard. The battery cutoff stays unchanged.")
        }
        Section {
            DisclosureGroup("Recent readings") {
                if points.isEmpty { Text("No saved readings").foregroundStyle(.secondary) }
                ForEach(Array(points.suffix(30).reversed())) { point in
                    VStack(alignment:.leading,spacing:4) {
                        Text(point.date.formatted(date:.abbreviated,time:.standard)).foregroundStyle(.secondary)
                        Text(summary(point))
                    }.font(.caption.monospacedDigit())
                }
            }
        }
    }

    private func summary(_ point:BatteryPoint) -> String {
        if let station = point.station {
            let input = station.values[173].map(String.init) ?? "—"
            let output = station.values[174].map(String.init) ?? "—"
            return "\(point.percent)% · In \(input) W · Out \(output) W"
        }
        return String(format:"%d%% · %.2f V · %.2f A",point.percent,point.volts,point.amps)
    }
}

private struct HeatingSettings: View {
    private var heat: HeatPreferences
    let celsius: Bool
    init(id:UUID,celsius:Bool) {
        heat = HeatPreferences(id)
        self.celsius = celsius
    }
    private func temperature(_ degrees:Int) -> String {
        celsius ? "\(degrees)°C" : "\(Int((Double(degrees)*1.8+32).rounded()))°F"
    }
    var body: some View {
        Section {
            Stepper("Lower limit  \(temperature(heat.low))", value:heat.$low, in: -50...(heat.high-1))
            Stepper("Upper limit  \(temperature(heat.high))", value:heat.$high, in: (heat.low+1)...40)
            Stepper("Min. charge  \(heat.minimum) A", value:heat.$minimum, in:1...100)
            Button("Restore Group 27 900 CCA defaults") {
                heat.low = HeatRange.low
                heat.high = HeatRange.high
                heat.minimum = HeatRange.minimum
            }
        } header: {
            Text("Self-heating estimate")
        } footer: {
            Text("Off and ≈ Enabled are estimates. Enabled appears within the temperature range when net charging current meets the minimum. Discharge alone cannot confirm heating. These settings only change this battery’s indicator. The BMS controls heating automatically.")
        }
    }
}

private struct ThemeSettings: View {
    @AppStorage private var theme: ChargeTheme
    @AppStorage private var gauge: GaugeLayout
    private var sizing: GaugeSizing
    @AppStorage private var bars: Bool
    @AppStorage private var swipeHistory: Bool
    @AppStorage("useCelsius") private var celsius = false
    @AppStorage private var coldLimit:Int
    @State private var previewC = 20.0
    @State private var previewFlow: DialFlow = .charging
    let brand:Brand
    private var hasCells:Bool { brand != .anker }
    private var limit:Int? { brand == .redodo ? coldLimit : nil }
    private var frost:Double { DialTemperature.frost(previewC,limit:limit) }
    private var degrees:String {
        String(format:celsius ? "%.0f°C" : "%.0f°F",celsius ? previewC : previewC*1.8+32)
    }
    private var temperatureSlider:some View {
        let minimum = min(-20.0,Double(limit ?? 5)-10)
        let value = Binding<Double>(
            get:{ celsius ? previewC : previewC*1.8+32 },
            set:{ previewC = celsius ? $0 : ($0-32)/1.8 })
        let range = celsius ? minimum...40.0 : floor(minimum*1.8+32)...104.0
        return VStack(spacing:6) {
            HStack {
                Text("Preview Temperature")
                Spacer()
                Text(degrees).monospacedDigit()
                    .foregroundStyle(frost > 0 ? Color.cyan : Color.primary)
            }
            Slider(value:value,in:range,step:1)
                .accessibilityLabel("Preview Temperature")
                .accessibilityValue(degrees)
            Picker("Preview Mode",selection:$previewFlow) {
                Text("Standby").tag(DialFlow.idle)
                Text("Charging").tag(DialFlow.charging)
                Text("Discharging").tag(DialFlow.discharging)
            }.pickerStyle(.segmented)
            Text("Preview only. Select Charging in the cold to see defrost.")
                .fixedSize(horizontal:false,vertical:true)
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    init(id:UUID,brand:Brand) {
        self.brand = brand
        _coldLimit = AppStorage(wrappedValue:HeatRange.high,"heatHigh." + id.uuidString)
        _gauge = AppStorage(wrappedValue:.circle,"gauge." + id.uuidString)
        sizing = GaugeSizing(id:id.uuidString)
        _swipeHistory = AppStorage(wrappedValue:false,"swipeHistory." + id.uuidString)
        _bars = AppStorage(wrappedValue:true,"bars." + id.uuidString)
        _theme = AppStorage(wrappedValue:.electric,"chargeTheme." + id.uuidString)
    }
    var body: some View {
        let iconSize = sizing.size(for:gauge)
        Section("Battery Display") {
            VStack(spacing:12) {
                ChargeDial(diameter:116,percent:72,status:frost > 0 ? (previewFlow == .charging ? "DEFROST" : "FROST") : "PREVIEW",load:previewFlow == .idle ? 0 : 0.45,flow:previewFlow,cells:[3335,3336,3335,3334])
                    .environment(\.frostAmount,frost)
                    .environment(\.chargeTheme,theme)
                    .environment(\.gaugeStyle,GaugeChoice(layout:gauge,bars:bars,ringWidth:sizing.ringWidth))
                    .scaleEffect(iconSize.wrappedValue / 100)
                    .padding(.vertical,8)
                temperatureSlider
                HStack {
                    Text("Battery Icon Size")
                    Spacer()
                    Text("\(Int(iconSize.wrappedValue))%").monospacedDigit()
                }
                Slider(value:iconSize,in:75...110,step:5)
                    .accessibilityLabel("Battery Icon Size")
                    .accessibilityValue("\(Int(iconSize.wrappedValue)) percent")
                Picker("Layout",selection:$gauge) {
                    ForEach(GaugeLayout.allCases.filter { hasCells || $0 != .cells },id:\.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented)
                if gauge == .circle {
                    HStack {
                        Text("Ring Width")
                        Spacer()
                        Text("\(Int(sizing.ringWidth)) pt").monospacedDigit()
                    }
                    Slider(value:sizing.$ringWidth,in:6...18,step:1)
                        .accessibilityLabel("Ring Width")
                        .accessibilityValue("\(Int(sizing.ringWidth)) points")
                }
                if gauge == .horizontal {
                    Picker("Fill",selection:$bars) {
                        Text("Bars").tag(true)
                        Text("Solid").tag(false)
                    }.pickerStyle(.segmented)
                }
                if gauge == .cells {
                    Text("Icons show pack charge. See Cell Voltages below the graph for individual readings.").font(.caption).foregroundStyle(.secondary)
                } else {
                Text("Charging Animation").font(.caption).foregroundStyle(.secondary)
                Picker("Animation",selection:$theme) {
                    ForEach(ChargeTheme.allCases,id:\.self) { style in Text(style.rawValue).tag(style) }
                }.pickerStyle(.segmented)
                }
            }.padding(.vertical,4)
            Toggle("Swipe to History",isOn:$swipeHistory)
            if swipeHistory {
                Text("In single-column view, swipe left on the gauge for History and right to return. Swipe elsewhere to switch batteries.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
