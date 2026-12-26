import SwiftUI
import CoreBluetooth

private let accent = Color(red: 0.63, green: 0.94, blue: 0.24)
private let surface = Color(red: 0.072, green: 0.089, blue: 0.081)
private let background = Color(red: 0.025, green: 0.035, blue: 0.031)

@main struct WireBAT: App {
    @State private var settingsPack: BatteryRecord?
    @StateObject private var radio = Fleet()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName:"battery.100percent.bolt").font(.title).foregroundStyle(accent)
                    VStack(alignment:.leading) {
                        Text("WireBAT").font(.title.bold())
                        Text("Battery Console").font(.caption.bold()).tracking(1).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let index = radio.records.firstIndex(where: { $0.id.uuidString == radio.page }) {
                        Text("\(index+1) / \(radio.records.count)").font(.caption.monospacedDigit())
                    }
                    Button { radio.page = "add" } label: { Image(systemName:"plus.circle.fill").font(.title2) }
                        .accessibilityLabel("Add Battery")
                }.padding(.horizontal).padding(.top,8)
                TabView(selection: $radio.page) {
                    ForEach(radio.records) { record in
                        if let session = radio.sessions[record.id] { PackPage(radio:session, record:record).tag(record.id.uuidString) }
                    }
                    PackPage(radio:radio.scanner, record:nil).tag("add")
                }.tabViewStyle(.page(indexDisplayMode: .never))
                .onChange(of: radio.page) { _, _ in radio.selectPage() }
                .onChange(of: phase) { _, new in
                    if new == .active { radio.pollIfDue() }
                    if new == .background { radio.protectPendingRead() }
                }
            }.background(background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden,for:.navigationBar)
            .toolbar {
                if let pack = radio.records.first(where:{ $0.id.uuidString == radio.page }) {
                    ToolbarItem(placement:.navigationBarTrailing) {
                        Button { settingsPack = pack } label: {
                            Image(systemName:"gearshape.fill")
                        }.accessibilityLabel("Battery settings")
                    }
                }
            }
            }.preferredColorScheme(.dark).tint(accent)
             .sheet(item:$settingsPack) { pack in
                 if let session = radio.sessions[pack.id] { SettingsHost(radio:session,pack:pack).tint(accent) }
             }

        }
    }
}

private struct SettingsHost: View {
    let radio: Radio
    let pack: BatteryRecord
    @AppStorage private var limit: Int
    init(radio:Radio,pack:BatteryRecord) {
        self.radio = radio
        self.pack = pack
        _limit = AppStorage(wrappedValue:100,"ampLimit." + pack.id.uuidString)
    }
    var body: some View {
        BatterySettings(radio:radio,item:pack,ampLimit:$limit)
    }
}

private struct PackPage: View {
    @ObservedObject var radio: Radio
    let record: BatteryRecord?
    @AppStorage("useCelsius") private var useCelsius = false
    @AppStorage private var ratedAh: Double
    @AppStorage private var ampLimit: Int
    init(radio:Radio,record:BatteryRecord?) {
        self.radio = radio
        self.record = record
        _ratedAh = AppStorage(wrappedValue:0.0,"ratedAh." + (record?.id.uuidString ?? "picker"))
        _ampLimit = AppStorage(wrappedValue:100,"ampLimit." + (record?.id.uuidString ?? "picker"))
    }
    private func dashboard(_ item:BatteryRecord) -> Dashboard? {
        if item.brand == .redodo {
            return ((current ? radio.sample : nil) ?? radio.snapshots[item.id]).map(Dashboard.init)
        }
        if item.brand == .elite {
            return ((current ? radio.elite : nil) ?? radio.eliteSnapshot).map { Dashboard($0,ratedAh:ratedAh) }
        }
        let live = current ? radio.epoch : nil
        guard let r = live ?? radio.epochCache[item.id] else { return nil }
        return Dashboard(r,cells:live == nil ? (radio.cellCache[item.id] ?? []) : radio.epochCells)
    }
    private var connecting: Bool { current && radio.active?.state != .connected }
    private func connectionAction(_ title:String, _ item:BatteryRecord) -> some View {
        Button {
            if current { radio.disconnect() } else { radio.reconnect(item) }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal,12).frame(minHeight:36)
                .background(accent.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent).disabled(!current && !radio.ready)
    }
    var current: Bool { record != nil && radio.active?.identifier == record?.id }
    var body: some View {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let item = record {
                            VStack(alignment:.leading, spacing:8) {
                                HStack {
                                    Text(item.brand.rawValue.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(accent)
                                    Spacer()
                                    if !connecting { connectionAction(current ? "Disconnect" : "Connect", item) }
                                }
                                Text(item.name).font(.title3.bold())
                                HStack(spacing:12) {
                                    SignalLamp(ready: current && radio.available, connecting: current && !radio.available,
                                               pulse: current ? radio.pulse : .distantPast, failed: radio.failed)
                                        .frame(width:42,height:42)
                                        .background(accent.opacity(current ? 0.14 : 0.06), in:RoundedRectangle(cornerRadius:11))
                                    Text(radio.status)
                                        .font(.system(size:15,weight:.semibold))
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                    if connecting { connectionAction("Cancel", item).fixedSize() }
                                }
                            }.card()
                        } else {
                            VStack(alignment:.leading,spacing:12) {
                                Text("Your batteries").font(.title2.bold())
                                Text(radio.status).font(.caption).foregroundStyle(.secondary)
                                BatteryPicker(radio: radio)
                                if radio.active != nil { Button("Cancel connection") { radio.disconnect() } }
                            }.card()
                        }
                        if let item = record {
                        let live = current && (item.brand == .redodo ? radio.sample != nil : radio.epoch != nil || radio.elite != nil)
                        let display = dashboard(item)
                        if let sample = display {
                            if live, let pack = sample.redodo {
                                TimelineView(.periodic(from:.now,by:1)) { tick in
                                    if let title = pack.liveNotice(at:tick.date) {
                                        HStack(alignment:.top,spacing:12) {
                                            Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(startOrange)
                                            VStack(alignment:.leading,spacing:5) {
                                                Text(title).font(.headline)
                                                Text(String(format:"Output %.2f V · Pack %.2f V",pack.output,pack.volts))
                                                    .font(.subheadline.monospacedDigit())
                                                Text("Check Redodo for the cause before changing output.")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                        }.frame(maxWidth:.infinity,alignment:.leading)
                                            .padding(14).background(startOrange.opacity(0.12),in:RoundedRectangle(cornerRadius:16))
                                            .accessibilityElement(children:.combine)
                                    }
                                }
                            }
                            ChargeCard(sample:sample,cached:!live)
                            IndicatorRow(sample:sample,cached:!live)
                            if item.brand == .redodo { RedodoSwitches(radio:radio,id:item.id,connected:current) }
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                metric("Pack voltage", String(format: "%.2f V", sample.volts), "bolt")
                                if let r = sample.redodo {
                                    metric("Output", String(format: "%.2f V",r.output), "bolt.horizontal")
                                } else {
                                    metric("Avg. cell", String(format:"%.3f V",sample.volts/Double(sample.seriesCount)), "bolt.horizontal")
                                }
                                metric("Current", String(format: "%.2f A", sample.amps), "waveform.path")
                                metric("Power", String(format: "%.1f W", sample.watts), "bolt.fill")
                                if sample.capacityValid {
                                    metric("Est. remaining",String(format:"%.2f Ah",sample.estimatedRemaining),"battery.75percent")
                                    metric(item.brand == .elite ? "Rated capacity" : "Full capacity",String(format:"%.2f Ah",sample.full),"battery.100percent")
                                } else if item.brand == .elite {
                                    metric("Capacity","Set Ah in Settings","battery.100percent")
                                    metric("Charge", "\(sample.percent)%","battery.75percent")
                                }
                                ForEach(sample.temperatures.indices,id: \.self) { i in
                                    let t = sample.temperatures[i]
                                    let label = sample.redodo == nil ? "Sensor \(i+1)" : (i == 0 ? "Cell temp" : "BMS temp")
                                    metric(label,useCelsius ? String(format:"%.1f °C",t) : String(format:"%.1f °F",t*1.8+32),"thermometer.medium")
                                }
                                if sample.temperatures.count % 2 == 1 {
                                    metric("Cell count",String(sample.seriesCount),"square.grid.2x2")
                                }
                                if let cycles = sample.cycles {
                                    metric("Cycles", String(cycles), "repeat")
                                } else {
                                    metric("Cell spread","\(sample.spread) mV","scalemass")
                                }
                                if let r = sample.redodo {
                                    metric("Health", "\(r.health)%", "heart.fill")
                                } else if sample.capacityValid {
                                    metric("Est. energy",String(format:"%.0f Wh",sample.estimatedRemaining * sample.volts),"bolt.batteryblock")
                                }
                            }
                            Trends(seriesCount:sample.seriesCount,ampLimit:Double(ampLimit),points:radio.logs[item.id] ?? [],saveError:radio.logErrors.contains(item.id)).card()
                            CellPanel(sample: sample)
                            if let entries = radio.logs[item.id], !entries.isEmpty {
                                DisclosureGroup("Recent readings") {
                                    ForEach(Array(entries.suffix(30).reversed())) { point in
                                        LabeledContent(point.date.formatted(date:.omitted,time:.standard),value:String(format:"%d%%   %.2f V   %.2f A",point.percent,point.volts,point.amps)).font(.caption.monospacedDigit())
                                    }
                                }.card()
                            }
                        } else if current {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Battery status").font(.headline)
                                Text(radio.brand == .redodo ? "Waiting for a Redodo status reading" : radio.level.map { "\($0)% from standard battery service" } ?? "No reading yet")
                                    .foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).card()
                        }
                        if display == nil && item.brand == .redodo {
                            RedodoSwitches(radio:radio,id:item.id,connected:current)
                        }
                        PowerPanel(radio:radio,id:item.id,brand:item.brand,percent:live ? display?.percent : nil,connected:current) { radio.disconnect() }
                        }
                        if current && radio.available && !radio.capturing {
                            Toggle("Record every 5 seconds", isOn: $radio.auto).tint(accent)
                            Text("Includes background Bluetooth readings while connected. iOS may pause polling when locked.").font(.caption).foregroundStyle(.secondary)
                            Button { radio.request() } label: {
                                Label(radio.waiting ? "Reading…" : "Refresh now", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                            }.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black).disabled(radio.waiting)
                        }
                        if record == nil, radio.active == nil, let choice = radio.pendingBrand, !radio.devices.isEmpty {
                            Text("Choose your " + choice.rawValue + " device").font(.caption.bold()).tracking(1).foregroundStyle(.secondary)
                            ForEach(radio.devices, id: \.identifier) { device in
                                Button { radio.connect(device, as: choice) } label: {
                                    HStack {
                                        Image(systemName: "battery.100percent").foregroundStyle(accent)
                                        VStack(alignment: .leading) {
                                            Text(radio.name(device)).font(.headline)
                                            Text(device.identifier.uuidString).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading).card()
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding()
                }.safeAreaInset(edge:.bottom) { Color.clear.frame(height:28) }
    }
    private func metric(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }.frame(maxWidth: .infinity, alignment: .leading).card()
    }
}
private extension View {
    func card() -> some View {
        self.padding(16).background(surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

enum Brand: String, Codable, CaseIterable {
    case redodo = "Redodo"
    case epoch = "Epoch"
    case elite = "Epoch Elite"
    var title:String {
        switch self {
        case .redodo: return rawValue
        case .epoch: return "Epoch Essential / JBD"
        case .elite: return "Epoch Elite · Experimental"
        }
    }
}

struct BatteryRecord: Codable, Identifiable {
    let id: UUID
    let brand: Brand
    var name: String
}

private struct SessionStatus: View {
    @ObservedObject var session: Radio
    var body: some View {
        if session.active != nil {
            let title = session.available ? (session.auto ? "Recording" : "Connected") : "Connecting"
            Label(title,systemImage:session.auto ? "waveform" : "antenna.radiowaves.left.and.right")
                .font(.caption2.bold()).foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

private struct BatteryPicker: View {
    @ObservedObject var radio: Radio
    @State private var choosing = false
    @State private var removing: BatteryRecord?
    var body: some View {
        if let choice = radio.pendingBrand {
            Label(choice.title, systemImage: "antenna.radiowaves.left.and.right").font(.headline)
            if choice == .elite {
                Text("Elite Series live data only. Choose this profile for Elite V2, excluding V1, Marine V1, Pro and GC2.").font(.caption).foregroundStyle(startOrange)
            }
            Text("Nearby Bluetooth devices may include other brands. Choose only your battery.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(radio.scanning ? "Stop scan" : "Scan again") { radio.toggleScan() }.disabled(!radio.ready)
                Spacer()
                Button("Cancel") { radio.cancelScan() }
            }
        } else {
            ForEach(radio.records) { record in
                HStack {
                    Button { radio.reconnect(record) } label: {
                        VStack(alignment: .leading) {
                            Text(record.name).font(.headline)
                            Text(record.brand.title + " • " + String(record.id.uuidString.suffix(6))).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!radio.ready)
                    Spacer()
                    if let session = radio.fleet.sessions[record.id] {
                        SessionStatus(session:session)
                    }
                    Button { removing = record } label: { Image(systemName: "minus.circle") }
                        .accessibilityLabel("Forget " + record.name)
                }
            }
            Button { choosing = true } label: {
                Label("Add Battery", systemImage: "plus.circle.fill").frame(maxWidth: .infinity).padding(.vertical, 5)
            }.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
            .confirmationDialog("Choose a battery controller", isPresented: $choosing, titleVisibility: .visible) {
                ForEach(Brand.allCases, id: \.self) { brand in
                    Button(brand.title) { radio.begin(brand) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Forget battery on this iPhone?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { item in
                Button("Forget", role: .destructive) { radio.forget(item) }
                Button("Cancel", role: .cancel) {}
            } message: { item in Text(item.name + " will be removed from WireBAT.") }
        }
    }
}

private struct ChargeCard: View {
    let sample: Dashboard
    @State private var showState = false
    let cached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(sample.percent)%")
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.55)
                    Text(sample.state).font(.caption.bold()).tracking(1)
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
                }.frame(maxWidth: .infinity, alignment: .leading)
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    let fresh = !cached && (0...10).contains(tick.date.timeIntervalSince(sample.date))
                    Button { showState = true } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "bolt.shield.fill").font(.title2)
                        Text(sample.redodo == nil ? "Output\nstatus" : "Emergency\nstatus").font(.subheadline.bold())
                            .lineLimit(2).minimumScaleFactor(0.65)
                        Text(sample.redodo == nil ? "Unavailable" : (fresh ? (sample.redodo?.outputState ?? "Unknown") : "Last reading")).font(.caption2)
                    }.frame(width:106,height:106)
                     .foregroundStyle(startOrange)
                     .background(startOrange.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                    }.buttonStyle(.plain).disabled(sample.redodo == nil)
                    .alert(fresh ? "Emergency override · Redodo only" : "Last recorded status",isPresented:$showState) {
                        Button("Done",role:.cancel) {}
                    } message: {
                        Text((fresh && sample.redodo?.hasFreshCutoff(at:tick.date) == true
                              ? "BMS cutoff detected. The cause is unknown."
                              : "No fresh BMS cutoff confirmed.") + " Voltage alone cannot confirm protection. Emergency discharge is available only in Redodo.")
                    }
                }
            }
            ProgressView(value: Double(sample.percent), total: 100).tint(accent)
            Text((cached ? "Last reading" : "Updated") + " · " + sample.date.formatted(date: .numeric, time: .standard))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.card()
    }
}

private struct RedodoSwitches: View {
    @ObservedObject var radio: Radio
    let id: UUID
    let connected: Bool
    @Environment(\.scenePhase) private var phase
    private struct Intent {
        let reserve: Bool
        let target: Bool
        let expires: Date
    }
    @State private var pending: Intent?
    private func control(_ reserve: Bool, state: Bool?, now: Date) -> some View {
        let title = reserve ? "Power reserve" : "Discharge"
        let color = reserve ? Color.cyan : lime
        let ready = connected && phase == .active && state != nil && radio.canSwitch(id)
        let shape = RoundedRectangle(cornerRadius:15)
        return Group {
            if let action = pending, action.reserve == reserve, action.expires > now, state == !action.target {
                VStack(spacing:7) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(action.target ? "Turn on?" : "Turn off?").font(.headline)
                    HStack(spacing:10) {
                        Button { pending = nil } label: {
                            Image(systemName:"xmark").frame(maxWidth:.infinity,minHeight:44)
                                .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                        }.accessibilityLabel("Cancel " + title)
                        Button {
                            guard ready, action.expires > Date(), pending?.expires == action.expires else { return }
                            pending = nil
                            radio.changeDischarge(id,to:action.target,reserve:reserve)
                        } label: {
                            Image(systemName:"checkmark").foregroundStyle(action.target ? lime : Color.red)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                        }.disabled(!ready).accessibilityLabel("Confirm " + title + (action.target ? " on" : " off"))
                    }.font(.system(size:18,weight:.bold)).buttonStyle(.plain)
                }.padding(10).frame(maxWidth:.infinity,minHeight:112)
                    .background(surface,in:shape).overlay(shape.stroke(action.target ? lime.opacity(0.5) : Color.red.opacity(0.55)))
            } else {
                Button {
                    guard ready, let state else { return }
                    pending = Intent(reserve:reserve,target:!state,expires:Date().addingTimeInterval(12))
                } label: {
                    VStack(spacing:7) {
                        Image(systemName:reserve ? "battery.25percent" : "bolt.horizontal.fill").font(.title3).foregroundStyle(color)
                        Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        Text(state.map { $0 ? "ON" : "OFF" } ?? "Waiting").font(.caption.bold()).foregroundStyle(color)
                    }.padding(10).frame(maxWidth:.infinity,minHeight:112)
                        .background(surface,in:shape).overlay(shape.fill(color.opacity(0.045)))
                        .overlay(shape.stroke(color.opacity(0.28))).contentShape(shape)
                }.buttonStyle(.plain).disabled(!ready).accessibilityHint("Requires confirmation")
            }
        }.onChange(of:state) { _,_ in if pending?.reserve == reserve { pending = nil } }
    }
    var body: some View {
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    let r = connected && radio.active?.identifier == id ? radio.sample : nil
                    let fresh = r.map { (0...10).contains(tick.date.timeIntervalSince($0.date)) } ?? false
                    VStack(alignment:.leading,spacing:12) {
                        Text("DEVICE CONTROLS").font(.caption.bold()).tracking(1.2).foregroundStyle(lime)
                        if fresh, let event = radio.emergencyEvent {
                            Label(event,systemImage:"bolt.shield.fill").font(.subheadline).foregroundStyle(startOrange)
                        }
                        if fresh, let reading = r, !reading.ordinaryOutput, !reading.hasFreshCutoff(at:tick.date) {
                            LabeledContent("Output",value:reading.outputState).foregroundStyle(startOrange)
                            Text(reading.outputDetail).font(.caption)
                        }
                        HStack(spacing:10) {
                            control(false,state:fresh ? r?.dischargeEnabled : nil,now:tick.date)
                            control(true,state:fresh ? r?.reserveEnabled : nil,now:tick.date)
                        }
                        if let action = pending, tick.date < action.expires {
                            Text("Engine off. Disconnect loads and chargers. " + (action.reserve ? (action.target ? "Reserve can interrupt output near 25%." : "Starting capacity will no longer be reserved.") : (action.target ? "This can energize the terminals." : "This interrupts output.")))
                                .font(.caption).foregroundStyle(startOrange)
                        }
                        Text(radio.capturing ? "Read-only capture · controls and polling paused" : radio.controlMessage ?? (radio.canSwitch(id) ? "Confirm each change with all loads disconnected." : "Locked until the supported pack is idle, above 25% and clear of warnings."))
                            .font(.caption).foregroundStyle(.secondary)
                    }.card()
                }
                .onDisappear { pending = nil }
                .onChange(of:phase) { _,_ in pending = nil }
                .onChange(of:connected) { _,_ in pending = nil }
                .onChange(of:id) { _,_ in pending = nil }
    }
}

private struct PowerPanel: View {
    let id: UUID
    let percent: Int?
    let connected: Bool
    let release: () -> Void
    @AppStorage private var threshold: Int
    let brand:Brand
    @ObservedObject var radio:Radio

    init(radio:Radio,id: UUID, brand:Brand, percent: Int?, connected: Bool, release: @escaping () -> Void) {
        self.id = id
        self.brand = brand
        self.radio = radio
        self.percent = percent
        self.connected = connected
        self.release = release
        _threshold = AppStorage(wrappedValue: 25, "warning." + id.uuidString)
    }
    @State private var selected: Int?
    private struct Control {
        let title, symbol: String
        let tint: Color
        let detail: String
        init(_ title:String,_ symbol:String,_ tint:Color,_ detail:String) {
            self.title = title
            self.symbol = symbol
            self.tint = tint
            self.detail = detail
        }
    }
    private let controls = [
        Control("Discharge","bolt.horizontal.fill",lime,"The Discharge Function switch in Redodo controls output. Disconnect loads and chargers before changing it."),
        Control("Power reserve","battery.25percent",Color(red:0.35,green:0.72,blue:1),"Redodo describes a starting reserve of about 25%. Confirm changes below."),
        Control("Self-heating","thermometer.medium",startOrange,"This model heats automatically. WireBAT cannot yet confirm heater activity or a manual switch."),
        Control("Cutoff","battery.0percent",.cyan,"The controller cutoff is separate from the local warning below. An adjustable cutoff has not been confirmed."),
        Control("Override","bolt.shield.fill",startOrange,"Redodo calls this Emergency Discharge. Availability depends on the reserve cutoff."),
        Control("Turn off","power",Color(red:1,green:0.30,blue:0.31),"Turn Off is in Redodo. Disconnecting Bluetooth here leaves the battery powered as before.")
    ]
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label("Battery guide",systemImage:"info.circle").font(.headline)
            Text(brand == .redodo ? "Tap a tile for details." : "Tap for details. Epoch controls are unverified.").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                ForEach(controls.indices.dropFirst(brand == .redodo ? 2 : 0),id: \.self) { index in tile(index) }
            }
            if let selected {
                VStack(alignment:.leading,spacing:6) {
                    Label(controls[selected].title,systemImage:"info.circle").foregroundStyle(controls[selected].tint)
                    Text(brand == .redodo ? controls[selected].detail : "WireBAT has no verified Epoch command for this feature. Check your controller’s app for availability.").font(.subheadline)
                }.frame(maxWidth:.infinity,alignment:.leading).card()
            }
            if connected {
                Button(action:release) {
                    Label("Disconnect \(brand.rawValue)",systemImage:"antenna.radiowaves.left.and.right.slash")
                        .font(.subheadline.bold()).frame(maxWidth:.infinity).padding(.vertical,6)
                }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius:12))
            }
            VStack(alignment:.leading,spacing:8) {
                LabeledContent {
                    Text("\(threshold)%").font(.title3.bold().monospacedDigit()).foregroundStyle(accent)
                } label: { Label("Low battery warning",systemImage:"bell.badge").font(.subheadline.bold()) }
                Slider(value:Binding(get:{Double(threshold)},set:{threshold = Int($0.rounded())}),in:1...99,step:1)
                    .tint(accent).accessibilityLabel("Low battery warning").accessibilityValue("\(threshold) percent")
                if let percent, percent <= threshold {
                    Label("At or below your warning level",systemImage:"exclamationmark.triangle.fill").foregroundStyle(startOrange)
                }
                Text("On-screen warning only. Battery cutoff stays unchanged.").font(.caption).foregroundStyle(.secondary)
            }.card()
        }
    }
    private func tile(_ index:Int) -> some View {
        let item = controls[index]
        let chosen = selected == index
        let shape = RoundedRectangle(cornerRadius:15)
        return Button {
            withAnimation(.easeInOut(duration:0.2)) { selected = chosen ? nil : index }
        } label: {
            VStack(spacing:10) {
                Image(systemName:item.symbol).font(.system(size:20,weight:.semibold)).foregroundStyle(item.tint)
                Text(item.title).font(.system(size:16,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }.padding(10).frame(maxWidth:.infinity,minHeight:88)
                .background(index == 5 ? Color(red:0.22,green:0.055,blue:0.06) : surface,in:shape)
                .overlay(shape.fill(item.tint.opacity(chosen ? 0.12 : 0.045)))
                .overlay(shape.stroke(item.tint.opacity(chosen ? 0.85 : 0.24)))
                .overlay(alignment:.topTrailing) {
                    Image(systemName:"info.circle").font(.caption2).foregroundStyle(.secondary).padding(9)
                }.contentShape(shape)
        }.buttonStyle(PanelPress()).accessibilityHint("Show control information")
    }
    private struct PanelPress: ButtonStyle {
        func makeBody(configuration:Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1).opacity(configuration.isPressed ? 0.78 : 1)
                .animation(.easeOut(duration:0.12),value:configuration.isPressed)
        }
    }
}

private struct IndicatorRow: View {
    let sample: Dashboard
    let cached: Bool
    private let palette: [Color] = [Color(red:0.35,green:0.72,blue:1),lime,.mint,startOrange]
    @State private var selection: Int?
    var body: some View {
        let items = sample.indicators
        VStack(alignment:.leading, spacing:10) {
            HStack(spacing:4) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let tint = item.attention && index == 2 ? Color(red:1,green:0.30,blue:0.31) : (item.attention ? startOrange : palette[index])
                    let shape = RoundedRectangle(cornerRadius:11)
                    Button {
                        withAnimation(.easeInOut(duration:0.2)) {
                            selection = selection == index ? nil : index
                        }
                    } label: {
                        VStack(spacing:5) {
                            Image(systemName:item.icon).font(.system(size:18,weight:.semibold)).foregroundStyle(tint)
                            Text(item.name).font(.caption2.bold())
                            Text(item.value).font(.caption2.monospacedDigit()).foregroundStyle(tint)
                        }.lineLimit(1).minimumScaleFactor(0.6)
                         .frame(maxWidth:.infinity).padding(.vertical,10)
                         .background(surface,in:shape)
                         .overlay(shape.fill(tint.opacity(selection == index ? 0.13 : 0.045)))
                         .overlay(shape.stroke(tint.opacity(selection == index ? 0.65 : 0.20)))
                         .opacity(cached ? 0.7 : 1)
                    }.buttonStyle(.plain).accessibilityHint("Show details")
                }
            }
            if let selection {
                Text((cached ? "Last reading · " : "") + items[selection].detail)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
            }
        }
    }
}

private struct CellPanel: View {
    let sample: Dashboard
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Cell voltages", value: sample.cells.isEmpty ? "Pending" : "Δ \(sample.spread) mV").font(.headline)
            if sample.cells.isEmpty { Text("Waiting for cell data").font(.caption) }
            ForEach(sample.cells.indices, id: \.self) { i in
                HStack {
                    Text("Cell \(i+1)").font(.caption)
                    ProgressView(value: LiFeScale.cellFraction(sample.cells[i]), total: 1).tint(accent)
                    Text(String(format: "%.3f V", Double(sample.cells[i])/1000)).monospacedDigit()
                }
            }
            Divider()
            if let r = sample.redodo { LabeledContent("Lifetime discharge",value:String(format:"%.2f Ah",r.total)) }
            if let r = sample.epoch, r.remaining <= r.full {
                LabeledContent("Reported remaining",value:String(format:"%.2f Ah",r.remaining))
            }
            if let r = sample.epoch {
                if let switches = r.switches {
                    LabeledContent("Charge MOS",value:switches & 1 == 0 ? "Off" : "On")
                    LabeledContent("Discharge MOS",value:switches & 2 == 0 ? "Off" : "On")
                }
                if let manufacture = r.manufacture { LabeledContent("Manufactured",value:manufacture) }
                if !r.balancingCells.isEmpty {
                    LabeledContent("Balancing cells",value:r.balancingCells.map(String.init).joined(separator:", "))
                }
                ForEach(r.protections,id: \.self) { reason in
                    Label(reason,systemImage:"exclamationmark.triangle.fill").foregroundStyle(startOrange)
                }
            }
            if let estimate = sample.estimate { Text(estimate).font(.caption).foregroundStyle(.secondary) }
            DisclosureGroup("Controller flags") {
                if let flags = sample.protection {
                    LabeledContent("Protection",value:String(format:"0x%08X",flags))
                } else { Text("Elite live block · Protection flags unavailable").font(.caption) }
                if let r = sample.redodo { LabeledContent("Fault",value:String(format:"0x%08X",r.fault)) }
                if let mask = sample.redodo?.balance ?? sample.epoch?.balanceMask {
                    LabeledContent("Balance",value:String(format:"0x%08X",mask))
                }
            }
        }.card()
    }
}

final class Radio: NSObject, ObservableObject, CBPeripheralDelegate {
    unowned let fleet: Fleet
    private var central:CBCentralManager { fleet.central }
    var records:[BatteryRecord] { fleet.records }
    var manuallyDisconnected = false
    var resumeID: UUID?
    @Published var pulse = Date.distantPast
    @Published var failed = false
    func signal(_ error:Bool) {
        failed = error
        pulse = Date()
        syncWatch()
    }
    func syncWatch() {
        let page = fleet.page
        let item = records.first { $0.id.uuidString == page }
        if let item {
            guard fleet.sessions[item.id] === self else { return }
        } else if fleet.scanner !== self { return }
        let selected = active?.identifier.uuidString == page
        var data:[String:Any] = ["name":item?.name ?? "Select on iPhone", "status":status,
            "ready":selected && available, "connecting":selected && !available && status == "Connecting…",
            "busy":waiting, "pulse":pulse, "failed":failed]
        if let item {
            if item.brand == .redodo, let r = snapshots[item.id] {
                data["charge"] = "\(r.percent)%"
                data["voltage"] = String(format:"%.2f V",r.volts)
                data["current"] = String(format:"%.2f A",r.amps)
                data["cycles"] = String(r.cycles)
                data["date"] = r.date
            } else if item.brand == .elite, let r = eliteSnapshot {
                data["charge"] = "\(r.percent)%"
                data["voltage"] = String(format:"%.2f V",r.volts)
                data["current"] = String(format:"%.2f A",r.amps)
                data["date"] = r.date
            } else if item.brand == .epoch, let r = epochCache[item.id] {
                data["charge"] = "\(r.soc)%"
                data["voltage"] = String(format:"%.2f V",r.volts)
                data["current"] = String(format:"%.2f A",r.amps)
                data["cycles"] = String(r.cycles)
                data["date"] = r.date
            }
        }
        fleet.watch.publish(data)
    }

    private let logStore = BatteryLog()
    @Published var logs: [UUID:[BatteryPoint]] = [:]
    @Published var logErrors = Set<UUID>()
    func recordPoint(_ id:UUID, _ reading:BatteryPoint) {
        var point = reading
        field.add("SOC=\(point.percent)% V=\(point.volts) A=\(point.amps)")
        point.background = UIApplication.shared.applicationState == .background
        guard records.contains(where:{ $0.id == id }) else { return }
        if let last = logs[id]?.last, last.date >= point.date { return }
        let previous = logs[id]?.last?.date
        logs[id,default:[]].append(point)
        do {
            try logStore.append(point,for:id)
            if let previous, Int(previous.timeIntervalSince1970/3600) != Int(point.date.timeIntervalSince1970/3600) {
                logs[id] = try logStore.load(id,now:point.date)
            }
        } catch { logErrors.insert(id) }
    }
    @Published var snapshots: [UUID:PackSample] = [:]
    @Published var epochCache: [UUID:EpochReading] = [:]
    @Published var cellCache: [UUID:[Int]] = [:]
    let field = FieldLog()
    @Published private(set) var capturing = false
    @Published private(set) var captureStatus = ""
    private var recorder: PassiveCapture?
    private func recorderFor(_ id:UUID) -> PassiveCapture {
        if let recorder { return recorder }
        let root = URL.applicationSupportDirectory.appending(path:"Diagnostics/" + id.uuidString)
        let log = PassiveCapture(root:root)
        recorder = log
        return log
    }
    func captures(_ id:UUID) -> [URL] { recorderFor(id).files() }
    func setCapture(_ enabled:Bool, item:BatteryRecord) {
        guard item.brand == .redodo, brand == .redodo, fleet.sessions[item.id] === self,
              enabled != capturing, active == nil || active?.identifier == item.id else { return }
        let log = recorderFor(item.id)
        if enabled {
            guard pendingSwitch == nil else { captureStatus = "Wait for the current command to finish."; return }
            field.stop()
            capturing = true
            UserDefaults.standard.set(true,forKey:"passive." + item.id.uuidString)
            auto = false
            ticket = UUID()
            waiting = false
            available = false
            input = nil
            output = nil
            packet.removeAll()
            passive.removeAll()
            trace.removeAll()
            response = ""
            emergencyReplyAt = nil
            emergencyEvent = nil
            controlMessage = nil
            if let p = active, p.state == .connected {
                log.start()
                captureStatus = log.summary
                status = "Read-only capture"
                for service in p.services ?? [] { subscribe(p,service:service) }
                p.discoverServices(nil)
            } else { captureStatus = "Armed · connect to record" }
        } else {
            disconnect()
            log.stop()
            capturing = false
            UserDefaults.standard.removeObject(forKey:"passive." + item.id.uuidString)
            captureStatus = log.issue ?? "Capture off · reconnect for normal operation"
        }
    }
    private func subscribe(_ p:CBPeripheral, service:CBService) {
        guard let recorder else { return }
        for c in service.characteristics ?? [] where c.properties.contains(.notify) || c.properties.contains(.indicate) {
            if recorder.register(c) {
                if c.isNotifying { recorder.subscription(c,ok:true) }
                else { p.setNotifyValue(true,for:c) }
            }
        }
        captureStatus = recorder.summary
    }
    var traceID: UUID?
    @Published var pendingBrand: Brand?
    @Published var brand: Brand = .redodo
    func begin(_ choice: Brand) {
        pendingBrand = choice
        devices = []
        if ready && !scanning { toggleScan() }
    }
    func cancelScan() {
        if scanning { toggleScan() }
        pendingBrand = nil
        devices = []
        if ready { status = "Ready" }
    }
    func remember(_ p: CBPeripheral) {
        let item = BatteryRecord(id:p.identifier, brand:brand, name:name(p))
        fleet.adopt(self,item:item)
    }
    func forget(_ item:BatteryRecord) { fleet.forget(item) }
    func clearSaved(_ item:BatteryRecord) {
        UserDefaults.standard.removeObject(forKey:"passive." + item.id.uuidString)
        logs[item.id] = nil
        do { try logStore.remove(item.id) } catch { logErrors.insert(item.id) }
        snapshots[item.id] = nil
        epochCache[item.id] = nil
        cellCache[item.id] = nil
        for key in ["snapshot.","epoch.","elite.","ratedAh.","cells.","warning.","ampLimit."] { UserDefaults.standard.removeObject(forKey:key + item.id.uuidString) }

        UserDefaults.standard.removeObject(forKey: "name." + item.id.uuidString)
        if UserDefaults.standard.string(forKey:"lastID") == item.id.uuidString {
            saved = nil
            history = []
            for key in ["lastID","lastName","lastTime","lastPacket"] { UserDefaults.standard.removeObject(forKey:key) }
        }
    }
    func reconnect(_ item: BatteryRecord) {
        guard ready else { return }
        if self === fleet.scanner {
            guard active == nil else { return }
            cancelScan()
            fleet.page = item.id.uuidString
            fleet.sessions[item.id]?.reconnect(item)
            return
        }
        guard fleet.sessions[item.id] === self, active == nil else { return }
        manuallyDisconnected = false
        guard let device = central.retrievePeripherals(withIdentifiers:[item.id]).first else {
            status = "Unavailable · Scan again with Add Battery"
            return
        }
        names[item.id] = item.name
        connect(device, as:item.brand)
    }
    private var polling: Timer?
    private var lastPoll = Date.distantPast
    private var passive = Data()
    private var passiveStart = Date.distantPast
    @Published var auto = false {
        didSet {
            guard oldValue != auto else { return }
            polling?.invalidate()
            polling = nil
            passive.removeAll()
            guard auto, !capturing else { return }
            let timer = Timer(timeInterval:5,repeats:true) { [weak self] _ in self?.pollIfDue() }
            RunLoop.main.add(timer,forMode:.common)
            polling = timer
            request()
        }
    }
    func pollIfDue() {
        guard !capturing, auto, !waiting, Date().timeIntervalSince(lastPoll) >= 4.8 else { return }
        request()
    }
    @Published var firmware = ""
    @Published var history: [PackSample] = []
    @Published var saved: PackSample?
    @Published var savedName = ""
    private var names: [UUID:String] = [:]
    private var packet = Data()
    @Published var response = ""
    @Published var elite: EliteReading?
    @Published var eliteSnapshot: EliteReading?
    @Published var epoch: EpochReading?
    @Published var epochCells: [Int] = []
    @Published var trace: [String] = []
    private var command: UInt8 = 3
    var report: String {
        (["WireBAT 0.13.0 (24) • " + brand.rawValue, status] + details.sorted() + trace).joined(separator: "\n")
    }
    func logPacket(_ label: String, _ data: Data) {
        let hex = data.prefix(256).map { String(format:"%02X",$0) }.joined(separator:" ")
        if label.hasPrefix("TX") { field.add(label + " " + hex) }
        trace.append(Date().formatted(date:.omitted,time:.standard) + " " + label + " " + hex)
        if trace.count > 32 { trace.removeFirst() }
        if let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? Data(report.utf8).write(to: cache.appendingPathComponent("WireBAT-" + (traceID?.uuidString ?? "scan") + "-test.txt"), options: [.atomic, .completeFileProtection])
        }
    }
    func reject(_ reason: String) {
        signal(true)
        auto = false
        waiting = false
        status = reason
        field.add(reason)
        trace.append(reason)
        trace = Array(trace.suffix(32))
    }
    func name(_ p: CBPeripheral) -> String {
        UserDefaults.standard.string(forKey: "name." + p.identifier.uuidString) ?? names[p.identifier] ?? p.name ?? "Unnamed device"
    }
    func rename(_ item:BatteryRecord,_ raw:String) {
        let value = String(raw.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40))
        guard !value.isEmpty, let index = records.firstIndex(where:{ $0.id == item.id }) else { return }
        UserDefaults.standard.set(value,forKey:"name." + item.id.uuidString)
        fleet.records[index].name = value
        if UserDefaults.standard.string(forKey:"lastID") == item.id.uuidString {
            savedName = value
            UserDefaults.standard.set(value,forKey:"lastName")
        }
        syncWatch()
    }
    var notificationState:String { input?.isNotifying == true ? "Subscribed" : "Inactive" }
    @Published var ready = false
    @Published var scanning = false
    @Published var status = "Checking Bluetooth" { didSet { field.add(status); syncWatch() } }
    @Published var devices: [CBPeripheral] = []
    @Published var controlMessage:String?
    @Published private(set) var emergencyEvent:String?
    private var emergencyReplyAt:Date?
    private var cutoffBeforeReply:Double?
    private func observeEmergencyReply() {
        let now = Date()
        cutoffBeforeReply = sample.flatMap {
            $0.hasFreshCutoff(at:now) ? $0.output : nil
        }
        emergencyReplyAt = now
        emergencyEvent = "Emergency discharge reply received. Checking output…"
        field.add(emergencyEvent!)
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self, self.emergencyReplyAt == now else { return }
            self.emergencyReplyAt = nil
            self.emergencyEvent = "Emergency discharge reply received. Output unconfirmed."
            self.field.add(self.emergencyEvent!)
        }
        if !waiting && pendingSwitch == nil { request() }
    }
    private var pendingSwitch:(token:UUID,target:Bool,reserve:Bool)?
    private var acknowledged = false
    func canSwitch(_ id:UUID) -> Bool {
        guard !capturing else { return false }
        guard brand == .redodo, let p = active, p.identifier == id,
              p.name?.hasPrefix("R-12100DBHA90-") == true, firmware == "6.1.2",
              let s = sample, s.ordinaryOutput, s.dischargeEnabled != nil, s.fault == 0, s.protection == 0,
              s.amps == 0, s.percent > 25, (0...10).contains(Date().timeIntervalSince(s.date)),
              available, input?.isNotifying == true, output?.properties.contains(.write) == true, !waiting, pendingSwitch == nil else { return false }
        return true
    }
    func changeDischarge(_ id:UUID,to target:Bool,reserve:Bool = false) {
        guard canSwitch(id), (reserve ? sample?.reserveEnabled : sample?.dischargeEnabled) == !target, let p = active, let output,
              UIApplication.shared.applicationState == .active else {
            controlMessage = "No change sent. Check the latest reading."
            return
        }
        let token = UUID()
        pendingSwitch = (token,target,reserve)
        acknowledged = false
        controlMessage = "Waiting for controller…"
        let cmd:UInt8 = target ? 0x0c : 0x0d
        let bytes:Data
        if reserve {
            bytes = target ? Data([0,0,8,1,0x19,0x55,0xaa,0xaa,0xaa,0xaa,0xaa,0xc9])
                           : Data([0,0,8,1,0x19,0x55,0xaa,0x55,0x55,0x55,0x55,0x75])
        } else {
            bytes = Data([0,0,4,1,cmd,0x55,0xaa,cmd+4])
        }
        signal(false)
        logPacket("TX FFE2",bytes)
        p.writeValue(bytes,for:output,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self, self.pendingSwitch?.token == token else { return }
            self.pendingSwitch = nil
            self.controlMessage = "Change unconfirmed. Verify settings in Redodo."
            self.signal(true)
        }
    }
    @Published var active: CBPeripheral? {
        didSet {
            if capturing {
                recorder?.stop()
                captureStatus = "Armed · connect to record"
            }
            emergencyReplyAt = nil
            emergencyEvent = nil
            cutoffBeforeReply = nil
            controlMessage = pendingSwitch == nil ? nil : "Disconnected during change. Verify output."
            pendingSwitch = nil
            epoch = nil
            elite = nil
            epochCells = []
            auto = false
            firmware = ""
            response = ""
            if active != nil { history = [] }
            input = nil
            output = nil
            sample = nil
            available = false
            waiting = false
            ticket = UUID()
        }
    }
    @Published var sample: PackSample?
    @Published var available = false
    private var readTask = UIBackgroundTaskIdentifier.invalid
    func protectPendingRead() {
        guard waiting, readTask == .invalid else { return }
        readTask = UIApplication.shared.beginBackgroundTask(withName:"WireBAT battery read") { [weak self] in
            self?.finishReadTask()
        }
    }
    private func finishReadTask() {
        guard readTask != .invalid else { return }
        let id = readTask
        readTask = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }
    @Published var waiting = false {
        didSet {
            if waiting && UIApplication.shared.applicationState != .active { protectPendingRead() }
            if !waiting && readTask != .invalid {
                DispatchQueue.main.async { [weak self] in
                    if self?.waiting == false { self?.finishReadTask() }
                }
            }
        }
    }
    private var input: CBCharacteristic?
    private var output: CBCharacteristic?
    private var ticket = UUID()
    func request() {
        guard !capturing else { return }
        if pendingSwitch != nil && !acknowledged { return }
        guard let p = active, let input, available, !waiting else { return }
        lastPoll = Date()
        passive.removeAll()
        waiting = true
        command = 3
        response = ""
        packet.removeAll()
        status = "Waiting for status…"
        ticket = UUID()
        let id = ticket
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.ticket == id, self.waiting else { return }
            self.waiting = false
            self.signal(true)
            self.status = self.command == 4 ? "Status received • Cell read timed out" : "No response"
            if self.auto { self.status += " · Retrying" }
        }
        if input.isNotifying { query(p) }
        else { p.setNotifyValue(true, for: input) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if capturing {
            guard p === active, let recorder else { return }
            recorder.subscription(c,ok:error == nil && c.isNotifying)
            captureStatus = recorder.summary
            return
        }
        guard p === active, c === input, waiting else { return }
        guard error == nil, c.isNotifying else {
            waiting = false
            signal(true); status = error?.localizedDescription ?? "Notifications unavailable"
            return
        }
        query(p)
    }
    private func query(_ p: CBPeripheral) {
        guard !capturing else { return }
        guard p === active, let output, waiting, available else { return }
        let fast = output.properties.contains(.writeWithoutResponse)
        guard !fast || p.canSendWriteWithoutResponse else { reject("Bluetooth busy"); return }
        let bytes:Data
        switch brand {
        case .redodo: bytes = Data([0,0,4,1,0x13,0x55,0xaa,0x17])
        case .epoch: bytes = EpochReading.query(command)
        case .elite: bytes = EliteReading.request
        }
        logPacket("TX " + output.uuid.uuidString, bytes)
        signal(false)
        p.writeValue(bytes, for: output, type: fast ? .withoutResponse : .withResponse)
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard p === active, c === output, let error else { return }
        if pendingSwitch != nil {
            pendingSwitch = nil
            controlMessage = "Write failed. Check the battery before retrying."
            field.add(error.localizedDescription)
            signal(true)
        }
        if waiting { reject(error.localizedDescription) }
    }
    private func receiveEpoch(_ p: CBPeripheral, _ chunk: Data) {
        packet.append(chunk)
        response = packet.prefix(262).map { String(format:"%02X",$0) }.joined(separator:" ")
        do {
            guard let payload = try EpochReading.payload(packet, command) else { return }
            if command == 3 {
                let value = try EpochReading(payload)
                recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.soc,volts:value.volts,amps:value.amps))
                epochCache[p.identifier] = value
                cellCache[p.identifier] = []
                UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:"epoch." + p.identifier.uuidString)
                UserDefaults.standard.removeObject(forKey:"cells." + p.identifier.uuidString)
                epoch = value
                epochCells = []
                command = 4
                packet.removeAll()
                status = "Reading cells…"
                query(p)
            } else if let epoch {
                epochCells = try epoch.decodeCells(payload)
                cellCache[p.identifier] = epochCells
                UserDefaults.standard.set(epochCells,forKey:"cells." + p.identifier.uuidString)
                waiting = false
                status = "Status and cells received"
            }
        } catch { reject(command == 4 ? "Status received • Invalid cell reply" : "Unsupported or invalid JBD reply") }
    }
    @Published var details: [String] = []
    @Published var level: Int?
    init(_ fleet:Fleet,item:BatteryRecord?) {
        self.fleet = fleet
        super.init()
        ready = central.state == .poweredOn
        status = ready ? "Ready" : "Checking Bluetooth"
        guard let item else { return }
        brand = item.brand
        if brand == .redodo && UserDefaults.standard.bool(forKey:"passive." + item.id.uuidString) {
            capturing = true
            _ = recorderFor(item.id)
            captureStatus = "Armed · connect to record"
        }
        if let bytes = UserDefaults.standard.data(forKey: "lastPacket"),
           let stamp = UserDefaults.standard.object(forKey: "lastTime") as? Date {
            saved = PackSample(bytes, date: stamp)
            savedName = UserDefaults.standard.string(forKey: "lastName") ?? "Battery"
        }
        let defaults = UserDefaults.standard
        do {
            let key = item.id.uuidString
            if let bytes = defaults.data(forKey:"snapshot." + key) { snapshots[item.id] = try? JSONDecoder().decode(PackSample.self,from:bytes) }
            else if key == defaults.string(forKey:"lastID") { snapshots[item.id] = saved }
            if let bytes = defaults.data(forKey:"elite." + key) { eliteSnapshot = try? JSONDecoder().decode(EliteReading.self,from:bytes) }
            if let bytes = defaults.data(forKey:"epoch." + key) { epochCache[item.id] = try? JSONDecoder().decode(EpochReading.self,from:bytes) }
            do { logs[item.id] = try logStore.load(item.id) } catch { logErrors.insert(item.id) }
            if logs[item.id]?.isEmpty == true {
                if let r = snapshots[item.id] {
                    logs[item.id] = [BatteryPoint(date:r.date,percent:r.percent,volts:r.volts,amps:r.amps)]
                } else if let r = epochCache[item.id] {
                    logs[item.id] = [BatteryPoint(date:r.date,percent:r.soc,volts:r.volts,amps:r.amps)]
                }
            }
            cellCache[item.id] = defaults.array(forKey:"cells." + key) as? [Int]
        }
    }
    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        ready = manager.state == .poweredOn
        if !ready {
            devices = []
            scanning = false
            if let active { resumeID = active.identifier }
            active = nil
            level = nil
        }
        status = ready ? "Ready" : (manager.state == .unauthorized ? "Allow Bluetooth in Settings" : "Bluetooth unavailable")

    }
    func toggleScan() {
        if scanning {
            central.stopScan()
            status = "Scan stopped"
        } else {
            devices = []
            central.scanForPeripherals(withServices: nil)
            status = "Scanning…"
        }
        scanning.toggle()
    }
    func centralManager(_ manager: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning, !devices.contains(where: { $0.identifier == p.identifier }) else { return }
        names[p.identifier] = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        devices.append(p)
    }
    func connect(_ p: CBPeripheral, as choice: Brand) {
        guard ready, active == nil else { return }
        if let existing = records.first(where: { $0.id == p.identifier }), existing.brand != choice {
            status = "Already saved as " + existing.brand.rawValue + ". Forget it before changing brands."
            return
        }
        if self === fleet.scanner, let saved = fleet.sessions[p.identifier] {
            cancelScan()
            fleet.page = p.identifier.uuidString
            if saved.active == nil { saved.connect(p,as:choice) }
            return
        }
        resumeID = nil
        manuallyDisconnected = false
        traceID = p.identifier
        trace = []
        brand = choice
        pendingBrand = nil
        if scanning { toggleScan() }
        details = []
        level = nil
        active = p
        status = "Connecting…"
        p.delegate = self
        central.connect(p)
    }
    func disconnect() {
        manuallyDisconnected = true
        resumeID = nil
        if let p = active { central.cancelPeripheralConnection(p) }
        active = nil
        status = "Disconnected"
    }
    func centralManager(_ manager: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === active else { return }
        if self === fleet.scanner { remember(p) }
        status = capturing ? "Read-only capture" : "Connected"
        if capturing { recorder?.start(); captureStatus = recorder?.summary ?? "Capture unavailable" }
        p.discoverServices(nil)
    }
    func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === active else { return }
        active = nil
        status = error?.localizedDescription ?? "Disconnected"
    }
    func centralManager(_ manager: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === active else { return }
        active = nil
        status = error?.localizedDescription ?? "Connection failed"
    }
    func peripheral(_ p:CBPeripheral, didModifyServices invalidatedServices:[CBService]) {
        guard p === active, capturing else { return }
        recorder?.invalidate(invalidatedServices)
        p.discoverServices(nil)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === active else { return }
        if capturing, error != nil { recorder?.discoverError(); captureStatus = "Service discovery failed"; return }
        if let error { status = error.localizedDescription; return }
        let services = p.services ?? []
        let compatible = services.contains { service in
            switch brand {
            case .epoch: return service.uuid == CBUUID(string:"FF00")
            case .redodo: return service.uuid == CBUUID(string:"FFE0")
            case .elite: return EliteReading.channels(service.uuid.uuidString) != nil
            }
        }
        if !compatible { status = "No matching battery service · Check profile in Settings" }
        for service in services { p.discoverCharacteristics(nil, for:service) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === active else { return }
        if capturing {
            if error != nil { recorder?.discoverError(); captureStatus = "Incomplete discovery" }
            else { subscribe(p,service:service) }
            return
        }
        if let error { status = error.localizedDescription; return }
        if brand == .redodo, service.uuid == CBUUID(string: "FFE0") {
            let chars = service.characteristics ?? []
            input = chars.first { $0.uuid == CBUUID(string: "FFE1") && $0.properties.contains(.notify) }
            output = chars.first { $0.uuid == CBUUID(string: "FFE2") && $0.properties.contains(.writeWithoutResponse) }
            available = input != nil && output != nil
        }
        if brand == .elite, !available, let pair = EliteReading.channels(service.uuid.uuidString) {
            let chars = service.characteristics ?? []
            if let rx = chars.first(where: { $0.uuid == CBUUID(string:pair.0) && ($0.properties.contains(.notify) || $0.properties.contains(.indicate)) }),
               let tx = chars.first(where: { $0.uuid == CBUUID(string:pair.1) && ($0.properties.contains(.writeWithoutResponse) || $0.properties.contains(.write)) }) {
                input = rx
                output = tx
                available = true
            }
        }
        if brand == .epoch, service.uuid == CBUUID(string: "FF00") {
            let chars = service.characteristics ?? []
            input = chars.first { $0.uuid == CBUUID(string:"FF01") && ($0.properties.contains(.notify) || $0.properties.contains(.indicate)) }
            output = chars.first { $0.uuid == CBUUID(string:"FF02") && ($0.properties.contains(.writeWithoutResponse) || $0.properties.contains(.write)) }
            available = input != nil && output != nil
        }
        if available && !auto && !waiting && sample == nil && epoch == nil && input?.service === service {
            auto = true
        }
        for c in service.characteristics ?? [] {
            if service.uuid == CBUUID(string:"180A"), c.uuid == CBUUID(string:"2A26"), c.properties.contains(.read) { p.readValue(for:c) }
            field.add("Service \(service.uuid) characteristic \(c.uuid) flags=\(c.properties.rawValue)")
            details.append("\(service.uuid.uuidString) → \(c.uuid.uuidString) flags=\(c.properties.rawValue)")
            if service.uuid == CBUUID(string: "180F"), c.uuid == CBUUID(string: "2A19"),
               c.properties.contains(.read) { p.readValue(for: c) }
        }
    }
    private func saveElite(_ value:EliteReading,from p:CBPeripheral) {
        recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.percent,volts:value.volts,amps:value.amps))
        elite = value
        eliteSnapshot = value
        UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:"elite." + p.identifier.uuidString)
        status = "Elite reading received"
    }
    private func saveRedodo(_ value:PackSample, from p:CBPeripheral, bytes:Data) {
            recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.percent,volts:value.volts,amps:value.amps))
            field.add("Redodo cellC=\(value.celsius) board=\(value.board) cells=\(value.cells) protection=\(value.protection) fault=\(value.fault) balance=\(value.balance) output=\(value.output)")
            if let reply = emergencyReplyAt, (0...10).contains(value.date.timeIntervalSince(reply)),
               let previous = cutoffBeforeReply, value.outputState == "Recovery", value.protection == 0, value.fault == 0,
               value.output > previous {
                emergencyReplyAt = nil
                emergencyEvent = String(format:"Emergency discharge · output %.2f → %.2f V",previous,value.output)
                field.add(emergencyEvent!)
            } else if emergencyReplyAt == nil && value.outputState != "Recovery" {
                emergencyEvent = nil
            }
            if let pendingSwitch, acknowledged, value.ordinaryOutput, value.fault == 0, value.protection == 0, (pendingSwitch.reserve ? value.reserveEnabled : value.dischargeEnabled) == pendingSwitch.target {
                controlMessage = (pendingSwitch.reserve ? "Reserve" : "Discharge") + (pendingSwitch.target ? " enabled · confirmed" : " disabled · confirmed")
                self.pendingSwitch = nil
                field.add(controlMessage!)
            } else if pendingSwitch == nil { controlMessage = nil }
            field.add(String(format:"Status68=%02X Status70=%02X ",Int(value.outputByte ?? 0),Int(value.reserveByte ?? 0)) + value.outputState)
            field.add("Discharge=\(value.dischargeEnabled == true) reserve=\(value.reserveEnabled == true)")
            snapshots[p.identifier] = value
            UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:"snapshot." + p.identifier.uuidString)
            sample = value
            saved = value
            UserDefaults.standard.set(p.identifier.uuidString, forKey:"lastID")
            savedName = name(p)
            history.insert(value, at: 0)
            if history.count > 30 { history.removeLast() }
            UserDefaults.standard.set(bytes, forKey:"lastPacket")
            UserDefaults.standard.set(value.date, forKey:"lastTime")
            UserDefaults.standard.set(savedName, forKey:"lastName")
            status = "Reading received"
    }
    private func receivePush(_ p:CBPeripheral,_ chunk:Data) {
        let now = Date()
        if now.timeIntervalSince(passiveStart) > 3 { passive.removeAll() }
        if passive.isEmpty { passiveStart = now }
        passive.append(chunk)
        if brand == .elite {
            do {
                guard let value = try EliteReading.decode(passive) else { return }
                passive.removeAll()
                saveElite(value,from:p)
            } catch { passive.removeAll() }
            return
        }
        if brand == .redodo {
            guard passive.count >= 105 else { return }
            defer { passive.removeAll() }
            guard let r = PackSample(passive) else { return }
            saveRedodo(r,from:p,bytes:passive)
        } else {
            do {
                guard let body = try EpochReading.payload(passive,3) else { return }
                passive.removeAll()
                let r = try EpochReading(body)
                recordPoint(p.identifier,BatteryPoint(date:r.date,percent:r.soc,volts:r.volts,amps:r.amps))
                epochCache[p.identifier] = r
                UserDefaults.standard.set(try? JSONEncoder().encode(r),forKey:"epoch." + p.identifier.uuidString)
                epochCells = []
                cellCache[p.identifier] = []
                UserDefaults.standard.removeObject(forKey:"cells." + p.identifier.uuidString)
                epoch = r
                status = "Reading received"
            } catch { passive.removeAll() }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if capturing {
            guard p === active, let recorder, error == nil, let bytes = c.value,
                  c.properties.contains(.notify) || c.properties.contains(.indicate) else { return }
            if recorder.register(c) { recorder.subscription(c,ok:true) }
            if let reading = recorder.ingest(c,data:bytes,before:sample) {
                sample = reading
            }
            captureStatus = recorder.summary
            return
        }
        if p === active, field.current != nil {
            let hex = (c.value ?? Data()).map { String(format:"%02X",$0) }.joined(separator:" ")
            field.add("RX " + c.uuid.uuidString + " " + (error?.localizedDescription ?? hex))
        }
        if p === active, c.uuid == CBUUID(string:"2A26"), error == nil, let data = c.value {
            firmware = String(decoding:data.prefix(48),as:UTF8.self)
            return
        }
        if p === active, brand == .redodo, c === input, error == nil, let data = c.value,
           data.count == 9, data.starts(with:[0,0,5,1]), data.dropLast().reduce(UInt8(0),&+) == data.last {
            let b = Array(data)
            if data == Data([0,0,5,1,0x98,0x55,0xaa,0,0x9d]) {
                observeEmergencyReply()
                return
            }
            if let pendingSwitch, !acknowledged, b[4] == (pendingSwitch.reserve ? 0x99 : (pendingSwitch.target ? 0x8c : 0x8d)),
               b[5] == 0x55, b[6] == 0xaa, b[7] == 0 {
                acknowledged = true
                controlMessage = pendingSwitch.reserve ? "Checking reserve state…" : "Checking discharge state…"
                request()
            }
            return
        }
        // A notification can wake iOS after a poll timed out or between requests.
        if p === active, c === input, !waiting, auto, error == nil, let chunk = c.value {
            receivePush(p,chunk)
            return
        }
        if p === active, c === input, waiting {
            guard error == nil, let chunk = c.value else { auto = false; waiting = false; signal(true); status = "Read failed"; return }
            logPacket("RX " + c.uuid.uuidString, chunk)
            if brand == .epoch { receiveEpoch(p,chunk); return }
            if brand == .elite {
                packet.append(chunk)
                response = packet.prefix(133).map { String(format:"%02X",$0) }.joined(separator:" ")
                do {
                    guard let r = try EliteReading.decode(packet) else { return }
                    waiting = false
                    saveElite(r,from:p)
                } catch { reject("Unsupported Elite response · Check controller type") }
                return
            }
            if packet.isEmpty && chunk.count > 2 && chunk[chunk.startIndex + 2] != 0x65 {
                response = chunk.prefix(128).map { String(format:"%02X",$0) }.joined(separator:" ")
                return
            }
            packet.append(chunk)
            response = packet.prefix(128).map { String(format:"%02X",$0) }.joined(separator:" ")
            guard packet.count >= 105 else { return }
            waiting = false
            guard let value = PackSample(packet) else {
                auto = false
                signal(true); status = "Unrecognized response (\(packet.count) bytes)"
                return
            }
            saveRedodo(value,from:p,bytes:packet)
            return
        }
        guard p === active, c.uuid == CBUUID(string: "2A19") else { return }
        if let error { status = error.localizedDescription; return }
        guard let data = c.value, data.count == 1, let value = data.first, value <= 100 else { return }
        level = Int(value)
    }
}



// Candidate telemetry layout from csabaala/esphome-redodo-bms, pending pack validation.
struct PackSample: Codable {
    let volts, amps, remaining: Double
    let percent, celsius: Int
    let date: Date
    let cells: [Int]
    let dischargeEnabled, reserveEnabled: Bool?
    let outputByte, reserveByte: UInt8?
    var outputState: String {
        switch (outputByte, reserveByte) {
        case (0x80,0x61): return "Cutoff"
        case (0,0xe1): return "Recovery"
        case (0x80,0xe1): return "Off after recovery"
        case (0x80,0x21), (0x80,1): return "Off"
        case (0,0x21), (0,1): return "On"
        default: return "Unknown"
        }
    }
    func hasFreshCutoff(at now:Date) -> Bool {
        outputState == "Cutoff" && (0...10).contains(now.timeIntervalSince(date))
    }
    func liveNotice(at now:Date) -> String? {
        guard (0...10).contains(now.timeIntervalSince(date)) else { return nil }
        let warning = fault != 0 || protection != 0
        if hasFreshCutoff(at:now) { return warning ? "Output cutoff · BMS warning" : "Output cutoff detected" }
        return warning ? "BMS warning" : nil
    }
    func observation(at now:Date) -> String {
        guard (0...10).contains(now.timeIntervalSince(date)) else { return "No fresh reading" }
        return outputState + String(format:" · %d%% · output %.2f V · pack %.2f V · P %08X F %08X",percent,output,volts,protection,fault)
    }
    var ordinaryOutput: Bool { outputState == "On" || outputState == "Off" }
    var outputDetail: String {
        switch outputState {
        case "Cutoff": return "Output cutoff detected. The cause is unknown. Check Redodo for controller warnings."
        case "Recovery": return "This flag can persist after discharge changes. It does not confirm an active override."
        case "Off after recovery": return "Discharge is off. The recovery flag is still set."
        case "Off": return "Matches manual discharge off. Power reserve is reported separately."
        case "On": return "Discharge enabled. The reserve setting alone does not indicate a cutoff."
        default: return "Unrecognized controller state. Check the latest reading in Redodo."
        }
    }
    let board, cycles, health, protection, fault, balance: Int
    let full, total, output: Double
    var capacityValid: Bool { full > 0 && full <= 120 && (0...100).contains(percent) }
    // Keep raw remaining for saved snapshots. Redodo can report more than full.
    var estimatedRemaining: Double { full * Double(percent) / 100 }
    var estimate: String? {
        guard capacityValid, amps > 0.1, full > estimatedRemaining else { return nil }
        let minutes = Int(((full - estimatedRemaining) * 60 / amps).rounded(.up))
        return "At this current, about \(minutes / 60) h \(minutes % 60) min to full. Charging may slow."
    }
    var spread: Int { (cells.max() ?? 0) - (cells.min() ?? 0) }
    var state: String { abs(amps) < 0.05 ? "IDLE" : (amps > 0 ? "CHARGING" : "DISCHARGING") }
    init?(_ data: Data, date: Date = Date()) {
        self.date = date
        guard data.count == 105, data.starts(with: [0,0,0x65,1,0x93,0x55,0xaa]),
              data.dropLast().reduce(UInt8(0), &+) == data.last else { return nil }
        let bytes = Array(data)
        func word(_ i: Int) -> Int { Int(bytes[i]) + 256 * Int(bytes[i+1]) }
        func wide(_ i: Int) -> Int { word(i) + 65536 * word(i+2) }
        output = Double(wide(8)) / 1000
        volts = wide(12) == 0 ? output : Double(wide(12))/1000
        amps = Double(Int32(truncatingIfNeeded: wide(48))) / 1000
        remaining = Double(word(62)) / 100
        percent = word(90)
        celsius = Int(Int16(truncatingIfNeeded: word(52)))
        board = Int(Int16(truncatingIfNeeded: word(54)))
        full = Double(word(64))/100
        outputByte = bytes[68]; reserveByte = bytes[70]
        dischargeEnabled = bytes[68] & 0x80 == 0
        reserveEnabled = bytes[70] & 0x20 != 0
        protection = wide(76)
        fault = wide(80)
        balance = wide(84)
        health = word(92)
        cycles = wide(96)
        total = Double(wide(100))/1000
        cells = stride(from: 16, to: 48, by: 2).map(word).filter { $0 > 0 }
        guard cells.count == 4, cells.allSatisfy({ (1000...5000).contains($0) }),
              abs(Double(cells.reduce(0,+))/1000 - volts) < 0.6,
              output <= 18, percent <= 100, abs(amps) <= 500,
              (-60...120).contains(celsius) else { return nil }
    }
}


struct EpochReading: Codable {
    enum Failure: Error { case invalid }
    private(set) var date = Date()
    let volts, amps, remaining, full: Double
    let balanceMask: Int?
    let switches: Int?
    let manufacture: String?
    var balancingCells:[Int] {
        guard let balanceMask else { return [] }
        return (0..<count).compactMap { balanceMask & (1 << $0) == 0 ? nil : $0+1 }
    }
    var protections:[String] {
        let names = ["Cell overvoltage","Cell undervoltage","Pack overvoltage","Pack undervoltage","High charging temperature","Low charging temperature","High discharge temperature","Low discharge temperature","Charge overcurrent","Discharge overcurrent","Short circuit","Monitor fault","Software lock"]
        return names.indices.compactMap { flags & (1 << $0) == 0 ? nil : names[$0] }
    }
    let cycles, flags, soc, count: Int
    let temps: [Double]

    static func query(_ cmd: UInt8) -> Data {
        precondition(cmd == 3 || cmd == 4)
        return Data([0xdd,0xa5,cmd,0,0xff,0 &- cmd,0x77])
    }

    static func payload(_ data: Data, _ expected: UInt8) throws -> [UInt8]? {
        guard data.count <= 262 else { throw Failure.invalid }
        let b = Array(data)
        guard b.count >= 4 else { return nil }
        guard b[0] == 0xdd, b[1] == expected, b[2] == 0 else { throw Failure.invalid }
        let end = 4 + Int(b[3])
        guard b.count >= end+3 else { return nil }
        let sum = b[2..<end].reduce(0) { $0 + Int($1) }
        guard b.count == end+3, b[end+2] == 0x77, (sum + word(b,end)) % 65536 == 0 else { throw Failure.invalid }
        return Array(b[4..<end])
    }

    private static func word(_ b: [UInt8], _ i: Int) -> Int { Int(b[i])*256 + Int(b[i+1]) }
    init(_ b: [UInt8]) throws {
        guard b.count >= 23, b.count >= 23 + 2*Int(b[22]), b[19] <= 100, (1...32).contains(b[21]) else { throw Failure.invalid }
        volts = Double(Self.word(b,0))/100
        amps = Double(Int16(truncatingIfNeeded: Self.word(b,2)))/100
        remaining = Double(Self.word(b,4))/100
        full = Double(Self.word(b,6))/100
        cycles = Self.word(b,8)
        switches = Int(b[20])
        let stamp = Self.word(b,10)
        let day = stamp & 31, month = (stamp >> 5) & 15, year = (stamp >> 9) + 2000
        let calendar = Calendar(identifier:.gregorian)
        let parts = DateComponents(year:year,month:month,day:day)
        if parts.isValidDate(in:calendar) {
            manufacture = String(format:"%04d-%02d-%02d",year,month,day)
        } else { manufacture = nil }
        balanceMask = Self.word(b,12) | (Self.word(b,14) << 16)
        flags = Self.word(b,16)
        soc = Int(b[19])
        count = Int(b[21])
        temps = (0..<Int(b[22])).map { Double(Self.word(b,23+2*$0)-2731)/10 }
        guard volts > 0, volts <= Double(count)*5, full > 0 else { throw Failure.invalid }
    }
    func decodeCells(_ b: [UInt8]) throws -> [Int] {
        guard b.count == count*2 else { throw Failure.invalid }
        let values = (0..<count).map { Self.word(b,$0*2) }
        guard values.allSatisfy({ (1...5000).contains($0) }) else { throw Failure.invalid }
        return values
    }
}


struct PackIndicator {
    let name, icon, value, detail: String
    let attention: Bool
}

extension PackSample {
    // Evidence from the reading only. No inferred heater state or voltage cutoffs.
    var indicators: [PackIndicator] {
        let range = String(format:"%.3f–%.3f V", Double(cells.min() ?? 0)/1000, Double(cells.max() ?? 0)/1000)
        let flags = String(format:"Protection 0x%08X · Fault 0x%08X", protection, fault)
        return [
            PackIndicator(name:"Balance", icon:"scalemass",
                value:balance != 0 ? "Flag set" : (spread <= 1 ? "Balanced" : "Δ \(spread) mV"),
                detail:"Cell spread \(spread) mV. " + (balance == 0 ? "No balancing flags set." : String(format:"Balance flags 0x%08X",balance)), attention:balance != 0),
            PackIndicator(name:"Cells", icon:"battery.100percent.bolt",
                value:spread <= 1 && protection == 0 && fault == 0 ? "Matched" : String(format:"%.3f V",Double(cells.min() ?? 0)/1000), detail:"Lowest cell · " + "\(cells.count) cells reporting \(range). Individual cell fault codes are unconfirmed.", attention:false),
            PackIndicator(name:"BMS", icon:"cpu",
                value: fault != 0 ? "Fault flag" : (protection != 0 ? "Protection" : (ordinaryOutput ? "Normal" : outputState)),
                detail:outputDetail + " " + flags, attention:!ordinaryOutput || fault != 0 || protection != 0),
            PackIndicator(name:"Temp", icon:"thermometer.medium", value:protection == 0 && fault == 0 && (-1...0).contains(celsius) && (-1...0).contains(board) ? "Normal" : String(format:"%.0f°F",Double(celsius)*1.8+32),
                detail:"Matches the observed baseline only when marked normal. Heater activity unknown.", attention:protection != 0 || fault != 0)
        ]
    }
}

// Shared presentation values. Keep protocol-specific data separate from calculated values.
struct Dashboard {
    let redodo:PackSample?
    let epoch:EpochReading?
    let date:Date
    let percent,seriesCount:Int
    let cycles, protection:Int?
    let volts,amps,full:Double
    let cells:[Int]
    let temperatures:[Double]
    let indicators:[PackIndicator]
    var spread:Int { (cells.max() ?? 0) - (cells.min() ?? 0) }
    var state:String {
        if let r = redodo, r.outputState != "On" { return r.outputState.uppercased() }
        return abs(amps) < 0.05 ? "IDLE" : amps > 0 ? "CHARGING" : "DISCHARGING"
    }
    var capacityValid:Bool { redodo?.capacityValid ?? (full > 0) }
    var estimatedRemaining:Double { full * Double(percent) / 100 }
    var watts:Double { (redodo?.output ?? volts) * amps }
    var estimate:String? {
        if let redodo { return redodo.estimate }
        guard amps > 0.1, full > estimatedRemaining else { return nil }
        let minutes = Int(ceil((full-estimatedRemaining)*60/amps))
        return "At this current, about \(minutes/60) h \(minutes%60) min to full. Charging may slow."
    }
    init(_ r:PackSample) {
        redodo = r; epoch = nil; date = r.date; percent = r.percent; cycles = r.cycles
        volts = r.volts; amps = r.amps; full = r.full; cells = r.cells; seriesCount = r.cells.count
        temperatures = [Double(r.celsius),Double(r.board)]
        protection = r.protection; indicators = r.indicators
    }
    init(_ r:EpochReading, cells values:[Int]) {
        redodo = nil; epoch = r; date = r.date; percent = r.soc; cycles = r.cycles
        volts = r.volts; amps = r.amps; full = r.full; seriesCount = r.count
        let valid = values.count == r.count && values.allSatisfy { (1...5000).contains($0) }
        cells = valid ? values : []
        temperatures = r.temps; protection = r.flags
        let spread = (values.max() ?? 0) - (values.min() ?? 0)
        let active = (r.balanceMask ?? 0) != 0
        let balanceText = active ? "Balancing" : valid ? (spread == 0 ? "Equal" : "Δ \(spread) mV") : "Pending"
        let balanceDetail = !r.balancingCells.isEmpty ? "Balancing cells " + r.balancingCells.map(String.init).joined(separator:", ") : r.balanceMask.map { String(format:"Balance flags 0x%08X",$0) } ?? "Balance flags unavailable"
        let low = valid ? String(format:"%.3f V",Double(values.min() ?? 0)/1000) : "Pending"
        indicators = [
            PackIndicator(name:"Balance",icon:"scalemass",value:balanceText,
                detail:balanceDetail + (valid ? " · Spread \(spread) mV" : ""),attention:active),
            PackIndicator(name:"Cells",icon:"battery.100percent.bolt",value:low,
                detail:valid ? "Lowest of \(r.count) cells · \(low)" : "Waiting for individual cell voltages.",attention:false),
            PackIndicator(name:"BMS",icon:"cpu",value:r.flags == 0 ? "No flags" : "Protection",
                detail:([String(format:"Protection 0x%04X",r.flags)] + r.protections).joined(separator:" · "),attention:r.flags != 0),
            PackIndicator(name:"Self-heating",icon:"thermometer.medium",value:"Unknown",
                detail:"This reading does not identify heater activity.",attention:true)
        ]
    }
}

// Epoch 1.2 Elite live register block. Only function 03, no configuration commands.
struct EliteReading: Codable {
    let date:Date
    let volts, amps:Double
    let percent:Int
    let cells:[Int]
    let temperatures:[Double]
    let lowFirst:Bool
    static let uart = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    static func channels(_ service:String) -> (String,String)? {
        switch service {
        case "FF00": return ("FF01","FF02")
        case "FFF0": return ("FFF1","FFF2")
        case "FFE0": return ("FFE1","FFE1")
        case uart: return (uart.replacingOccurrences(of:"0001-",with:"0003-"),uart.replacingOccurrences(of:"0001-",with:"0002-"))
        default: return nil
        }
    }
    static func framed(_ payload:Data) -> Data {
        var crc:UInt16 = 0xffff
        for byte in payload {
            crc ^= UInt16(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xa001 : 0) }
        }
        return payload + Data([UInt8(truncatingIfNeeded:crc),UInt8(crc >> 8)])
    }
    static let request = framed(Data([1,3,0x10,0,0,64]))
    static func decode(_ data:Data) throws -> EliteReading? {
        guard data.count >= 3 else { return nil }
        guard data.starts(with:[1,3,128]),data.count <= 133 else { throw EpochReading.Failure.invalid }
        guard data.count == 133 else { return nil }
        guard framed(Data(data.dropLast(2))) == data else { throw EpochReading.Failure.invalid }
        let payload = Array(data.dropFirst(3))
        let candidates = [false,true].compactMap { low -> EliteReading? in
            func word(_ i:Int) -> Int {
                let base = i*2
                return Int(payload[base + (low ? 1 : 0)]) * 256 + Int(payload[base + (low ? 0 : 1)])
            }
            let count = word(7) & 255
            guard (1...36).contains(count), word(1) <= 1000, word(0) != 0, word(3) > 0 else { return nil }
            let cells = (0..<count).map { word(16+$0) }
            let volts = Double(word(3))/10
            let amps = Double(word(0)-30000)/10
            guard cells.allSatisfy({ (1000...5000).contains($0) }),
                  abs(Double(cells.reduce(0,+))/1000 - volts) < max(0.6,volts*0.04) else { return nil }
            let n = word(7) >> 8
            let temperatures = (0..<min(n,18)).compactMap { i -> Double? in
                let value = (word(52+i/2) >> (8*(i%2))) & 255
                return value <= 165 ? Double(value-40) : nil
            }
            return EliteReading(date:Date(),volts:volts,amps:amps,percent:Int((Double(word(1))/10).rounded()),cells:cells,temperatures:temperatures,lowFirst:low)
        }
        guard candidates.count == 1 else { throw EpochReading.Failure.invalid }
        return candidates[0]
    }
}

extension Dashboard {
    init(_ r:EliteReading, ratedAh:Double) {
        redodo = nil; epoch = nil; date = r.date; percent = r.percent
        volts = r.volts; amps = r.amps; cells = r.cells; seriesCount = r.cells.count
        temperatures = r.temperatures; full = ratedAh
        cycles = nil; protection = nil
        let spread = (r.cells.max() ?? 0) - (r.cells.min() ?? 0)
        let low = String(format:"%.3f V",Double(r.cells.min() ?? 0)/1000)
        indicators = [
            PackIndicator(name:"Balance",icon:"scalemass",value:spread == 0 ? "Equal" : "Δ \(spread) mV", detail:"Measured cell spread. Active balancing is unconfirmed.",attention:false),
            PackIndicator(name:"Cells",icon:"battery.100percent.bolt",value:low,detail:"Lowest of \(r.cells.count) cells · \(low)",attention:false),
            PackIndicator(name:"BMS",icon:"cpu",value:"Live data",detail:"Validated Elite register block. Protection state is unavailable.",attention:false),
            PackIndicator(name:"Self-heating",icon:"thermometer.medium",value:"Unknown",detail:"Heater state unavailable.",attention:true)
        ]
    }
}

// Per-pack receive path. No peripheral or write capability is held here.
final class PassiveCapture {
    private let folder:URL
    private var file:FileHandle?
    private var channels:[ObjectIdentifier:Int] = [:]
    private var fragments:[Int:(Date,Data)] = [:]
    private var nextChannel = 0
    private var enabled = Set<Int>()
    private var failed = Set<Int>()
    private var sequence = 0
    private var size = 0
    private let clock:ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f
    }()
    private(set) var current:URL?
    private(set) var issue:String?
    var summary:String {
        if let issue { return issue }
        return "\(enabled.count)/\(channels.count) subscribed · \(sequence) frames" +
            (failed.isEmpty ? "" : " · \(failed.count) unavailable")
    }
    init(root:URL) { folder = root.appendingPathComponent("Passive",isDirectory:true) }
    func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" && $0 != current }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func stop() {
        do { try file?.close() } catch { issue = "Capture close failed" }
        file = nil
        current = nil
        channels.removeAll()
        nextChannel = 0
        fragments.removeAll()
        enabled.removeAll()
        failed.removeAll()
    }
    deinit { try? file?.close() }
    func start() {
        stop()
        sequence = 0
        issue = nil
        size = 0
        rotate()
    }
    private func rotate() {
        do {
            try file?.close()
            file = nil
            current = nil
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let name = "BLE-" + clock.string(from:Date()).replacingOccurrences(of:":",with:"-") + "-" + UUID().uuidString.prefix(6) + ".jsonl"
            let url = folder.appendingPathComponent(name)
            try Data().write(to:url,options:[.withoutOverwriting,.completeFileProtectionUntilFirstUserAuthentication])
            file = try FileHandle(forWritingTo:url)
            current = url
            size = 0
        } catch { issue = "Cannot open capture · polling remains off" }
    }
    func register(_ c:CBCharacteristic) -> Bool {
        let key = ObjectIdentifier(c)
        guard channels[key] == nil else { return false }
        nextChannel += 1
        channels[key] = nextChannel
        return true
    }
    func invalidate(_ services:[CBService]) {
        for service in services {
            for c in service.characteristics ?? [] {
                if let n = channels.removeValue(forKey:ObjectIdentifier(c)) {
                    enabled.remove(n)
                    failed.remove(n)
                    fragments[n] = nil
                }
            }
        }
    }
    func subscription(_ c:CBCharacteristic, ok:Bool) {
        guard let channel = channels[ObjectIdentifier(c)] else { return }
        if ok { enabled.insert(channel); failed.remove(channel) }
        else { enabled.remove(channel); failed.insert(channel) }
    }
    func discoverError() { issue = "Incomplete Bluetooth discovery" }
    // Only reassemble FFE1 status packets. Keep the original callback boundaries in JSONL.
    func ingest(_ c:CBCharacteristic, data:Data, before:PackSample?, now:Date = Date()) -> PackSample? {
        guard let channel = channels[ObjectIdentifier(c)] else { return nil }
        let service = c.service?.uuid.uuidString ?? ""
        let uuid = c.uuid.uuidString
        var decoded:PackSample?
        var visible = Set<Int>()
        if service == "FFE0" && uuid == "FFE1" {
            var bytes = Data()
            if let (time,previous) = fragments[channel], (0...3).contains(now.timeIntervalSince(time)) {
                bytes = previous
            }
            if data.starts(with:[0,0,0x65,1,0x93,0x55,0xaa]) { bytes.removeAll() }
            let offset = bytes.count
            bytes.append(data)
            fragments[channel] = nil
            let header: [UInt8] = [0,0,0x65,1,0x93,0x55,0xaa]
            if bytes.count < 105 && bytes.prefix(7).elementsEqual(header.prefix(bytes.count)) {
                fragments[channel] = (now,bytes)
            } else if let sample = PackSample(bytes,date:now) {
                decoded = sample
                // Only known numeric measurements and status fields. No opaque tail or checksum.
                for i in data.indices {
                    switch offset+i {
                    case 0...6,8...23,48...55,62...65,68,70,76...87,90...93,96...103: visible.insert(i)
                    default: break
                    }
                }
            }
        } else if service == "180F" && uuid == "2A19" && data.count == 1 && data[0] <= 100 {
            visible.insert(0)
        }
        sequence += 1
        guard file != nil else { return decoded }
        let payload = data.indices.map { visible.contains($0) ? String(format:"%02X",data[$0]) : "XX" }.joined(separator:" ")
        func output(_ value:PackSample?) -> Any {
            guard let value else { return NSNull() }
            return ["output_v":value.output,"sample_time":clock.string(from:value.date)] as [String:Any]
        }
        let row:[String:Any] = [
            "schema_version":1,"sequence":sequence,"timestamp":clock.string(from:now),
            "direction":"battery→app","service_uuid":service,"uuid":uuid,"handle":NSNull(),
            "channel":channel,"payload_hex":payload,"length":data.count,"masked_bytes":data.count-visible.count,
            "delivery":c.properties.contains(.notify) && c.properties.contains(.indicate) ? "notify_or_indicate" : (c.properties.contains(.notify) ? "notify" : "indicate"),
            "before":output(before),"after":output(decoded ?? before),"updated_dashboard":decoded != nil
        ]
        do {
            var line = try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys])
            line.append(10)
            if size + line.count > 8_388_608 { rotate() }
            guard let file else { return decoded }
            try file.write(contentsOf:line)
            size += line.count
        } catch {
            issue = "Capture write failed · polling remains off"
            try? file?.close()
            file = nil
            current = nil
        }
        return decoded
    }
}
