import SwiftUI
import CoreBluetooth

private let accent = Color(red: 0.63, green: 0.94, blue: 0.24)
private let signalBlue = Color(red:0.35,green:0.72,blue:1)
private let alertRed = Color(red:1,green:0.30,blue:0.31)
private let surface = Color(red: 0.072, green: 0.089, blue: 0.081)
private let background = Color(red: 0.025, green: 0.035, blue: 0.031)

@main struct WireBAT: App {
    @State private var settingsPack: BatteryRecord?
    @StateObject private var radio = Fleet()
    @Environment(\.scenePhase) private var phase
    private var selectedPack: BatteryRecord? {
        radio.records.first { $0.id.uuidString == radio.page }
    }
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
                    let index = radio.records.firstIndex { $0.id.uuidString == radio.page }
                    Text("\((index ?? 0)+1) / \(radio.records.count)").font(.caption.monospacedDigit())
                        .lineLimit(1).opacity(index == nil ? 0 : 1).accessibilityHidden(index == nil)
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
                if !radio.records.isEmpty {
                    HStack(spacing:8) {
                        ForEach(radio.records) { battery in
                            Circle().fill(radio.page == battery.id.uuidString ? accent : Color.secondary.opacity(0.5))
                                .frame(width:7,height:7)
                        }
                        Image(systemName:"plus").font(.caption2.bold()).foregroundStyle(radio.page == "add" ? accent : Color.secondary)
                    }.padding(.vertical,6).accessibilityHidden(true)
                }
            }.background(background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible,for:.navigationBar)
            .toolbarBackground(.hidden,for:.navigationBar)
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { settingsPack = selectedPack } label: {
                        Image(systemName:"gearshape.fill")
                    }.accessibilityLabel("Battery settings")
                     .disabled(selectedPack == nil)
                     .opacity(selectedPack == nil ? 0 : 1)
                     .accessibilityHidden(selectedPack == nil)
                }
            }
            }.preferredColorScheme(.dark).tint(accent)
             .sheet(item:$settingsPack,onDismiss:{ radio.publishWidgets(force:true) }) { pack in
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

extension Radio {
    func dashboard(_ item:BatteryRecord, ratedAh:Double) -> Dashboard? {
        let current = active?.identifier == item.id
        if item.brand == .anker { return nil }
        if item.brand == .redodo {
            return ((current ? sample : nil) ?? snapshots[item.id]).map(Dashboard.init)
        }
        if item.brand == .elite {
            return ((current ? elite : nil) ?? eliteSnapshot).map { Dashboard($0,ratedAh:ratedAh) }
        }
        let live = current ? epoch : nil
        guard let r = live ?? epochCache[item.id] else { return nil }
        return Dashboard(r,cells:live == nil ? (cellCache[item.id] ?? []) : epochCells)
    }
}

struct HeatPreferences: DynamicProperty {
    @AppStorage var low: Int
    @AppStorage var high: Int
    @AppStorage var minimum: Int
    init(_ id: UUID) {
        _low = AppStorage(wrappedValue: HeatRange.low, "heatLow." + id.uuidString)
        _high = AppStorage(wrappedValue: HeatRange.high, "heatHigh." + id.uuidString)
        _minimum = AppStorage(wrappedValue: HeatRange.minimum, "heatMinimum." + id.uuidString)
    }
    var range: HeatRange { HeatRange(low:low, high:high, minimum:minimum) }
}

private struct PackPage: View {
    @ObservedObject var radio: Radio
    let record: BatteryRecord?
    @AppStorage("useCelsius") private var useCelsius = false
    @AppStorage private var threshold:Int
    @AppStorage private var ratedAh: Double
    @AppStorage private var ampLimit: Int
    init(radio:Radio,record:BatteryRecord?) {
        self.radio = radio
        self.record = record
        _threshold = AppStorage(wrappedValue:25,"warning." + (record?.id.uuidString ?? "picker"))
        _ratedAh = AppStorage(wrappedValue:0.0,"ratedAh." + (record?.id.uuidString ?? "picker"))
        _ampLimit = AppStorage(wrappedValue:100,"ampLimit." + (record?.id.uuidString ?? "picker"))
    }
    private func dashboard(_ item:BatteryRecord) -> Dashboard? {
        radio.dashboard(item,ratedAh:ratedAh)
    }
    private var connecting: Bool { current && radio.active?.state != .connected }
    private func connectionAction(_ title:String, _ item:BatteryRecord) -> some View {
        Button {
            if item.brand == .redodo && !connecting {
                radio.setRedodoLink(!current,for:item)
            } else if current { radio.disconnect() } else { radio.reconnect(item) }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal,10).frame(minWidth:108,minHeight:36)
                .background(accent.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent).disabled(!current && !radio.ready)
    }
    private func connectionCard(_ item:BatteryRecord) -> some View {
                            VStack(alignment:.leading, spacing:8) {
                                Text(item.brand.rawValue.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(accent)
                                Text(item.name).font(.title3.bold())
                                HStack(spacing:12) {
                                    SignalLamp(ready: current && radio.available, connecting: current && !radio.available,
                                               pulse: current ? radio.pulse : .distantPast, failed: radio.failed)
                                        .frame(width:42,height:42)
                                        .background(accent.opacity(current ? 0.14 : 0.06), in:RoundedRectangle(cornerRadius:11))
                                    Text(radio.status)
                                        .font(.system(size:15,weight:.semibold))
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2).minimumScaleFactor(0.8)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                    connectionAction(connecting ? "Cancel" : current ? "Disconnect" : "Connect", item).frame(minWidth:108,alignment:.trailing)
                                }
                            }.card()
    }
    var current: Bool { record != nil && radio.active?.identifier == record?.id }
    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 535 && proxy.size.width > proxy.size.height
            if record != nil && DashboardLane.split(width:proxy.size.width,height:proxy.size.height) {
                HStack(alignment:.top,spacing:14) {
                    column(.controls,wide:false)
                    column(.details,wide:false)
                }.padding(.horizontal,14)
            } else {
                column(.combined,wide:wide)
            }
        }
    }

    private func column(_ lane:DashboardLane,wide:Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment:.center,spacing:12)) : AnyLayout(VStackLayout(spacing:16))
        return ScrollView {
            VStack(alignment:.leading,spacing:lane == .combined ? 16 : 12) {
                if let item = record {
                    if lane != .details && (item.brand == .anker || dashboard(item) == nil) { connectionCard(item) }
                } else {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Your batteries").font(.title2.bold())
                        if radio.status != "Ready" { Text(radio.status).font(.caption).foregroundStyle(.secondary) }
                        BatteryPicker(radio: radio)
                        if radio.active != nil { Button("Cancel connection") { radio.disconnect() } }
                    }.card()
                }
                if let item = record {
                    let percent = item.brand == .anker ? radio.station?.percent : dashboard(item)?.percent
                    if lane != .details, current, radio.active?.state == .connected, let percent,
                       percent <= threshold, let last = radio.logs[item.id]?.last,
                       (0...10).contains(Date().timeIntervalSince(last.date)) {
                        Label("Low battery · \(percent)%",systemImage:"exclamationmark.triangle.fill")
                            .font(.subheadline.bold()).foregroundStyle(startOrange)
                    }
                    if item.brand == .anker {
                        StationPanel(radio:radio,id:item.id,celsius:useCelsius,lane:lane)

                    } else {
                        let live = current && (item.brand == .redodo ? radio.sample != nil : radio.epoch != nil || radio.elite != nil)
                        let display = dashboard(item)
                        if let sample = display {
                            if lane != .details, live, let pack = sample.redodo {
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
                            if lane != .details {
                                layout {
                                    connectionCard(item).frame(maxWidth:.infinity)
                                    ChargeCard(sample:sample,live:live,surgeStart:radio.surge.start,limit:item.brand == .redodo ? 100 : Double(ampLimit)).frame(maxWidth:.infinity)
                                }
                            }
                            if lane != .controls { IndicatorRow(sample:sample,cached:!live,id:item.id) }
                            if lane != .details && item.brand == .redodo { RedodoSwitches(radio:radio,id:item.id,connected:current) }
                            if lane != .controls {
                                LazyVGrid(columns: Array(repeating:GridItem(.flexible()),count:wide ? 4 : 2), spacing: 12) {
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
                                Trends(redodo:sample.redodo != nil,seriesCount:sample.seriesCount,ampLimit:Double(ampLimit),points:radio.logs[item.id] ?? [],saveError:radio.logErrors.contains(item.id)).card()
                                CellPanel(sample: sample)
                            }
                        } else if current && lane != .controls {
                            VStack(alignment: .center, spacing: 6) {
                                Text("Battery status").font(.headline)
                                Text(radio.brand == .redodo ? "—" : radio.level.map { "\($0)% from standard battery service" } ?? "No reading yet")
                                    .foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .center).card()
                        }
                        if lane != .details && display == nil && item.brand == .redodo {
                            RedodoSwitches(radio:radio,id:item.id,connected:current)
                        }
                        if lane != .details && (item.brand == .epoch || item.brand == .elite) {
                            PowerPanel(brand:item.brand,connected:current) { radio.disconnect() }
                        }
                    }
                }
                if record == nil, radio.active == nil, let choice = radio.pendingBrand, !radio.devices.isEmpty {
                    Text("Choose your " + choice.rawValue + " device").font(.caption.bold()).tracking(1).foregroundStyle(.secondary)
                    ForEach(radio.devices, id: \.identifier) { device in
                        Button { radio.connect(device, as: choice) } label: {
                            HStack {
                                Image(systemName: "battery.100percent").foregroundStyle(accent)
                                VStack(alignment: .leading) {
                                    Text(radio.name(device)).font(.headline)
                                    Text(String(device.identifier.uuidString.suffix(6))).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).card()
                        }.buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.vertical,16)
            .padding(.horizontal,lane == .combined ? 16 : 0)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .safeAreaInset(edge:.bottom) { Color.clear.frame(height:28) }
    }
    private func metric(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .center, spacing: 10) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .center).card()
    }
}
extension View {
    func card() -> some View {
        self.padding(16).background(surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

enum Brand: String, Codable, CaseIterable {
    case anker = "Anker"
    case redodo = "Redodo"
    case epoch = "Epoch"
    case elite = "Epoch Elite"
    var title:String {
        switch self {
        case .anker: return "Anker C300 AC"
        case .redodo: return rawValue
        case .epoch: return "Epoch Essential (JBD)"
        case .elite: return "Epoch Elite"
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
            if choice == .anker {
                Text("Select the three-outlet C300 AC (A1722). Disconnect Anker’s app first.").font(.caption).foregroundStyle(startOrange)
            }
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
                            Text(record.brand.title).font(.caption).foregroundStyle(.secondary)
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
            .confirmationDialog("Choose a battery", isPresented: $choosing, titleVisibility: .visible) {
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

private struct FlowMarkers: View {
    let level: Double
    let charging: Bool
    let rate: Double
    @State private var anchor = Date()
    @State private var offset = 0.0

    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/30)) { tick in
            Canvas { context, size in
                let radius = min(size.width,size.height)/2
                let center = CGPoint(x:size.width/2,y:size.height/2)
                let length = 0.82 * level
                let count = max(1,Int(ceil(level * (charging ? 2 : rate > 1 ? 5 : 3))))
                let time = offset + max(0,tick.date.timeIntervalSince(anchor)) * rate
                for index in 0..<count {
                    let t = (time + Double(index)/Double(count)).truncatingRemainder(dividingBy:1)
                    let angle = (0.34 + length * (charging ? t : 1-t)) * 2 * Double.pi
                    let point = CGPoint(x:center.x + radius*cos(angle),y:center.y + radius*sin(angle))
                    context.opacity = min(1,min(t,1-t)*9)
                    if charging {
                        var bolt = context.resolve(Image(systemName:"bolt.fill"))
                        bolt.shading = .color(.white)
                        context.draw(bolt,in:CGRect(x:point.x-4,y:point.y-6,width:8,height:12))
                    } else {
                        if rate > 1 {
                            var tail = Path()
                            tail.addArc(center:center,radius:radius,startAngle:.radians(angle),endAngle:.radians(angle + min(0.32, length*t*6.28)),clockwise:false)
                            context.stroke(tail,with:.color(.white.opacity(0.52)),lineWidth:3)
                        }
                        context.fill(Path(ellipseIn:CGRect(x:point.x-2.5,y:point.y-2.5,width:5,height:5)),with:.color(.white))
                    }
                }
            }
        }.onChange(of:rate) { previous, _ in
            let now = Date()
            offset = (offset + now.timeIntervalSince(anchor)*previous).truncatingRemainder(dividingBy:1)
            anchor = now
        }
    }
}

struct DialPanel<Content: View>: View {
    let date: Date?
    let temperature: Double?
    @AppStorage("useCelsius") private var celsius = false
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        Color.clear.aspectRatio(1.9,contentMode:.fit)
            .frame(maxWidth:330)
            .frame(maxWidth:.infinity)
            .overlay {
                GeometryReader { geometry in
                    let diameter = geometry.size.height
                    let side = max(0,(geometry.size.width - diameter)/2 - 8)
                    ZStack(alignment:.bottom) {
                        content(diameter)
                        HStack(alignment:.bottom,spacing:0) {
                            if let date {
                                VStack(alignment:.leading,spacing:2) {
                                    Text(date.formatted(date:.numeric,time:.omitted))
                                    Text(date.formatted(date:.omitted,time:.standard))
                                }
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width:side,alignment:.leading)
                                .accessibilityElement(children:.combine)
                            }
                            Spacer(minLength:0)
                            if let temperature, temperature.isFinite {
                                Label(String(format:"%.0f",celsius ? temperature : temperature*1.8+32) + (celsius ? "°C" : "°F"),systemImage:"thermometer.medium")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(startOrange)
                                    .frame(width:side,alignment:.trailing)
                            }
                        }.lineLimit(1).minimumScaleFactor(0.65)
                    }.frame(width:geometry.size.width,height:diameter)
                }
            }.card()
    }
}

struct ChargeDial: View {
    let diameter: CGFloat
    let percent:Int?
    let status:String
    var duration:String? = nil
    let load: Double
    let flow: DialFlow
    var surgeStart: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    private var tint:Color {
        switch flow.band(percent) {
        case .offline: return .gray
        case .low: return .yellow
        case .critical: return alertRed
        case .charging: return .green
        case .discharging: return signalBlue
        case .idle: return lime
        }
    }
    var body:some View {
        let level = packFillFraction(percent ?? 0)
        ZStack {
            Circle().trim(from:0,to:0.82).stroke(Color.secondary.opacity(0.22),style:StrokeStyle(lineWidth:10,lineCap:.round)).rotationEffect(.degrees(122.4))
            let ring = Circle().trim(from:0,to:0.82 * level)
            let style = StrokeStyle(lineWidth:10,lineCap:.round)
            if let surgeStart, flow == .discharging {
                TimelineView(.animation(minimumInterval:1.0/24,paused:phase != .active)) { tick in
                    let elapsed = max(0,tick.date.timeIntervalSince(surgeStart))
                    let progress = Surge.progress(elapsed)
                    let color = Color(red:1, green:0.85-0.69*progress, blue:0.08)
                    ring.stroke(color,style:style).rotationEffect(.degrees(122.4))
                        .opacity(level > 0 ? Surge.intensity(elapsed,reduce:reduceMotion) : 0)
                }
            } else {
                ring.stroke(tint,style:style).rotationEffect(.degrees(122.4)).opacity(level > 0 ? 1 : 0)
            }
            if !reduceMotion && phase == .active && flow.moving && load > 0 && level > 0 {
                FlowMarkers(level:level,charging:flow == .charging,rate:surgeStart == nil ? DialFlow.rate(load) : 1.7)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            VStack(spacing:2) {
                Text(percent.map { String($0)+"%" } ?? "—").font(.system(size:diameter*0.295,weight:.bold,design:.rounded)).foregroundStyle(tint)
                if let duration {
                    Text(duration).font(.system(size:diameter*0.105,weight:.semibold,design:.rounded)).monospacedDigit()
                }
                Text(status).font(.system(size:diameter*0.085,weight:.bold)).foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal,10)
            Image(systemName:"bolt.fill").font(.system(size:diameter*0.12,weight:.bold)).foregroundStyle(tint).offset(y:diameter*0.41)
        }.frame(width:diameter,height:diameter)
        .accessibilityElement(children:.combine)
    }
}

private struct ChargeCard: View {
    let sample: Dashboard
    let live: Bool
    let surgeStart: Date?
    let limit: Double
    var body:some View {
        DialPanel(date:sample.date,temperature:sample.temperatures.first) { diameter in
            TimelineView(.periodic(from:.now,by:1)) { tick in
                let time = live ? sample.dialTime(at:tick.date) : nil
                let age = tick.date.timeIntervalSince(sample.date)
                let flow = DialFlow(state:sample.state,live:live,age:age)
                let surge = flow == .discharging && sample.redodo != nil ? surgeStart : nil
                ChargeDial(diameter:diameter,percent:sample.percent,status:surge != nil ? "SURGE" : time?.label ?? sample.state,
                           duration:surge != nil ? String(format:"%.0f A",abs(sample.amps)) : time?.duration,
                           load:abs(sample.amps)/max(1,limit), flow:flow,surgeStart:surge)
            }
        }
    }
}

private struct EmergencyControl: View {
    @ObservedObject var radio:Radio
    let id:UUID
    let connected:Bool
    @Environment(\.scenePhase) private var phase
    @State private var intent:UUID?
    var body:some View {
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    let fresh = connected && radio.sample.map { (0...10).contains(tick.date.timeIntervalSince($0.date)) } == true
                    let ready = fresh && phase == .active && radio.canRecover(id)
                    let confirming = ready && intent != nil && radio.validIntent(intent)
                    VStack(spacing:4) {
                        if confirming {
                            Text("Restore power?").font(.caption.bold())
                            Text("Loads off?").font(.caption2)
                            HStack(spacing:6) {
                                Button { intent = nil } label: {
                                    Image(systemName:"xmark").frame(width:44,height:44)
                                }.accessibilityLabel("Cancel emergency discharge")
                                Button {
                                    if let intent, phase == .active, connected {
                                        radio.confirmRecovery(id,intent)
                                    }
                                    intent = nil
                                } label: {
                                    Image(systemName:"checkmark").frame(width:44,height:44)
                                        .background(alertRed.opacity(0.18),in:RoundedRectangle(cornerRadius:9))
                                }.disabled(!radio.rechecked(id,intent))
                                 .accessibilityLabel("Confirm emergency discharge")
                            }
                        } else {
                            Button {
                                if ready { intent = radio.armRecovery(id) }
                            } label: {
                                VStack(spacing:4) {
                                    Image(systemName:"bolt.shield.fill").font(.title2)
                                    Text("Emergency Discharge").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal,4)
                                    if ready { Text("Review").font(.caption2) }
                                }.frame(maxWidth:.infinity,minHeight:112).contentShape(Rectangle())
                            }.disabled(!ready)
                        }
                    }.multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).frame(maxWidth:.infinity,minHeight:112)
                    .buttonStyle(.plain).foregroundStyle(ready ? alertRed : Color.gray)
                    .background((ready ? alertRed : Color.gray).opacity(ready ? 0.22 : 0.12),in:RoundedRectangle(cornerRadius:14))
                    .onChange(of:phase) { _,_ in intent = nil }
                    .onDisappear { intent = nil }
                }
                .id(id)
            if radio.validIntent(intent) {
                Text("Power can return immediately. Confirm only after removing loads and resolving the cause of the cutoff.").font(.caption.bold()).foregroundStyle(startOrange)
            }
    }
}

private struct RedodoSwitches: View {
    @ObservedObject var radio: Radio
    let id: UUID
    let connected: Bool
    @Environment(\.scenePhase) private var phase
    private struct Intent {
        let reserve: Bool
        let wake: Bool
        let target: Bool
        let expires: Date
    }
    @State private var pending: Intent?
    private func control(_ reserve: Bool, state: Bool?, now: Date, wake:Bool = false) -> some View {
        let title = wake ? "Wake" : reserve ? "Power Reserve" : "Discharge"
        let color = wake ? signalBlue : reserve ? startOrange : lime
        let ready = connected && phase == .active && state != nil && (!wake || state == false) && radio.canSwitch(id,reserve:reserve,target:state == false)
        let shape = RoundedRectangle(cornerRadius:15)
        return Group {
            if let action = pending, action.reserve == reserve, action.wake == wake, action.expires > now, state == !action.target {
                VStack(spacing:7) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(wake ? "Enable output?" : action.target ? "Turn on?" : "Turn off?").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing:10) {
                        Button { pending = nil } label: {
                            Image(systemName:"xmark").frame(maxWidth:.infinity,minHeight:44)
                                .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                        }.accessibilityLabel("Cancel " + title)
                        Button {
                            guard ready, action.expires > Date(), pending?.expires == action.expires else { return }
                            pending = nil
                            if wake { radio.wakeOutput(id) } else { radio.changeDischarge(id,to:action.target,reserve:reserve) }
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
                    pending = Intent(reserve:reserve,wake:wake,target:!state,expires:Date().addingTimeInterval(12))
                } label: {
                    VStack(spacing:7) {
                        Image(systemName:wake ? "sunrise.fill" : reserve ? "battery.25percent" : "bolt.horizontal.fill").font(.title3).foregroundStyle(color)
                        Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        if !wake, let state { Text(state ? "ON" : "OFF").font(.caption.bold()).foregroundStyle(color) }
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
                    VStack(alignment:.center,spacing:12) {
                        Text("DEVICE CONTROLS").font(.caption.bold()).tracking(1.2).foregroundStyle(lime)
                        if fresh, let event = radio.emergencyEvent {
                            Label(event,systemImage:"bolt.shield.fill").font(.subheadline).foregroundStyle(startOrange)
                        }
                        if fresh, let reading = r, !reading.switchStateKnown, !reading.hasFreshCutoff(at:tick.date) {
                            LabeledContent("Output",value:reading.outputState).foregroundStyle(startOrange)
                            Text(reading.outputDetail).font(.caption)
                        }
                        HStack(alignment:.top,spacing:10) {
                            control(false,state:fresh ? r?.dischargeEnabled : nil,now:tick.date,wake:true)
                            VStack(spacing:6) {
                                EmergencyControl(radio:radio,id:id,connected:connected && (pending?.expires ?? .distantPast) <= tick.date)
                            }.frame(maxWidth:.infinity)
                        }
                        HStack(spacing:10) {
                            control(false,state:fresh ? r?.dischargeEnabled : nil,now:tick.date)
                            control(true,state:fresh ? r?.reserveEnabled : nil,now:tick.date)
                        }
                        if let action = pending, tick.date < action.expires {
                            Text("Engine off. Disconnect loads and chargers. " + (action.reserve ? (action.target ? "Reserve can interrupt output near 25%." : "Starting capacity will no longer be reserved.") : (action.target ? "This can energize the terminals." : "This interrupts output.")))
                                .font(.caption).foregroundStyle(startOrange)
                        }
                        if radio.capturing || fresh || radio.controlMessage != nil {
                            Text(radio.capturing ? "Read-only capture · controls and polling paused" : radio.controlMessage ?? "Confirm changes with the engine off and loads disconnected.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.multilineTextAlignment(.center).card()
                }
                .onDisappear { pending = nil }
                .onChange(of:phase) { _,_ in pending = nil }
                .onChange(of:connected) { _,_ in pending = nil }
                .onChange(of:id) { _,_ in pending = nil }
    }
}

private struct PowerPanel: View {
    let brand:Brand
    let connected:Bool
    let release:() -> Void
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
        Control("Power Reserve","battery.25percent",startOrange,"Redodo describes a starting reserve of about 25%. Confirm changes below."),
        Control("Self-heating","thermometer.medium",startOrange,"Self-heating is automatic. This indicator is read-only."),
        Control("Cutoff","battery.0percent",.cyan,"The controller cutoff is separate from the warning in Settings. An adjustable cutoff has not been confirmed."),
        Control("Override","bolt.shield.fill",alertRed,"Redodo calls this Emergency Discharge. Review the red button in Device Controls after resolving the cutoff."),
        Control("Turn off","power",Color(red:1,green:0.30,blue:0.31),"Turn Off is in Redodo. Disconnecting Bluetooth here leaves the battery powered as before.")
    ]
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if brand == .epoch || brand == .elite {
                Label("Battery guide",systemImage:"info.circle").font(.headline)
                Text("Tap for details. Epoch controls are unverified.").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                    ForEach(controls.indices,id: \.self) { index in tile(index) }
                }
                if let selected {
                    VStack(alignment:.leading,spacing:6) {
                        Label(controls[selected].title,systemImage:"info.circle").foregroundStyle(controls[selected].tint)
                        Text("WireBAT has no verified Epoch command for this feature. Check your controller’s app for availability.").font(.subheadline)
                    }.frame(maxWidth:.infinity,alignment:.leading).card()
                }
            }
            if connected {
                Button(action:release) {
                    Label("Disconnect \(brand.rawValue)",systemImage:"antenna.radiowaves.left.and.right.slash")
                        .font(.subheadline.bold()).frame(maxWidth:.infinity).padding(.vertical,6)
                }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius:12))
            }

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
    private var heat: HeatPreferences
    init(sample:Dashboard,cached:Bool,id:UUID) {
        self.sample = sample
        self.cached = cached
        heat = HeatPreferences(id)
    }
    private func tint(for item:PackIndicator) -> Color {
        switch item.name {
        case "Balance": return item.attention ? startOrange : signalBlue
        case "BMS": return item.attention ? alertRed : .mint
        case "Cells": return item.attention ? startOrange : lime
        case "Self-heating":
            switch item.value {
            case "Normal": return .green
            case "Cold", "≈ Off", "Off": return signalBlue
            case "≈ Enabled", "Enabled": return startOrange
            default: return .secondary
            }
        default: return .secondary
        }
    }
    @State private var selection: Int?
    var body: some View {
        let items = (sample.redodo?.indicators(heat:heat.range, live:!cached) ?? sample.indicators).dashboardOrder
        VStack(alignment:.leading, spacing:10) {
            HStack(spacing:4) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let tint = self.tint(for:item)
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
                Text(items[selection].detail)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
            }
        }
    }
}

private struct CellBattery: View {
    let percent: Int
    private let casing = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        VStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(LinearGradient(colors: [.gray, .white, .gray, .white.opacity(0.5)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 14, height: 5)
            ZStack {
                Color.black.opacity(0.65)
                GeometryReader { box in
                    let height = box.size.height * CGFloat(packFillFraction(percent))
                    LinearGradient(colors: [accent, accent.opacity(0.46), accent.opacity(0.72)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height:height)
                        .overlay(alignment:.top) {
                            if height > 0 { Rectangle().fill(accent).frame(height:min(1.5,height)) }
                        }
                        .frame(maxHeight:.infinity,alignment:.bottom)
                }.padding(1.5)
                LinearGradient(colors: [.white.opacity(0.14), .clear, .black.opacity(0.26), .clear, .white.opacity(0.10)],
                               startPoint: .leading, endPoint: .trailing)
                Text("\(percent)%").font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,2)
                    .foregroundStyle(.white).shadow(color:.black,radius:2)
            }
            .frame(width: 38, height: 58)
            .clipShape(casing)
            .overlay(casing.strokeBorder(accent, lineWidth: 1.2))
            .overlay(casing.strokeBorder(accent.opacity(0.6), lineWidth: 3).blur(radius: 3).clipShape(casing))
            .shadow(color: accent.opacity(0.22), radius: 5)
        }.accessibilityHidden(true)
    }
}

private struct CellPanel: View {
    let sample: Dashboard
    @Environment(\.dynamicTypeSize) private var typeSize

    private func tile(_ index: Int) -> some View {
        let voltage = String(format: "%.3f V", Double(sample.cells[index]) / 1000)
        return HStack(spacing: 10) {
            CellBattery(percent: sample.percent)
            VStack(alignment: .leading, spacing: 5) {
                Text("Cell \(index + 1)").font(.subheadline.weight(.medium))
                Text(voltage).font(.title3.bold().monospacedDigit())
            }.lineLimit(1).minimumScaleFactor(0.72)
        }
        .padding(.vertical, 12).padding(.horizontal, 7)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cell \(index + 1), \(voltage), pack charge \(sample.percent) percent")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                LabeledContent("Cell voltages", value: sample.cells.isEmpty ? "Pending" : "Δ \(sample.spread) mV").font(.headline)
                if !sample.cells.isEmpty, let balance = sample.indicators.first(where: { $0.name == "Balance" }),
                   !balance.value.hasPrefix("Δ") {
                    Text(balance.value).font(.subheadline)
                        .foregroundStyle(balance.attention ? startOrange : accent)
                }
            }
            if !sample.cells.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize >= .xxLarge ? 210 : 134), spacing: 7)], spacing: 7) {
                    ForEach(sample.cells.indices, id: \.self) { i in tile(i) }
                }.padding(.horizontal, -7)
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
            data["station"] = item.brand == .anker
            if item.brand == .anker, let r = station ?? logs[item.id]?.last?.station {
                data["date"] = r.date
                if let input = r.values[173], let output = r.values[174] {
                    data["power"] = String(format:"%+d W",input-output)
                }
                data["charge"] = "\(r.percent)%"
                data["voltage"] = "\(r.values[173] ?? 0) W"
                data["current"] = "\(r.values[174] ?? 0) W"
            } else if item.brand == .redodo, let r = snapshots[item.id] {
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
        if let r = point.station { field.add("SOLIX SOC=\(r.percent)% input=\(r.values[173] ?? -1) output=\(r.values[174] ?? -1)") } else { field.add("SOC=\(point.percent)% V=\(point.volts) A=\(point.amps)") }
        point.background = UIApplication.shared.applicationState == .background
        guard records.contains(where:{ $0.id == id }) else { return }
        if let last = logs[id]?.last, last.date >= point.date { return }
        let previous = logs[id]?.last?.date
        logs[id,default:[]].append(point)
        fleet.publishWidgets(force:previous == nil || logs[id]?.dropLast().last?.percent != point.percent)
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
            wakeQuery = nil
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
            wakeQuery = nil
            review = nil
            sentRecovery = nil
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
        for key in ["snapshot.","epoch.","elite.","ratedAh.","cells.","warning.","ampLimit.","heatLow.","heatHigh.","heatMinimum."] { UserDefaults.standard.removeObject(forKey:key + item.id.uuidString) }

        UserDefaults.standard.removeObject(forKey: "name." + item.id.uuidString)
        if UserDefaults.standard.string(forKey:"lastID") == item.id.uuidString {
            saved = nil
            history = []
            for key in ["lastID","lastName","lastTime","lastPacket"] { UserDefaults.standard.removeObject(forKey:key) }
        }
    }
    // The header follows the Bluetooth session. Output commands have separate confirmations.
    func redodoLinked(_ id:UUID) -> Bool {
        brand == .redodo && active?.identifier == id && active?.state == .connected
    }
    func setRedodoLink(_ on:Bool, for item:BatteryRecord) {
        guard item.brand == .redodo, fleet.sessions[item.id] === self else { return }
        if on {
            guard active == nil else { return }
            reconnect(item)
        } else if redodoLinked(item.id) {
            disconnect()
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
    private var solix = SolixSession()
    @Published var station:StationReading?
    @Published private(set) var stationNotice = ""
    private var stationAction:(key:UUID,op:Int,value:Int)?
    private var stationModel = false
    var stationReady:Bool { stationModel && solix.ready && available && stationAction == nil && !capturing }
    private func stationFail(_ reason:String) {
        signal(true)
        status = reason
        auto = false
        available = false
        stationAction = nil
        station = nil
        solix = SolixSession()
        input = nil
        output = nil
    }
    @discardableResult private func stationSend(_ data:Data) -> Bool {
        guard brand == .anker, !capturing, let p = active, p.state == .connected, let output,
              output.uuid.uuidString == SolixSession.tx, input?.isNotifying == true else { return false }
        let acknowledged = output.properties.contains(.write)
        guard acknowledged || (output.properties.contains(.writeWithoutResponse) && p.canSendWriteWithoutResponse) else {
            stationFail("Bluetooth busy · reconnect")
            return false
        }
        field.add("SOLIX TX · step \(solix.step) · \(data.count) bytes")
        p.writeValue(data,for:output,type:acknowledged ? .withResponse : .withoutResponse)
        signal(false)
        return true
    }
    func setStation(_ id:UUID,op:Int,value:Int,expected:Int?,session:ObjectIdentifier) {
        guard stationReady, active?.identifier == id, session == ObjectIdentifier(solix),
              UIApplication.shared.applicationState == .active, let station,
              (0...10).contains(Date().timeIntervalSince(station.date)),
              (op != 68 || (station.chargeLimit != nil && station.chargeLimit != value)),
              ([70,76,82].contains(op) || (expected != nil && station.values[Self.stationKey(op)] == expected)),
              let bytes = try? solix.command(op,value) else { stationNotice = "Command not sent"; return }
        let key = UUID()
        stationAction = (key,op,value)
        guard stationSend(bytes) else {
            stationAction = nil
            stationNotice = "Send failed"
            return
        }
        stationNotice = "Command sent"
        if [70,76,82].contains(op) {
            DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
                if self?.stationAction?.key == key { self?.stationAction = nil }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
            if self?.stationAction?.key == key { self?.request() }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+9) { [weak self] in
            guard let self, self.stationAction?.key == key else { return }
            self.stationAction = nil
            self.stationNotice = "Send unconfirmed"
        }
    }
    var stationSession:ObjectIdentifier { ObjectIdentifier(solix) }
    static func stationKey(_ op:Int) -> Int { [68:198,74:183,75:193,79:207][op] ?? -1 }
    private func receiveStation(_ p:CBPeripheral,_ bytes:Data) {
        field.add("SOLIX RX · step \(solix.step) · \(bytes.count) bytes")
        do {
            let session = solix
            for d in try session.receive(bytes) {
                guard session === solix else { return }
                stationSend(d)
            }
            if !solix.ready { status = "Pairing · step \(solix.step)"; return }
            guard let r = solix.reading, station?.date != r.date else { return }
            station = r
            if let v = r.values[177] { firmware = String(v).map(String.init).joined(separator:".") }
            if let change = stationAction, r.values[Self.stationKey(change.op)] == change.value {
                stationAction = nil
                stationNotice = "Command confirmed"
            }
            if r.values[183] == nil || r.values[193] == nil { stationModel = false }
            status = stationModel ? "Reading received" : "Reading received · model unconfirmed"
            recordPoint(p.identifier,BatteryPoint(date:r.date,percent:r.percent,volts:0,amps:0,station:r))
            signal(false)
            if !available { available = true; auto = true }
        } catch { stationFail("SOLIX session unsupported · step \(solix.step)") }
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
        (["WireBAT 0.13.1 (25) • " + brand.rawValue, status] + details.sorted() + trace).joined(separator: "\n")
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
    private var review: (key:UUID, start:Date)?
    private var sentRecovery: UUID?
    func validIntent(_ key:UUID?) -> Bool {
        guard let review, key == review.key else { return false }
        return (0..<12).contains(Date().timeIntervalSince(review.start))
    }
    func canRecover(_ id:UUID) -> Bool {
        guard wakeQuery == nil, !capturing, brand == .redodo, let p = active, p.identifier == id,
              p.state == .connected, p.name?.hasPrefix("R-12100DBHA90-") == true,
              firmware == "6.1.2", available, input?.isNotifying == true,
              output?.properties.contains(.write) == true, pendingSwitch == nil,
              emergencyReplyAt == nil, sentRecovery == nil,
              UIApplication.shared.applicationState == .active,
              let sample, sample.recoveryCandidate else { return false }
        return true
    }
    func armRecovery(_ id:UUID) -> UUID? {
        guard canRecover(id) else { return nil }
        let key = UUID()
        review = (key,Date())
        if !waiting { request() }
        return key
    }
    func rechecked(_ id:UUID,_ key:UUID?) -> Bool {
        guard validIntent(key), canRecover(id), !waiting, let review, let sample else { return false }
        return sample.date > review.start && Date().timeIntervalSince(sample.date) < 5
    }
    func confirmRecovery(_ id:UUID,_ key:UUID) {
        guard rechecked(id,key), let p = active, let output else { review = nil; return }
        review = nil
        sentRecovery = key
        emergencyEvent = "Command sent"
        let bytes = Data([0,0,4,1,0x18,0x55,0xaa,0x1c])
        signal(false)
        logPacket("TX FFE2",bytes)
        p.writeValue(bytes,for:output,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self, self.sentRecovery == key else { return }
            self.emergencyEvent = "Send unconfirmed · Check output"
            self.field.add(self.emergencyEvent!)
        }
    }
    private static let emergencyAck = Data([0,0,5,1,0x98,0x55,0xaa,0,0x9d])
    private func trackRecovery(_ value:PackSample) {
            if let reply = emergencyReplyAt, (0...10).contains(value.date.timeIntervalSince(reply)),
               let previous = cutoffBeforeReply, value.outputState == "Recovery", value.protection == 0, value.fault == 0,
               value.output >= 10, value.output > previous {
                emergencyReplyAt = nil
                emergencyEvent = String(format:"Emergency discharge · output %.2f → %.2f V",previous,value.output)
                field.add(emergencyEvent!)
            } else if sentRecovery == nil && emergencyReplyAt == nil && value.outputState != "Recovery" {
                emergencyEvent = nil
            }
    }
    private func observeEmergencyReply() {
        review = nil
        sentRecovery = nil
        let now = Date()
        cutoffBeforeReply = sample.flatMap {
            $0.hasFreshCutoff(at:now) ? $0.output : nil
        }
        emergencyReplyAt = now
        emergencyEvent = "Reply received · Checking output…"
        field.add(emergencyEvent!)
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self, self.emergencyReplyAt == now else { return }
            self.emergencyReplyAt = nil
            self.emergencyEvent = "Reply received · Output unconfirmed"
            self.field.add(self.emergencyEvent!)
        }
        if !capturing && !waiting && pendingSwitch == nil { request() }
    }
    private var pendingSwitch:(token:UUID,target:Bool,reserve:Bool,wake:Bool)?
    private var acknowledged = false
    func canSwitch(_ id:UUID,reserve:Bool,target:Bool) -> Bool {
        guard wakeQuery == nil, !capturing, brand == .redodo, let p = active, p.identifier == id, p.state == .connected,
              p.name?.hasPrefix("R-12100DBHA90-") == true, firmware == "6.1.2",
              let s = sample, s.outputState != "Unknown",
              (reserve ? s.reserveEnabled : s.dischargeEnabled) == !target,
              (0...10).contains(Date().timeIntervalSince(s.date)), available,
              input?.isNotifying == true, output?.properties.contains(.write) == true,
              !waiting, pendingSwitch == nil, sentRecovery == nil, emergencyReplyAt == nil else { return false }
        if !reserve && !target { return true }
        guard s.fault == 0, s.protection == 0 else { return false }
        if reserve { return true }
        return (s.outputState == "Off" || s.outputState == "Off after recovery") && s.amps == 0 && s.percent > 25
    }
    // Both observed On sequences refreshed 16 then 71 after status confirmed output.
    // Keep these replies out of the status decoder and diagnostic payload logs.
    private var wakeQuery:(token:UUID, code:UInt8)?
    private func sendWakeQuery(_ code:UInt8, on p:CBPeripheral) {
        guard !capturing, active === p, p.state == .connected, brand == .redodo,
              UIApplication.shared.applicationState == .active, input?.isNotifying == true,
              let output, output.properties.contains(.write), !waiting else { return }
        let token = UUID()
        wakeQuery = (token,code)
        let data = Data([0,0,4,1,code,0x55,0xaa,code+4])
        logPacket("TX FFE2",data)
        p.writeValue(data,for:output,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            guard let self, self.wakeQuery?.token == token else { return }
            self.wakeQuery = nil
            self.field.add("Wake refresh timed out")
        }
    }

    // Manual output restore only. Never substitute emergency discharge or queue a wake.
    func wakeOutput(_ id:UUID) {
        guard canSwitch(id,reserve:false,target:true) else { return }
        changeDischarge(id,to:true,wake:true)
    }
    func changeDischarge(_ id:UUID,to target:Bool,reserve:Bool = false,wake:Bool = false) {
        guard canSwitch(id,reserve:reserve,target:target), let p = active, let output,
              UIApplication.shared.applicationState == .active else {
            controlMessage = "Command not sent"
            return
        }
        let token = UUID()
        review = nil
        pendingSwitch = (token,target,reserve,wake && target && !reserve)
        acknowledged = false
        controlMessage = "Command sent"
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
            self.controlMessage = "Send unconfirmed"
            self.signal(true)
        }
    }
    @Published var active: CBPeripheral? {
        didSet {
            if capturing {
                recorder?.stop()
                captureStatus = "Armed · connect to record"
            }
            wakeQuery = nil
            review = nil
            sentRecovery = nil
            emergencyReplyAt = nil
            emergencyEvent = nil
            cutoffBeforeReply = nil
            controlMessage = pendingSwitch == nil ? nil : "Send unconfirmed"
            pendingSwitch = nil
            solix = SolixSession()
            station = nil
            stationAction = nil
            stationNotice = ""
            stationModel = false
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
    private(set) var surge = Surge()
    @Published var sample: PackSample? {
        didSet {
            if sample?.recoveryCandidate != true { review = nil }
            if let sample { surge.update(sample.amps, at:sample.date) } else { surge = Surge() }
        }
    }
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
        guard wakeQuery == nil, !capturing else { return }
        if brand == .anker {
            guard available, solix.ready, let data = try? solix.command() else { return }
            lastPoll = Date()
            stationSend(data)
            return
        }
        if pendingSwitch != nil && !acknowledged { return }
        guard let p = active, let input, available, !waiting else { return }
        lastPoll = Date()
        passive.removeAll()
        waiting = true
        command = 3
        response = ""
        packet.removeAll()
        status = "Reading…"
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
        if brand == .anker, p === active, c === input {
            guard error == nil, c.isNotifying, let start = try? solix.opening() else { stationFail("SOLIX notifications unavailable"); return }
            stationSend(start)
            return
        }
        guard p === active, c === input, waiting else { return }
        guard error == nil, c.isNotifying else {
            waiting = false
            signal(true); status = connectionMessage(error, fallback: "Notifications unavailable")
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
        case .anker: return
        case .elite: bytes = EliteReading.request
        }
        logPacket("TX " + output.uuid.uuidString, bytes)
        signal(false)
        p.writeValue(bytes, for: output, type: fast ? .withoutResponse : .withResponse)
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard p === active, c === output, let error else { return }
        if brand == .anker { stationFail("SOLIX write failed"); stationNotice = "Send failed"; return }
        if wakeQuery != nil { wakeQuery = nil; field.add("Wake refresh failed"); return }
        if pendingSwitch != nil {
            pendingSwitch = nil
            controlMessage = "Send failed"
            field.add(error.localizedDescription)
            signal(true)
        }
        if waiting { reject(connectionMessage(error, fallback: "Send failed")) }
    }
    private func receiveEpoch(_ p: CBPeripheral, _ chunk: Data) {
        packet.append(chunk)
        response = packet.prefix(262).map { String(format:"%02X",$0) }.joined(separator:" ")
        do {
            guard let payload = try EpochReading.payload(packet, command) else { return }
            if command == 3 {
                let value = try EpochReading(payload)
                recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.soc,volts:value.volts,amps:value.amps,batteryC:value.temps.first,secondC:value.temps.dropFirst().first))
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
            wakeQuery = nil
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
                    logs[item.id] = [BatteryPoint(date:r.date,percent:r.percent,volts:r.volts,amps:r.amps,outputVolts:r.output,batteryC:Double(r.celsius),secondC:Double(r.board))]
                } else if let r = epochCache[item.id] {
                    logs[item.id] = [BatteryPoint(date:r.date,percent:r.soc,volts:r.volts,amps:r.amps,batteryC:r.temps.first,secondC:r.temps.dropFirst().first)]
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
    private func connectionMessage(_ error: Error?, fallback: String) -> String {
        if let error { field.add(error.localizedDescription) }
        return Self.connectionMessage(error, fallback: fallback)
    }
    static func connectionMessage(_ error: Error?, fallback: String) -> String {
        guard let error = error as NSError?, error.domain == CBErrorDomain else { return fallback }
        switch CBError.Code(rawValue: error.code) {
        case .connectionTimeout: return "Timed out"
        case .peripheralDisconnected: return "Connection lost"
        default: return fallback
        }
    }
    func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === active else { return }
        active = nil
        status = connectionMessage(error, fallback: error == nil ? "Disconnected" : "Connection lost")
    }
    func centralManager(_ manager: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === active else { return }
        active = nil
        status = connectionMessage(error, fallback: "Connection failed")
    }
    func peripheral(_ p:CBPeripheral, didModifyServices invalidatedServices:[CBService]) {
        guard p === active, capturing else { return }
        recorder?.invalidate(invalidatedServices)
        p.discoverServices(nil)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === active else { return }
        if capturing, error != nil { recorder?.discoverError(); captureStatus = "Service discovery failed"; return }
        if let error { status = connectionMessage(error, fallback: "Bluetooth error"); return }
        let services = p.services ?? []
        let compatible = services.contains { service in
            switch brand {
            case .anker: return service.uuid.uuidString == SolixSession.service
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
        if let error { status = connectionMessage(error, fallback: "Bluetooth error"); return }
        if brand == .anker, service.uuid.uuidString == SolixSession.service {
            let title = (names[p.identifier] ?? p.name ?? "").uppercased().replacingOccurrences(of:" ",with:"")
            guard !title.contains("C300DC"), !title.contains("A1726") else { status = "Choose the AC model"; return }
            stationModel = title.contains("A1722") || title.contains("SOLIXC300")
            let cs = service.characteristics ?? []
            guard let rx = cs.first(where:{$0.uuid.uuidString == SolixSession.rx}),
                  let tx = cs.first(where:{$0.uuid.uuidString == SolixSession.tx}) else { status = "Missing SOLIX channels"; return }
            input = rx
            output = tx
            status = "Connecting to SOLIX…"
            p.setNotifyValue(true,for:rx)
            let session = solix
            DispatchQueue.main.asyncAfter(deadline:.now()+25) { [weak self] in
                guard let self, self.solix === session, self.station == nil else { return }
                self.stationFail("No C300 reading · step \(session.step) · reconnect")
            }
        }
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
        recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.percent,volts:value.volts,amps:value.amps,batteryC:value.temperatures.first,secondC:value.temperatures.dropFirst().first))
        elite = value
        eliteSnapshot = value
        UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:"elite." + p.identifier.uuidString)
        status = "Elite reading received"
    }
    private func saveRedodo(_ value:PackSample, from p:CBPeripheral, bytes:Data) {
            recordPoint(p.identifier,BatteryPoint(date:value.date,percent:value.percent,volts:value.volts,amps:value.amps,outputVolts:value.output,batteryC:Double(value.celsius),secondC:Double(value.board)))
            field.add("Redodo cellC=\(value.celsius) board=\(value.board) cells=\(value.cells) protection=\(value.protection) fault=\(value.fault) balance=\(value.balance) output=\(value.output)")
            trackRecovery(value)
            if let pendingSwitch, acknowledged, value.outputState != "Unknown", (pendingSwitch.reserve || !pendingSwitch.target || ((value.outputState == "On" || value.outputState == "Recovery") && value.fault == 0 && value.protection == 0)), (pendingSwitch.reserve ? value.reserveEnabled : value.dischargeEnabled) == pendingSwitch.target {
                controlMessage = "Command confirmed"
                self.pendingSwitch = nil
                field.add(controlMessage!)
                if pendingSwitch.wake { sendWakeQuery(0x16, on:p) }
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
                recordPoint(p.identifier,BatteryPoint(date:r.date,percent:r.soc,volts:r.volts,amps:r.amps,batteryC:r.temps.first,secondC:r.temps.dropFirst().first))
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
            let isReply = c.service?.uuid == CBUUID(string:"FFE0") && c.uuid == CBUUID(string:"FFE1") && bytes == Self.emergencyAck
            if isReply { observeEmergencyReply() }
            if let reading = recorder.ingest(c,data:bytes,before:sample,isEmergencyReply:isReply) {
                trackRecovery(reading)
                sample = reading
            }
            captureStatus = recorder.summary
            return
        }
        if p === active, c === input, brand == .redodo {
            if error != nil { wakeQuery = nil }
            if let data = c.value, data.count >= 7, data.starts(with:[0,0]),
               [0x96,0xf1].contains(data[data.startIndex+4]), data[data.startIndex+5] == 0x55, data[data.startIndex+6] == 0xaa {
                guard let query = wakeQuery, error == nil, data[data.startIndex+4] == query.code | 0x80 else { return }
                wakeQuery = nil
                guard data.count == (query.code == 0x16 ? 89 : 81),
                      Int(data[data.startIndex+2])+4 == data.count, data[data.startIndex+3] == 1, data[data.startIndex+7] == 0,
                      data.dropLast().reduce(UInt8(0),&+) == data.last else {
                    field.add("Invalid Wake refresh reply")
                    return
                }
                if query.code == 0x16 { sendWakeQuery(0x71,on:p) }
                return
            }
        }
        if brand == .anker {
            guard p === active, c === input else { return }
            if let data = c.value, error == nil { receiveStation(p,data) }
            else { stationFail("SOLIX read failed") }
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
            if data == Self.emergencyAck {
                observeEmergencyReply()
                return
            }
            if let pendingSwitch, !acknowledged, b[4] == (pendingSwitch.reserve ? 0x99 : (pendingSwitch.target ? 0x8c : 0x8d)),
               b[5] == 0x55, b[6] == 0xaa, b[7] == 0 {
                acknowledged = true
                controlMessage = "Reply received"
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
            guard error == nil, let chunk = c.value else {
                if brand != .redodo { auto = false }
                waiting = false
                signal(true)
                status = auto ? "Read failed · Retrying" : "Read failed"
                return
            }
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
                field.add("Rejected Redodo status (\(packet.count) bytes)")
                packet.removeAll()
                signal(true)
                status = auto ? "Invalid reading · Retrying" : "Invalid reading"
                return
            }
            saveRedodo(value,from:p,bytes:packet)
            return
        }
        guard p === active, c.uuid == CBUUID(string: "2A19") else { return }
        if let error { status = connectionMessage(error, fallback: "Bluetooth error"); return }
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
    var recoveryCandidate: Bool {
        hasFreshCutoff(at:Date()) && fault == 0 && protection == 0 && output < 2 &&
        amps == 0 && percent > 0 && (12...14.6).contains(volts) &&
        cells.allSatisfy { (3000...3650).contains($0) } &&
        (0...45).contains(celsius) && (0...45).contains(board)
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
    var switchStateKnown: Bool { ordinaryOutput || outputState == "Recovery" || outputState == "Off after recovery" }
    var outputDetail: String {
        switch outputState {
        case "Cutoff": return "Output cutoff detected. The cause is unknown. Check Redodo for controller warnings."
        case "Recovery": return "Discharge is enabled. The recovery flag can persist after switching."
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


// Group 27 900 CCA defaults. Display only. Net current can differ from charger current.
struct HeatRange {
    static let low = -20, high = 5, minimum = 10
    var low = HeatRange.low, high = HeatRange.high, minimum = HeatRange.minimum

    func indicator(cell:Int, amps:Double, clear:Bool, live:Bool) -> PackIndicator {
        let value:String, detail:String
        if !clear {
            value = "—"
            detail = "Check BMS status."
        } else if !live && cell <= high {
            value = "Cold"
            detail = "Saved cold reading. No live heating estimate."
        } else if cell <= high && cell >= low && amps >= Double(minimum) {
            value = "≈ Enabled"
            detail = "Estimated from cell temperature and net charging current."
        } else if cell <= high {
            value = "≈ Off"
            detail = cell < low ? "Below the configured heating range." : "Below the minimum charging current. Discharge alone cannot identify heater activity."
        } else {
            value = "Normal"
            detail = live ? "No BMS warnings." : "Saved reading. No live heating estimate."
        }
        return PackIndicator(name:"Self-heating",icon:"thermometer.medium",value:value,
            detail:detail+" Heating is automatic. Heater activity is unconfirmed.",attention:value == "≈ Enabled")
    }
}

extension Array where Element == PackIndicator {
    var dashboardOrder: [PackIndicator] {
        let order = ["Balance","BMS","Cells","Self-heating"]
        return sorted { (order.firstIndex(of:$0.name) ?? order.count) < (order.firstIndex(of:$1.name) ?? order.count) }
    }
}

struct Surge {
    private(set) var start:Date?
    private var last:Date?
    mutating func update(_ amps:Double, at date:Date) {
        guard amps < -100 else { self = Surge(); return }
        if let last, (0...10).contains(date.timeIntervalSince(last)) {
            self.last = date
        } else {
            start = date
            last = date
        }
    }
    static func progress(_ elapsed:Double) -> Double { min(1,max(0,elapsed/3)) }
    static func intensity(_ elapsed:Double,reduce:Bool) -> Double {
        guard elapsed > 1.5, !reduce else { return 1 }
        return 0.75 + 0.25*cos((elapsed-1.5)*2*Double.pi)
    }
}

enum DashboardLane {
    case combined, controls, details
    static func split(width:CGFloat,height:CGFloat) -> Bool {
        width >= 680 && height >= 360 && width > height * 1.1
    }
}

enum DialFlow {
    enum Band { case offline, idle, charging, discharging, low, critical }
    func band(_ percent:Int?) -> Band {
        guard self != .offline, let percent else { return .offline }
        if percent <= 20 { return .critical }
        if percent < 40 { return .low }
        return self == .idle ? .idle : self == .charging ? .charging : .discharging
    }
    static func rate(_ load:Double) -> Double {
        guard load.isFinite, load > 0 else { return 0 }
        return 0.12 + 0.68 * min(1,load)
    }
    static func stationLoad(_ values:[Int:Int]) -> Double {
        let charging = values[0xba] == 2
        guard charging || values[0xba] == 1 else { return 0 }
        let watts = values[charging ? 0xad : 0xae] ?? 0
        guard watts > 0 else { return 0 }
        // Use the individual port rating only when it accounts for the entire flow.
        let ports:[Int:Int] = charging ? [0xa5:330,0xac:100,0xa8:140] :
            [0xa6:300,0xab:120,0xa7:15,0xa8:140,0xa9:140,0xaa:12]
        let active = ports.filter { (values[$0.key] ?? 0) > 0 }
        let limit = active.count == 1 && active.first.map({ values[$0.key] == watts }) == true
            ? active.first!.value : (charging ? 330 : 300)
        return Double(watts)/Double(limit)
    }

    case offline, idle, charging, discharging
    var moving:Bool { self == .charging || self == .discharging }
    init(state:String,live:Bool,age:TimeInterval) {
        guard live, (0...10).contains(age) else { self = .offline; return }
        switch state {
        case "CHARGING": self = .charging
        case "DISCHARGING": self = .discharging
        default: self = .idle
        }
    }
}

struct PackIndicator {
    let name, icon, value, detail: String
    let attention: Bool
}

extension PackSample {
    var indicators: [PackIndicator] { indicators(heat:HeatRange(), live:false) }
    func indicators(heat:HeatRange, live:Bool) -> [PackIndicator] {
        let range = String(format:"%.3f–%.3f V", Double(cells.min() ?? 0)/1000, Double(cells.max() ?? 0)/1000)
        let flags = String(format:"Protection 0x%08X · Fault 0x%08X", protection, fault)
        // Display-only candidates from mkeguy106/bmsmon, protection field at byte 76.
        let codes:[(Int,String)] = [(4,"Overcharge"),(32,"Overdischarge"),(64,"Charge overcurrent"),(128,"Discharge overcurrent"),(256,"Too hot (charge)"),(512,"Too hot (discharge)"),(1024,"Too cold (charge)"),(2048,"Too cold (discharge)"),(16384,"Short circuit")]
        let reasons = codes.filter { protection & $0.0 != 0 }.map { $0.1 }
        let reason = reasons.first ?? ""
        let short = reason.contains("overcurrent") ? "Overcurrent" : String(reason.split(separator:"(").first ?? "").trimmingCharacters(in:.whitespaces)
        let clear = fault == 0 && protection == 0 && switchStateKnown
        let bms = fault != 0 ? "Fault flag" : protection != 0 ? (short.isEmpty ? "Protection" : short+"?") : clear ? "Normal" : outputState
        let cause = reasons.isEmpty ? "" : "Possible protection · " + reasons.joined(separator:", ") + ". "
        let healthy = clear && spread <= 1 && cells.allSatisfy { (3000...3650).contains($0) }
        // Bytes 68–71 also carry discharge and reserve. A nonzero word cannot establish heating.
        return [
            PackIndicator(name:"Balance", icon:"scalemass",
                value:balance != 0 ? "Flag set" : (spread <= 1 ? "Balanced" : "Δ \(spread) mV"),
                detail:"Cell spread \(spread) mV. " + (balance == 0 ? "No balancing flags set." : String(format:"Balance flags 0x%08X",balance)), attention:balance != 0),
            PackIndicator(name:"Cells",icon:"battery.100percent.bolt",value:healthy ? "Healthy" : range.components(separatedBy:"–")[0]+" V",
                detail:"Cell voltages · "+range+". "+(healthy ? "Healthy describes voltage agreement only. Capacity health is separate." : "Showing the lowest cell voltage."),attention:false),
            PackIndicator(name:"BMS",icon:"cpu",value:bms,
                detail:cause+outputDetail+" "+flags,attention:!clear),
            heat.indicator(cell:celsius, amps:amps, clear:clear, live:live)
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
        if let r = redodo {
            if r.fault != 0 { return "FAULT" }
            if r.protection != 0 { return "PROTECTION" }
            if !r.switchStateKnown { return r.outputState.uppercased() }
            if r.dischargeEnabled == false { return "DISCHARGE OFF" }
            if abs(amps) < 0.05 { return "STANDBY" }
        }
        return abs(amps) < 0.05 ? "IDLE" : amps > 0 ? "CHARGING" : "DISCHARGING"
    }
    func dialTime(at now:Date) -> (duration:String,label:String)? {
        guard (0...10).contains(now.timeIntervalSince(date)), capacityValid,
              (0...100).contains(percent), amps.isFinite, abs(amps) >= 0.05,
              (protection ?? 0) == 0, state == "CHARGING" || state == "DISCHARGING" else { return nil }
        // Approximate the advertised reserve, never use this estimate to control output.
        let reserve = amps < 0 && redodo?.reserveEnabled == true
        let points = amps > 0 ? 100 - percent : percent - (reserve ? 25 : 0)
        let minutes = full * Double(points) * 0.6 / abs(amps)
        guard minutes > 0, minutes.isFinite, minutes < Double(Int.max) else { return nil }
        let n = max(1,Int(minutes.rounded()))
        let hours = n / 60
        let days = hours >= 24 ? "\(hours/24)d " : ""
        let duration = days + "\(hours%24)h " + String(format:"%02dm",n%60)
        return (duration, amps > 0 ? "TO FULL" : reserve ? "TO RESERVE" : "LEFT")
    }
    var capacityValid:Bool { redodo?.capacityValid ?? (full > 0) }
    var estimatedRemaining:Double { full * Double(percent) / 100 }
    var watts:Double { volts * amps }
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
                detail:valid ? "Lowest of \(r.count) cells · \(low)" : "Cell voltages unavailable.",attention:false),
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
    func ingest(_ c:CBCharacteristic, data:Data, before:PackSample?, isEmergencyReply:Bool = false, now:Date = Date()) -> PackSample? {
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
            "before":output(before),"after":output(decoded ?? before),"updated_dashboard":decoded != nil,
            "event":isEmergencyReply ? "emergency_reply" : (decoded == nil ? "notification" : "status"),
            "output_state":decoded?.outputState ?? ""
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

import CryptoKit
import CommonCrypto

// A1722, normal P-256 negotiation. Session secrets stay in memory.
final class SolixSession {
    static let suffix = "-0302-41C5-B46E-CF057C562025"
    static let service = "8C850001" + suffix
    static let tx = "8C850002" + suffix
    static let rx = "8C850003" + suffix
    enum Failure: Error { case frame, pairing, unsupported }
    private let key = P256.KeyAgreement.PrivateKey()
    private var secret = [UInt8]()
    private var buffer = [UInt8]()
    private var fragments = [Int:(Int,Int,[UInt8])]()
    private(set) var step = 1
    private(set) var reading:StationReading?
    var ready:Bool { step == 0 }
    private let client:[UInt8]
    init() {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey:"station.client") ?? UUID().uuidString.lowercased()
        defaults.set(id,forKey:"station.client")
        client = Array(id.utf8)
    }
    private func crypt(_ bytes:[UInt8], _ decrypt:Bool) throws -> [UInt8] {
        guard secret.count == 32 else { throw Failure.pairing }
        let k = Array(secret.prefix(16)), iv = Array(secret.suffix(16))
        var out = [UInt8](repeating:0,count:bytes.count+16), n = 0
        let size = out.count
        let result = CCCrypt(CCOperation(decrypt ? kCCDecrypt : kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionPKCS7Padding), k,16,iv,bytes,bytes.count,&out,size,&n)
        guard result == kCCSuccess else { throw Failure.pairing }
        return Array(out.prefix(n))
    }
    static func frame(_ channel:UInt8,_ cmd:Int,_ payload:[UInt8]) -> Data {
        let n = payload.count + 10
        var b:[UInt8] = [255,9,UInt8(truncatingIfNeeded:n),UInt8(n>>8),3,0,channel,UInt8(cmd>>8),UInt8(cmd&255)]
        b += payload
        b.append(b.reduce(0,^))
        return Data(b)
    }
    private func le(_ n:Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded:n >> ($0*8)) } }
    private var stamp:[UInt8] { le(Int(Date().timeIntervalSince1970)) }
    private func tag(_ id:UInt8,_ value:[UInt8]) -> [UInt8] { [id,UInt8(value.count)] + value }
    func opening() throws -> Data {
        var v = tag(161,stamp) + tag(162,client)
        switch step {
        case 1,41: break
        case 3,5:
            v += [163,1,32,164,2,0,240]
            if step == 5 { v += [165,1,64] }
        case 33: v = tag(161,Array(key.publicKey.x963Representation.dropFirst()))
        case 34:
            let west = -TimeZone.current.secondsFromGMT()
            v += tag(163,le(west))
            v += tag(165,Array("UTC\(west/3600)".utf8))
        default: throw Failure.frame
        }
        return Self.frame(1,step | (secret.isEmpty ? 0 : 0x4000),secret.isEmpty ? v : try crypt(v,false))
    }
    func command(_ op:Int = 64,_ value:Int? = nil) throws -> Data {
        guard ready else { throw Failure.pairing }
        var v:[UInt8] = [161,1,33]
        if let value, (op == 70 && [20,30,60,300,1800].contains(value)) ||
            (op == 68 && StationReading.chargeLimits.contains(value)) {
            v += [162,3,2,UInt8(value&255),UInt8(value>>8)]
        } else if let value {
            guard (op == 76 && (1...3).contains(value)) || ([74,75,82].contains(op) && (0...1).contains(value)) || (op == 79 && (0...4).contains(value)) else { throw Failure.frame }
            v += [162,2,1,UInt8(value)]
        } else if op != 64 { throw Failure.frame }
        v += tag(254,[3]+stamp)
        return Self.frame(15,0x4000|op,try crypt(v,false))
    }
    func receive(_ data:Data) throws -> [Data] {
        buffer += data
        var replies:[Data] = []
        while buffer.count >= 4 {
            let n = Int(buffer[2])+256*Int(buffer[3])
            guard buffer.starts(with:[255,9]), (10...4096).contains(n) else { throw Failure.frame }
            if buffer.count < n { break }
            let b = Array(buffer.prefix(n))
            buffer.removeFirst(n)
            guard b.reduce(0,^) == 0, b[4] == 3 else { throw Failure.frame }
            let ch = Int(b[6]), op = Int(b[7]&7)*256+Int(b[8])
            guard (ch == 1 && op == step && !ready && b[7]&8 != 0) ||
                  ((ch == 15 || ch == 17) && ready && (op == 64 || op == 768)) else { continue }
            var v = Array(b[9..<(n-1)])
            if b[7]&128 != 0 {
                guard let marker = v.first else { throw Failure.frame }
                let index = Int(marker>>4), total = Int(marker&15), id = ch*2048+op
                if index == 1 { fragments[id] = (0,total,[]) }
                guard var f = fragments[id], index == f.0+1, total == f.1, index <= total else { throw Failure.frame }
                f.0 = index
                f.2 += v.dropFirst()
                fragments[id] = f
                if index < total { continue }
                v = f.2
                fragments[id] = nil
            }
            if b[7]&64 != 0 { v = try crypt(v,true) }
            else if !secret.isEmpty { throw Failure.pairing }
            if let first = v.first, first < 161 {
                guard first == 0 else { throw Failure.pairing }
                v.removeFirst()
            }
            var fields = [Int:[UInt8]](), i = 0
            while i < v.count {
                guard i+2 <= v.count else { throw Failure.frame }
                let end = i+2+Int(v[i+1])
                guard end <= v.count else { throw Failure.frame }
                fields[Int(v[i])] = Array(v[(i+2)..<end])
                i = end
            }
            if ch == 15 || ch == 17 {
                if let sample = StationReading(fields) { reading = sample }
                continue
            }
            switch op {
            case 1: step = 3
            case 3:
                guard let mask = fields[163]?.first, mask & 0x44 != 0, fields[165] != nil else { throw Failure.unsupported }
                step = 41
            case 41: step = 5
            case 5: step = 33
            case 33:
                guard let point = fields[161], point.count == 64 else { throw Failure.pairing }
                let peer = try P256.KeyAgreement.PublicKey(x963Representation:Data([4]+point))
                secret = try key.sharedSecretFromKeyAgreement(with:peer).withUnsafeBytes { Array($0) }
                step = 34
            case 34: step = 0
            default: throw Failure.unsupported
            }
            replies.append(try ready ? command() : opening())
            // A1722 may leave the clock update unanswered.
            if step == 34 {
                step = 0
                replies.append(try command())
            }
        }
        return replies
    }
}
