import Network
import SwiftUI
import CoreBluetooth

// Keep both Duo displays on their existing layout, including when rotated.
enum PhoneDashboard {
    static let enabled: Bool = {
        #if targetEnvironment(simulator)
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        #else
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) }
        #endif
        return ["iPhone14,4","iPhone16,1","iPhone16,2"].contains(model)
    }()
}

private let accent = lime
private let signalBlue = Color(red:0.35,green:0.72,blue:1)
private let alertRed = Color(red:1,green:0.30,blue:0.31)
private let surface = Color(red: 0.072, green: 0.089, blue: 0.081)
private let background = Color(red: 0.025, green: 0.035, blue: 0.031)

extension View {
    func outputButtonSurface(_ tint: Color, quick: Bool = true, fill: Double? = nil, border: Double = 0.28) -> some View {
        let shape = RoundedRectangle(cornerRadius:15)
        return background(surface,in:shape)
            .overlay(shape.fill(tint.opacity(fill ?? (quick ? 0.09 : 0.045))).allowsHitTesting(false))
            .overlay(shape.stroke(tint.opacity(border)).allowsHitTesting(false))
            .contentShape(shape)
    }
}

@main struct WireBAT: App {
    @State private var controlPack: BatteryRecord?
    @State private var focus = ""
    @AppStorage("extraWideCover") private var extraWideCover = false
    @AppStorage("settingsInHeader") private var settingsInHeader = true
    @State private var settingsPack: BatteryRecord?
    @StateObject private var radio = Fleet()
    @State private var historyVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum DragTarget { case page, history, vertical }
    @GestureState private var dragging = false
    @State private var target: DragTarget?
    @State private var pageDrag: CGFloat = 0
    @State private var chartDrag: CGFloat = 0
    @State private var swipeZone = CGRect.zero

    private func changeBattery(_ step:Int, history:Bool? = nil) {
        let ids = radio.records.map { $0.id.uuidString } + ["add"]
        target = nil
        withAnimation(reduceMotion ? nil : .smooth(duration:0.26)) {
            pageDrag = 0
            chartDrag = 0
            if let history { historyVisible = history }
            if step != 0, let index = ids.firstIndex(of:radio.page), ids.indices.contains(index+step) {
                radio.page = ids[index+step]
            }
        }
    }
    private func pageGesture(width:CGFloat) -> some Gesture {
        DragGesture(minimumDistance:10,coordinateSpace:.global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                let dx = value.translation.width
                let inside = swipeZone.insetBy(dx:24,dy:0).contains(value.startLocation)
                let owner = target ?? (abs(dx) <= abs(value.translation.height) * 1.15 ? .vertical :
                    inside && historyVisible != (dx < 0) ? .history : .page)
                if target == nil { target = owner }
                guard !reduceMotion else { return }
                switch owner {
                case .vertical: return
                case .history: chartDrag = historyVisible ? max(0,dx) : min(0,dx)
                case .page:
                    let index = radio.records.firstIndex { $0.id.uuidString == radio.page } ?? radio.records.count
                    let edge = dx > 0 ? index == 0 : index == radio.records.count
                    pageDrag = edge ? dx * 0.12 : min(width,max(-width,dx))
                }
            }.onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 12, max(abs(dx),abs(value.predictedEndTranslation.width)) > 36 else { changeBattery(0); return }
                switch target {
                case .history: changeBattery(0,history:dx < 0)
                case .page: changeBattery(dx < 0 ? 1 : -1)
                default: changeBattery(0)
                }
            }
    }
    private func batteryPages(size:CGSize,rail:EdgeInsets) -> some View {
        let ids = radio.records.map { $0.id.uuidString } + ["add"]
        let selected = ids.firstIndex(of:radio.page) ?? ids.count-1
        return ZStack {
            ForEach(ids,id:\.self) { id in
                let distance = (ids.firstIndex(of:id) ?? selected) - selected
                if abs(distance) <= 1 {
                    Group {
                        if let item = radio.records.first(where: { $0.id.uuidString == id }),
                           let session = radio.sessions[item.id] {
                            PackPage(radio:session,record:item,coverInsets:rail)
                        } else if id == "add" {
                            PackPage(radio:radio.scanner,record:nil,coverInsets:rail)
                        }
                    }
                    .environmentObject(radio)
                    .environment(\.historyTranslation,distance == 0 ? chartDrag : 0)
                    .environment(\.historyFace,distance == 0 && historyVisible)
                    .frame(width:size.width,height:size.height)
                    .clipped()
                    .transformPreference(HistoryZone.self) { zone in
                        if distance != 0 { zone = .zero }
                    }
                    .allowsHitTesting(distance == 0)
                    .accessibilityHidden(distance != 0)
                    .offset(x:CGFloat(distance)*size.width + pageDrag)
                    .transition(.identity)
                }
            }
        }
        .clipped()
    }
    @Environment(\.scenePhase) private var phase
    private var selectedPack: BatteryRecord? {
        radio.records.first { $0.id.uuidString == radio.page }
    }
    var body: some Scene {
        WindowGroup {
            NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { bounds in
                    let phone = PhoneDashboard.enabled
                    let rail = phone ? EdgeInsets() : coverRail(bounds)
                    // Decide before the header and pager reduce the available height.
                    let landscape = DashboardLane.split(width:bounds.size.width,height:bounds.size.height)
                    let shortLandscape = landscape && bounds.size.height < 535
                    // Reserve space for the home indicator and move the remaining
                    // bottom margin below the entire connection row.
                    let rowGap: CGFloat = phone && !radio.records.isEmpty
                        ? min(16,max(0,bounds.safeAreaInsets.bottom - 16)) : 0
                    let compact = bounds.size.width < 535 && bounds.size.height > bounds.size.width && bounds.size.height >= 400 && bounds.size.height < 750
                    let coverPortrait = rail.trailing > 0
                    let narrow = coverPortrait && !extraWideCover
                    let horizontal = !phone && !coverPortrait && settingsInHeader && (landscape || (compact && (radio.page == "add" || radio.records.isEmpty)))
                    let pinned = (phone && settingsInHeader) || coverPortrait || horizontal || (settingsInHeader && bounds.size.width >= 535 && bounds.size.height > bounds.size.width)
                    // The cards already contribute 16 points of outer padding.
                    let compactInset = narrow ? max(0,rail.trailing - 4) : 0
                    let headerInset: CGFloat = phone ? 12 : coverPortrait ? rail.trailing + 10 - compactInset : (horizontal ? 16 : 136)
                    VStack(spacing:0) {
                        if pinned {
                            ConsoleHeader(identity:radio.page,horizontal:horizontal)
                                .environmentObject(radio)
                                .environment(\.openBatterySettings, { settingsPack = selectedPack })
                                .padding(.leading,phone ? 12 : 16).padding(.trailing,headerInset)
                                .frame(minHeight:phone ? (landscape ? 44 : 50) : max(horizontal ? 52 : 60,bounds.safeAreaInsets.top))
                        }
                        GeometryReader { page in
                            batteryPages(size:page.size,rail:narrow ? EdgeInsets() : rail)
                            .environment(\.pinnedConsoleHeader,pinned)
                            .environment(\.insideLandscape,landscape)
                            .environment(\.shortLandscape,shortLandscape)
                            .environment(\.phonePageHeight,phone ? page.size.height - rowGap : 0)
                            .environment(\.connectionGap,rowGap)
                            .environment(\.landscapeHeaderInsets,landscape && !phone && !horizontal ? bounds.safeAreaInsets : EdgeInsets())
                            .environment(\.openBatterySettings, settingsInHeader ? { settingsPack = selectedPack } : nil)
                            .onPreferenceChange(HistoryZone.self) { if target == nil { swipeZone = $0 } }
                            .contentShape(Rectangle())
                            .simultaneousGesture(pageGesture(width:page.size.width))
                            .onChange(of:dragging) { _, active in if !active && target != nil { changeBattery(0) } }
                            .accessibilityScrollAction { edge in
                                if edge == .trailing { changeBattery(1) }
                                if edge == .leading { changeBattery(-1) }
                            }
                            .onChange(of: radio.page) { _, _ in
                                historyVisible = false
                                radio.selectPage()
                            }
                            .onChange(of: phase) { _, new in
                                if new == .active { radio.pollIfDue() }
                                if new == .background { radio.protectPendingRead() }
                            }
                        }
                        if !radio.records.isEmpty {
                            HStack(spacing:0) {
                                ForEach(radio.records) { battery in
                                    Button {
                                        let ids = radio.records.map { $0.id.uuidString } + ["add"]
                                        if let from = ids.firstIndex(of:radio.page), let to = ids.firstIndex(of:battery.id.uuidString) {
                                            changeBattery(to-from)
                                        }
                                    } label: {
                                        Circle().fill(radio.page == battery.id.uuidString ? accent : Color.secondary.opacity(0.5))
                                            .frame(width:7,height:7).frame(width:36,height:24).contentShape(Rectangle())
                                    }.accessibilityLabel(battery.name)
                                }
                                Button { radio.page = "add" } label: {
                                    Image(systemName:"plus").font(.caption2.bold()).foregroundStyle(radio.page == "add" ? accent : Color.secondary)
                                        .frame(width:36,height:24).contentShape(Rectangle())
                                }.accessibilityLabel("Add Battery")
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing,compactInset)
                    .toolbar(settingsInHeader || coverPortrait ? .hidden : .visible,for:.navigationBar)
                    .padding(.bottom,phone ? -rowGap : pinned || landscape || compact || rail.leading + rail.trailing > 0 ? -max(0,bounds.safeAreaInsets.bottom - 10) : 0)
                    .statusBarHidden(horizontal)
                    .ignoresSafeArea(.container, edges: phone ? [] : horizontal || coverPortrait ? [.top,.horizontal] : pinned ? .top : (landscape || rail.leading + rail.trailing > 0 ? .horizontal : []))
                }
            }.background(background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden,for:.navigationBar)
            .toolbar {
                if !settingsInHeader {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { settingsPack = selectedPack } label: {
                        Image(systemName:"gearshape.fill")
                    }.accessibilityLabel("Battery settings")
                     .disabled(selectedPack == nil)
                     .opacity(selectedPack == nil ? 0 : 1)
                     .accessibilityHidden(selectedPack == nil)
                }
                }
            }
            }.preferredColorScheme(.dark).tint(accent)
             .onOpenURL { url in
                 guard url.scheme == "wirebat" else { return }
                 if url.host == "battery", url.pathComponents.count == 2,
                    let pack = radio.records.first(where: { $0.id.uuidString == url.lastPathComponent }) {
                     settingsPack = nil
                     controlPack = nil
                     historyVisible = false
                     radio.page = pack.id.uuidString
                     return
                 }
                 guard url.host == "controls", url.pathComponents.count == 3,
                       let pack = radio.records.first(where:{ $0.id.uuidString == url.pathComponents[1] }),
                       (pack.brand == .redodo && ["Wake","Discharge","Reserve","Emergency"].contains(url.lastPathComponent)) ||
                       (pack.brand == .anker && ["AC","DC"].contains(url.lastPathComponent)) else { return }
                 settingsPack = nil
                 radio.page = pack.id.uuidString
                 focus = url.lastPathComponent
                 controlPack = pack
             }
             .sheet(item:$controlPack) { pack in
                 if let session = radio.sessions[pack.id] {
                     ScrollView {
                         Text(pack.name).font(.headline)
                         Text(focus == "Reserve" ? "Power Reserve" : focus == "Emergency" ? "Emergency Discharge" : focus)
                         if pack.brand == .anker {
                             StationPanel(radio:session,id:pack.id,celsius:false,lane:.controls,swipe:false,outputsOnly:true,outputFocus:focus).id(focus)
                         } else {
                             RedodoSwitches(radio:session,id:pack.id,connected:true,focus:focus).id(focus)
                         }
                         Button("Done") { controlPack = nil }
                     }.padding()
                 }
             }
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

extension EnvironmentValues {
    @Entry var insideLandscape = false
    @Entry var shortLandscape = false
    @Entry var phonePageHeight: CGFloat = 0
    @Entry var connectionGap: CGFloat = 0
}

private extension EnvironmentValues {
    @Entry var landscapeHeaderInsets = EdgeInsets()
    @Entry var pinnedConsoleHeader = false
    @Entry var openBatterySettings: (() -> Void)? = nil
}

private struct HeaderStatus: View {
    @State private var symbol = "network"
    var body: some View {
        HStack(spacing:6) {
            TimelineView(.everyMinute) { tick in
                Text(tick.date,format:.dateTime.hour().minute()).monospacedDigit()
            }
            Image(systemName:symbol)
        }.font(.caption.bold()).fixedSize()
        .task {
            let paths = AsyncStream<String> { continuation in
                let monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { path in
                    continuation.yield(path.status != .satisfied ? "wifi.slash" :
                        path.usesInterfaceType(.wifi) ? "wifi" :
                        path.usesInterfaceType(.cellular) ? "antenna.radiowaves.left.and.right" : "network")
                }
                continuation.onTermination = { _ in monitor.cancel() }
                monitor.start(queue:DispatchQueue(label:"WireBAT.Header"))
            }
            for await value in paths { symbol = value }
        }
    }
}

private struct ConsoleHeader: View {
    @Environment(\.openBatterySettings) private var openSettings
    @EnvironmentObject private var radio:Fleet
    let identity:String
    var horizontal = false
    var body: some View {
                HStack(alignment:.center) {
                    Image("WireBATHeader").resizable().scaledToFit()
                        .frame(width:40,height:40)
                        .clipShape(RoundedRectangle(cornerRadius:9,style:.continuous))
                        .accessibilityHidden(true)
                    let index = radio.records.firstIndex { $0.id.uuidString == identity }
                    Text(index.map { radio.records[$0].name } ?? "WireBAT")
                        .font(.title.bold()).lineLimit(1).minimumScaleFactor(0.5)
                    Spacer()
                    if horizontal { HeaderStatus().layoutPriority(1) }
                    Text("\((index ?? 0)+1) / \(radio.records.count)").font(.caption.monospacedDigit())
                        .lineLimit(1).opacity(index == nil ? 0 : 1).accessibilityHidden(index == nil)
                    if let openSettings, index != nil {
                        Button(action:openSettings) {
                            Image(systemName:"gearshape.fill").font(.title2)
                                .frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel("Battery settings")
                    }
                    Button { radio.page = "add" } label: { Image(systemName:"plus.circle.fill").font(.title2).frame(minWidth:PhoneDashboard.enabled ? 44 : nil,minHeight:PhoneDashboard.enabled ? 44 : nil).contentShape(Rectangle()) }
                        .accessibilityLabel("Add Battery")
                }
    }
}

// Keep interactive header content clear of the native status controls.
private func coverRail(_ bounds: GeometryProxy) -> EdgeInsets {
    guard #available(iOS 27.1, *), bounds.size.height > bounds.size.width,
          bounds.size.width < 535, bounds.size.height >= 400 else { return EdgeInsets() }
    let safe = bounds.safeAreaInsets
    return EdgeInsets(top: 0, leading: safe.leading, bottom: 0, trailing: safe.trailing)
}

private struct HistoryZone: PreferenceKey {
    static var defaultValue: CGRect { .zero }
    static func reduce(value:inout CGRect,nextValue:()->CGRect) { let next = nextValue(); if !next.isEmpty { value = next } }
}
private struct HistoryTranslation: EnvironmentKey { static let defaultValue:CGFloat = 0 }
private struct HistoryFace: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var historyTranslation: CGFloat {
        get { self[HistoryTranslation.self] }
        set { self[HistoryTranslation.self] = newValue }
    }
    var historyFace: Bool {
        get { self[HistoryFace.self] }
        set { self[HistoryFace.self] = newValue }
    }
}
private struct HistorySlider<Gauge: View, Graph: View>: View {
    let gauge: Gauge
    let graph: Graph
    let showingHistory: Bool
    @Environment(\.historyTranslation) private var translation

    var body: some View {
        // Only the gauge sets the card height, even when History expands.
        gauge.frame(maxWidth:.infinity)
            .modifier(SlidePosition(page:showingHistory ? -1 : 0, drag:translation))
            .allowsHitTesting(!showingHistory).accessibilityHidden(showingHistory)
            .overlay {
                ScrollView(.vertical) {
                    graph.frame(maxWidth:.infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .padding(.bottom,12)
                .modifier(SlidePosition(page:showingHistory ? 0 : 1, drag:translation))
                .allowsHitTesting(showingHistory).accessibilityHidden(!showingHistory)
            }
        .contentShape(Rectangle())
    }
}

private struct SlidePosition: GeometryEffect {
    var page: CGFloat
    var drag: CGFloat
    var animatableData: AnimatablePair<CGFloat,CGFloat> {
        get { .init(page,drag) }
        set { page = newValue.first; drag = newValue.second }
    }
    func effectValue(size:CGSize) -> ProjectionTransform {
        let offset = size.width*page + min(size.width,max(-size.width,drag))
        return ProjectionTransform(CGAffineTransform(translationX:offset,y:0))
    }
}

extension View {
    @ViewBuilder
    func historySwipeZone<Graph: View>(_ enabled:Bool, showingHistory:Bool, graph:Graph) -> some View {
        if enabled {
            HistorySlider(gauge:self,graph:graph,showingHistory:showingHistory)
                .background(surface)
                .clipShape(RoundedRectangle(cornerRadius:18))
                .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.10)).allowsHitTesting(false))
            .overlay(alignment:.bottom) {
                HStack(spacing:5) {
                    Circle().fill(showingHistory ? Color.secondary : accent)
                    Circle().fill(showingHistory ? accent : Color.secondary)
                }
                .frame(width:17,height:6).padding(.bottom,5)
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(showingHistory ? "History, page 2 of 2" : "Battery, page 1 of 2")
                .allowsHitTesting(false)
            }
            .background {
                GeometryReader { area in
                    Color.clear.preference(key:HistoryZone.self,value:area.frame(in:.global))
                }
            }
        } else {
            self
        }
    }
}

private struct BatteryConnectionRow: Layout {
    private func widths(_ width: CGFloat) -> (CGFloat, CGFloat) {
        let available = max(0, width - 10)
        let extra = min(12, max(0, available / 2 - 154))
        return (available / 2 + extra, available / 2 - extra)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 362
        let (left, right) = widths(width)
        let height: CGFloat = zip(subviews, [left, right]).map { view, w in
            view.sizeThatFits(ProposedViewSize(width:w, height:nil)).height
        }.max() ?? 0
        return CGSize(width:width, height:height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (left, right) = widths(bounds.width)
        var x = bounds.minX
        for (view, w) in zip(subviews, [left, right]) {
            view.place(at:CGPoint(x:x, y:bounds.midY), anchor:.leading,
                       proposal:ProposedViewSize(width:w, height:nil))
            x += w + 10
        }
    }
}

private struct PackPage: View {
    @Environment(\.historyFace) private var historyVisible
    @AppStorage private var swipeHistory: Bool
    @Environment(\.openBatterySettings) private var headerSettings
    @Environment(\.insideLandscape) private var splitDashboard
    @Environment(\.connectionGap) private var connectionGap
    @Environment(\.phonePageHeight) private var phoneHeight
    @Environment(\.shortLandscape) private var shortLandscape
    @Environment(\.landscapeHeaderInsets) private var landscapeHeaderInsets
    @Environment(\.pinnedConsoleHeader) private var pinnedHeader
    let coverInsets: EdgeInsets
    @ObservedObject var radio: Radio
    let record: BatteryRecord?
    @AppStorage("useCelsius") private var useCelsius = false
    @AppStorage private var threshold:Int
    @AppStorage private var ratedAh: Double
    @AppStorage private var ampLimit: Int
    private var packHeat:HeatPreferences
    @AppStorage private var theme: ChargeTheme
    @AppStorage private var gauge: GaugeLayout
    private var sizing: GaugeSizing
    @AppStorage private var bars: Bool
    init(radio:Radio,record:BatteryRecord?, coverInsets: EdgeInsets = EdgeInsets()) {
        self.coverInsets = coverInsets
        self.radio = radio
        self.record = record
        _swipeHistory = AppStorage(wrappedValue:false,"swipeHistory." + (record?.id.uuidString ?? "picker"))
        _threshold = AppStorage(wrappedValue:25,"warning." + (record?.id.uuidString ?? "picker"))
        _ratedAh = AppStorage(wrappedValue:0.0,"ratedAh." + (record?.id.uuidString ?? "picker"))
        _gauge = AppStorage(wrappedValue:.circle,"gauge." + (record?.id.uuidString ?? "picker"))
        sizing = GaugeSizing(id:record?.id.uuidString ?? "picker")
        _bars = AppStorage(wrappedValue:true,"bars." + (record?.id.uuidString ?? "picker"))
        _theme = AppStorage(wrappedValue:.electric,"chargeTheme." + (record?.id.uuidString ?? "picker"))
        packHeat = HeatPreferences(record?.id ?? UUID())
        _ampLimit = AppStorage(wrappedValue:100,"ampLimit." + (record?.id.uuidString ?? "picker"))
    }
    private func dashboard(_ item:BatteryRecord) -> Dashboard? {
        radio.dashboard(item,ratedAh:ratedAh)
    }
    private var connecting: Bool { current && radio.active?.state != .connected }
    private func toggleConnection(_ item:BatteryRecord) {
        if item.brand == .redodo && !connecting {
            radio.setRedodoLink(!current,for:item)
        } else if current { radio.disconnect() } else { radio.reconnect(item) }
    }
    private func connectionAction(_ title:String, _ item:BatteryRecord) -> some View {
        Button {
            toggleConnection(item)
        } label: {
            SignalLamp(ready:current && radio.available,connecting:current && !radio.available,
                       pulse:current ? radio.pulse : .distantPast,failed:radio.failed)
                .frame(width:44,height:44)
                .background(accent.opacity(current ? 0.14 : 0.06),in:RoundedRectangle(cornerRadius:11))
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }.buttonStyle(.plain).foregroundStyle(accent).disabled(!current && !radio.ready)
         .accessibilityLabel(title + " " + item.name)
    }
    @ViewBuilder private func controlNotices(_ item:BatteryRecord) -> some View {
        if radio.capturing || radio.controlMessage != nil || (current && (radio.emergencyEvent != nil || radio.sample?.switchStateKnown == false)) {
            RedodoSwitches(radio:radio,id:item.id,connected:current)
        }
    }
    private func batteryConnection(_ item:BatteryRecord) -> some View {
        let connectionLime = Color(red:0.63,green:0.94,blue:0.24)
        let action = connecting ? "Cancel" : current ? "Disconnect" : "Connect"
        let state = connecting ? "Connecting" : current ? "Connected" : "Disconnected"
        return HStack(spacing:12) {
            connectionAction(action,item)
            VStack(alignment:.leading,spacing:2) {
                Text(state).foregroundColor(connecting ? .orange : current ? connectionLime : .red)
                    .font(.system(size:15,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.66)
                TimelineView(.periodic(from:.now,by:0.4)) { tick in
                    Text(radio.activityLabel(at:tick.date))
                        .font(.caption).foregroundStyle(Color(red:0.62,green:0.68,blue:0.64))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button {
                toggleConnection(item)
            } label: {
                Text(action).font(.system(size:13,weight:.semibold)).fixedSize()
                    .padding(.horizontal,12).padding(.vertical,10)
                    .foregroundStyle(current ? Color.white : Color.black)
                    .background(current ? Color(white:0.19) : connectionLime,in:RoundedRectangle(cornerRadius:10))
                    .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!current && !radio.ready)
        }.padding(12).frame(maxWidth:.infinity)
         .background(LinearGradient(colors:[Color(red:0.09,green:0.13,blue:0.10),surface],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
         .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.09)).allowsHitTesting(false))
    }
    private func connectionCard(_ item:BatteryRecord) -> some View {
        Group {
            if item.brand == .anker || item.brand == .redodo {
                batteryConnection(item)
            } else {
                packConnection(item)
            }
        }.padding(.leading,coverInsets.leading)
         .padding(.trailing,max(0,coverInsets.trailing - 12))
         .padding(.bottom,(item.brand == .anker || item.brand == .redodo) ? 0 : (coverInsets.trailing > 0 && headerSettings == nil ? 15 : connectionGap))
    }
    private func packConnection(_ item:BatteryRecord) -> some View {
        BatteryConnectionRow {
            VStack(alignment:.leading, spacing:8) {
                Text(item.brand.rawValue.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(accent)
                Text(item.name).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.65)
                HStack(spacing:6) {
                    connectionAction(connecting ? "Cancel" : current ? "Disconnect" : "Connect",item)
                    Group {
                        if connecting {
                            Text(radio.status).lineLimit(2)
                        } else if current {
                            VStack(alignment:.leading,spacing:2) {
                                Text("Connected").foregroundStyle(accent)
                                Text(radio.status).foregroundStyle(.white).lineLimit(2)
                            }
                        } else {
                            Button {
                                if item.brand == .redodo { radio.setRedodoLink(true,for:item) }
                                else { radio.reconnect(item) }
                            } label: {
                                VStack(alignment:.leading,spacing:2) {
                                    Text("Disconnected").foregroundStyle(.red)
                                    Text("Tap to connect").foregroundStyle(.white)
                                }.frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!radio.ready)
                        }
                    }
                    .font(.system(size:13,weight:.semibold))
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth:.infinity,alignment:.leading)
                        .frame(height:44)
                }
            }.padding(.horizontal,PhoneDashboard.enabled ? 8 : 10).padding(.vertical,PhoneDashboard.enabled ? 6 : 16).frame(maxWidth:.infinity,alignment:.leading)
             .background(surface,in:RoundedRectangle(cornerRadius:18))

        }
    }
    var current: Bool { record != nil && radio.active?.identifier == record?.id }
    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 535 && proxy.size.width > proxy.size.height
            if record != nil && splitDashboard {
                VStack(spacing:0) {
                    if !pinnedHeader { ConsoleHeader(identity:record?.id.uuidString ?? "add").padding(landscapeHeaderInsets).padding(.horizontal,16).padding(.top,8) }
                    HStack(alignment:.top,spacing:14) {
                        column(.controls,wide:false)
                        column(.details,wide:false)
                    }.padding(.horizontal,14)
                }
            } else {
                column(.combined,wide:wide,insidePortrait:proxy.size.width >= 535 && !wide)
            }
        }
    }

    private func cellReadings(_ sample:Dashboard,live:Bool,grid:Bool) -> some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let flow = DialFlow(state:sample.state,live:live,age:tick.date.timeIntervalSince(sample.date))
            CellPanel(sample:sample,live:flow != .offline,showGrid:grid)
                .saturation(flow == .offline && !shortLandscape ? 0 : 1)
                .opacity(flow == .offline ? 0.65 : 1)
        }
    }

    private func column(_ lane:DashboardLane,wide:Bool,insidePortrait:Bool = false) -> some View {
        let cover = lane == .combined && (coverInsets.leading + coverInsets.trailing > 0)
        let swipe = swipeHistory && lane == .combined
        let layout = wide ? AnyLayout(HStackLayout(alignment:.center,spacing:12)) : AnyLayout(VStackLayout(spacing:16))
        // Keep the next section below the initial viewport on the inner display.
        let groupSpacing: CGFloat = {
            if PhoneDashboard.enabled {
                if shortLandscape { return 9 }
                return min(19,max(13,13 + (phoneHeight - 650) / 5))
            }
            if cover || shortLandscape { return 8 }
            if lane == .controls && record?.brand == .redodo { return 16 }
            if lane == .controls && record?.brand == .anker { return 24 }
            if lane == .combined && pinnedHeader && insidePortrait && record?.brand == .anker { return 17 }
            return lane == .combined && !pinnedHeader ? 16 : 12
        }()
        return ScrollView {
            VStack(alignment:.leading,spacing:groupSpacing) {
                if lane == .combined && !pinnedHeader {
                    ConsoleHeader(identity:record?.id.uuidString ?? "add").padding(coverInsets).padding(landscapeHeaderInsets)
                }
                if let item = record {
                    if lane != .details && (!wide || item.brand == .anker || item.brand == .redodo || dashboard(item) == nil) { connectionCard(item) }
                } else {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Your batteries").font(.title2.bold())
                        if radio.status != "Ready" { Text(radio.status).font(.caption).foregroundStyle(.secondary) }
                        BatteryPicker(radio: radio)
                        if radio.active != nil { Button("Cancel connection") { radio.disconnect() } }
                    }.card().padding(coverInsets).padding(landscapeHeaderInsets)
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
                        StationPanel(radio:radio,id:item.id,celsius:useCelsius,lane:lane,swipe:swipe)

                    } else {
                        let live = current && radio.active?.state == .connected && (item.brand == .redodo ? radio.sample != nil : radio.epoch != nil || radio.elite != nil)
                        let display = dashboard(item)
                        if let sample = display {
                            let history = Trends(redodo:sample.redodo != nil,seriesCount:sample.seriesCount,ampLimit:Double(ampLimit),points:radio.logs[item.id] ?? [],saveError:radio.logErrors.contains(item.id),compact:swipe).card(vertical:swipe ? 6 : 16)
                            if lane == .details {
                                if item.brand == .redodo {
                                    IndicatorRow(sample:sample,cached:!live,id:item.id)
                                }
                                if !shortLandscape || item.brand != .redodo { history }
                            }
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
                                    if wide && item.brand != .redodo { connectionCard(item).frame(maxWidth:.infinity) }
                                    ChargeCard(heat:packHeat.range,sample:sample,coldLimit:item.brand == .redodo ? packHeat.range.high : nil,live:live,surgeStart:radio.surge.start,limit:item.brand == .redodo ? 100 : Double(ampLimit)).frame(maxWidth:.infinity)
                                        .historySwipeZone(swipe,showingHistory:historyVisible,graph:history)
                                }
                            }
                            if item.brand == .redodo {
                                if lane == .controls {
                                    RedodoSwitches(radio:radio,id:item.id,connected:current,quick:true)
                                } else if lane == .combined {
                                    VStack(spacing:PackTile.gap) {
                                        RedodoSwitches(radio:radio,id:item.id,connected:current,quick:true)
                                        IndicatorRow(sample:sample,cached:!live,id:item.id)
                                    }
                                }
                            } else if lane != .controls {
                                IndicatorRow(sample:sample,cached:!live,id:item.id)
                                    .padding(.bottom,lane == .details ? connectionGap : 0)
                            }
                            if lane != .details && item.brand == .redodo { controlNotices(item) }
                            if lane == .controls && item.brand == .redodo {
                                cellReadings(sample,live:live,grid:true)
                            }
                            if lane != .controls {
                                LazyVGrid(columns: Array(repeating:GridItem(.flexible()),count:item.brand == .redodo ? 3 : (wide ? 4 : 2)), spacing: PhoneDashboard.enabled && shortLandscape ? 6 : 12) {
                                    if let r = sample.redodo {
                                        metric("Output", String(format: "%.2f V",r.output), "bolt.horizontal")
                                    } else {
                                        metric("Pack Voltage", String(format: "%.2f V", sample.volts), "bolt")
                                        metric("Avg. Cell", String(format:"%.3f V",sample.volts/Double(sample.seriesCount)), "bolt.horizontal")
                                    }
                                    metric("Current", String(format: "%.2f A", sample.amps), "waveform.path")
                                    metric("Power", String(format: "%.1f W", sample.watts), "bolt.fill")
                                    if let r = sample.redodo {
                                        metric("Pack Voltage", String(format: "%.2f V", sample.volts), "bolt")
                                        metric("Est. Remaining",sample.capacityValid ? String(format:"%.2f Ah",sample.estimatedRemaining) : "—","battery.75percent")
                                        metric("Health", "\(r.health)%", "heart.fill")
                                    } else if sample.capacityValid {
                                        metric("Est. Remaining",String(format:"%.2f Ah",sample.estimatedRemaining),"battery.75percent")
                                        metric(item.brand == .elite ? "Rated Capacity" : "Full Capacity",String(format:"%.2f Ah",sample.full),"battery.100percent")
                                    } else if item.brand == .elite {
                                        metric("Capacity","Set Ah in Settings","battery.100percent")
                                        metric("Charge", "\(sample.percent)%","battery.75percent")
                                    }
                                    ForEach(sample.temperatures.indices,id: \.self) { i in
                                        let t = sample.temperatures[i]
                                        let label = sample.redodo == nil ? "Sensor \(i+1)" : (i == 0 ? "Cell Temp" : "BMS Temp")
                                        metric(label,useCelsius ? String(format:"%.1f °C",t) : String(format:"%.1f °F",t*1.8+32),"thermometer.medium")
                                    }
                                    if sample.temperatures.count % 2 == 1 {
                                        metric("Cell Count",String(sample.seriesCount),"square.grid.2x2")
                                    }
                                    if let cycles = sample.cycles {
                                        metric("Cycles", String(cycles), "repeat")
                                    } else {
                                        metric("Cell Spread","\(sample.spread) mV","scalemass")
                                    }
                                    if sample.redodo == nil && sample.capacityValid {
                                        metric("Est. Energy",String(format:"%.0f Wh",sample.estimatedRemaining * sample.volts),"bolt.batteryblock")
                                    }
                                }
                                if lane == .combined && !swipe { history }
                                if lane == .details && item.brand == .redodo {
                                    if shortLandscape { history }
                                } else {
                                    cellReadings(sample,live:live,grid:gauge != .cells)
                                }
                            }
                        } else if current && lane != .controls {
                            VStack(alignment: .center, spacing: 6) {
                                Text("Battery status").font(.headline)
                                Text(radio.brand == .redodo ? "—" : radio.level.map { "\($0)% from standard battery service" } ?? "No reading yet")
                                    .foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .center).card()
                        }
                        if lane != .details && display == nil && item.brand == .redodo {
                            RedodoSwitches(radio:radio,id:item.id,connected:current,quick:true).frame(maxWidth:.infinity)
                            controlNotices(item)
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
            .padding(.top,pinnedHeader ? 6 : (cover ? 10 : 16)).padding(.bottom,4)
            .padding(.horizontal,lane == .combined ? 16 : 0)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .environment(\.chargeTheme,theme)
        .environment(\.gaugeStyle,GaugeChoice(layout:gauge,bars:bars,scale:sizing.size(for:gauge).wrappedValue / 100,ringWidth:sizing.ringWidth,insideScreen:insidePortrait || (splitDashboard && !shortLandscape)))

    }
    // Divide extra landscape height between the top and bottom of three rows.
    private var metricInset: CGFloat {
        guard PhoneDashboard.enabled else { return 16 }
        return shortLandscape ? 9 + max(0,phoneHeight-286)/6 : 11
    }
    private func metric(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .center, spacing: PhoneDashboard.enabled ? 5 : 10) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }.lineLimit(1).minimumScaleFactor(0.68)
         .frame(maxWidth:.infinity).padding(.vertical,metricInset).padding(.horizontal,5)
         .background(surface,in:RoundedRectangle(cornerRadius:18))
    }
}
extension View {
    func card(vertical:CGFloat = 16) -> some View {
        self.padding(.horizontal,16).padding(.vertical,vertical).background(surface, in: RoundedRectangle(cornerRadius: 18))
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

enum GaugeLayout: String, CaseIterable {
    case circle = "Circle", horizontal = "Horizontal", cells = "Cells"
}
struct GaugeSizing: DynamicProperty {
    @AppStorage private var horizontal:Double
    @AppStorage private var circle:Double
    @AppStorage private var cells:Double
    @AppStorage var ringWidth:Double

    init(id:String, store:UserDefaults = .standard) {
        // Only the layout in use at upgrade inherits the old shared adjustment.
        let previous = GaugeLayout(rawValue:store.string(forKey:"gauge." + id) ?? "") ?? .circle
        if let old = store.object(forKey:"iconSize." + id) as? Double {
            let key = "iconSize." + previous.rawValue + "." + id
            if store.object(forKey:key) == nil { store.set(old,forKey:key) }
            store.removeObject(forKey:"iconSize." + id)
        }
        _horizontal = AppStorage(wrappedValue:110,"iconSize.Horizontal." + id,store:store)
        _circle = AppStorage(wrappedValue:105,"iconSize.Circle." + id,store:store)
        _cells = AppStorage(wrappedValue:100,"iconSize.Cells." + id,store:store)
        _ringWidth = AppStorage(wrappedValue:10,"ringWidth." + id,store:store)
    }

    func size(for layout:GaugeLayout) -> Binding<Double> {
        switch layout {
        case .horizontal: return $horizontal
        case .circle: return $circle
        case .cells: return $cells
        }
    }
}

struct GaugeChoice: EnvironmentKey {
    let layout: GaugeLayout
    let bars: Bool
    var scale: CGFloat = 1
    var ringWidth: CGFloat = 10
    var insideScreen = false
    static let defaultValue = GaugeChoice(layout:.circle,bars:true)
}
extension EnvironmentValues {
    var gaugeStyle: GaugeChoice {
        get { self[GaugeChoice.self] }
        set { self[GaugeChoice.self] = newValue }
    }
}
private func chargeColor(_ band: DialFlow.Band) -> Color {
    switch band {
    case .offline: return .gray
    case .critical: return .red
    case .low: return .yellow
    default: return Color(red:0.19,green:0.93,blue:0.33)
    }
}

enum ChargeTheme: String, CaseIterable {
    case pulse = "Pulse", electric = "Lightning", particles = "Particles"
}
private struct ChargeThemeKey: EnvironmentKey {
    static let defaultValue = ChargeTheme.electric
}
extension EnvironmentValues {
    var chargeTheme: ChargeTheme {
        get { self[ChargeThemeKey.self] }
        set { self[ChargeThemeKey.self] = newValue }
    }
}

private struct FlowMarkers: View {
    @Environment(\.chargeTheme) private var theme
    let level: Double
    let charging: Bool
    let rate: Double
    var columns = 0
    var gap: CGFloat = 0
    var color: Color = .green
    @State private var anchor = Date()
    @State private var offset = 0.0

    private func drawHorizontalFlow(_ ctx: inout GraphicsContext, size: CGSize, time: Double) {
        let width = (size.width - gap * Double(columns-1)) / Double(columns)
        var mask = Path()
        var end = 0.0
        for i in 0..<columns {
            let fill = segmentFill(level,index:i,count:columns)
            guard fill > 0 else { break }
            let left = Double(i)*(width+gap)
            end = left + width*fill
            mask.addRoundedRect(in:CGRect(x:left,y:0,width:width,height:size.height),
                                cornerSize:CGSize(width:gap*1.4,height:gap*1.4))
        }
        guard end > 0 else { return }
        var layer = ctx
        layer.clip(to:mask)
        layer.clip(to:Path(CGRect(x:0,y:0,width:end,height:size.height)))
        let clock = time
        func x(_ f:Double) -> Double { end * (charging ? f : 1-f) }
        switch theme {
        case .particles:
            for i in 0..<max(4,Int(end/7)) {
                let seed = Double(i)
                let u = (clock + seed*0.618).truncatingRemainder(dividingBy:1)
                let y = size.height*0.5 + size.height*0.43*sin(seed*19.2 + clock*0.7)
                let r = 1.4 + 0.65*sin(seed*32+clock*7)
                let dot = CGRect(x:x(u)-r,y:y-r,width:2*r,height:2*r)
                layer.fill(Path(ellipseIn:dot),with:.color(.white.opacity(min(1,min(u,1-u)*10))))
            }
        case .pulse:
            let u = clock.truncatingRemainder(dividingBy:1)
            let h = max(3,end*0.34)
            let band = CGRect(x:x(u)-h/2,y:0,width:h,height:size.height)
            layer.fill(Path(band),with:.linearGradient(Gradient(colors:[.clear,.white.opacity(0.58),.clear]),startPoint:CGPoint(x:band.minX,y:0),endPoint:CGPoint(x:band.maxX,y:0)))
        case .electric:
            let tick = floor(clock*18)
            for n in 0..<2 {
                let seed = Double(n)*27.1 + tick
                let base = 0.32 + Double(n)*0.36
                let spread = min(size.height*0.23,14)
                var bolt = Path(), forks = Path()
                for j in 0...14 {
                    let f = Double(j)/14
                    let y = size.height*base + spread*sin(seed*1.37+Double(j)*23.41)
                    let point = CGPoint(x:x(f),y:y)
                    if j == 0 { bolt.move(to:point) } else { bolt.addLine(to:point) }
                    if j == 4 || j == 9 {
                        forks.move(to:point)
                        forks.addLine(to:CGPoint(x:x(f+0.06),y:y+spread*0.6))
                        forks.addLine(to:CGPoint(x:x(f+0.11),y:y+spread*1.3))
                    }
                }
                let peak = (clock + base).truncatingRemainder(dividingBy:1)
                let glow = GraphicsContext.Shading.linearGradient(Gradient(colors:[.white.opacity(0.32),.white,.white.opacity(0.32)]),startPoint:CGPoint(x:x(peak-0.4),y:0),endPoint:CGPoint(x:x(peak+0.4),y:0))
                layer.stroke(bolt,with:.color(.white.opacity(0.2)),style:StrokeStyle(lineWidth:5,lineJoin:.round))
                layer.stroke(bolt,with:glow,style:StrokeStyle(lineWidth:1.8,lineJoin:.round))
                layer.stroke(forks,with:glow,lineWidth:1)
            }
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/30)) { tick in
            Canvas { context, size in
                let radius = min(size.width,size.height)/2 - 16
                let center = CGPoint(x:size.width/2,y:size.height/2)
                let length = 0.82 * level
                let time = offset + max(0,tick.date.timeIntervalSince(anchor)) * rate
                if columns > 0 {
                    drawHorizontalFlow(&context, size:size, time:time)
                    return
                }
                let electric = theme == .electric
                let count = max(1,Int(ceil(level * (rate > 1 ? 5 : electric ? 3 : 1))))
                func point(_ u:Double, _ jitter:Double = 0) -> CGPoint {
                    let angle = (0.34 + length * (charging ? u : 1-u)) * 2 * Double.pi
                    return CGPoint(x:center.x + (radius+jitter)*cos(angle),y:center.y + (radius+jitter)*sin(angle))
                }
                if electric {
                    // Fixed discharge sites. Vary the branches and illumination instead of orbiting a marker.
                    let sites = max(1,Int(ceil(level*10)))
                    let clock = time * 3.5
                    for site in 0..<sites {
                        let seed = Double(site)
                        let phase = clock - seed*0.37
                        let intensity = 0.35 + 0.65*pow(0.5+0.5*cos(phase*3.2),2)
                        let epoch = floor(phase*6)
                        for strand in 0..<2 {
                            let shift = Double(strand)*2.8 + seed*1.9
                            var arc = Path()
                            var forks = Path()
                            for step in 0...20 {
                                let f = Double(step)/20
                                let u = (seed+f)/Double(sites)
                                let wave = sin(f*5+shift+clock)*min(9,radius*0.11)
                                let crackle = sin(f*32+epoch*3+shift)*1.1 + cos(f*71+epoch)*0.7
                                let radial = (wave+crackle)*sin(.pi*f)*min(1,level*16)
                                let p = point(u,radial)
                                if step == 0 { arc.move(to:p) } else { arc.addLine(to:p) }
                                if step == 9 && strand == 0 && intensity > 0.55 {
                                    forks.move(to:p)
                                    forks.addLine(to:point(u+0.08/Double(sites),radial*1.4))
                                    forks.addLine(to:point(u+0.21/Double(sites),radial*1.65))
                                }
                            }
                            context.opacity = intensity*(strand == 0 ? 1 : 0.55)
                            context.stroke(arc,with:.color(color.opacity(0.25)),style:StrokeStyle(lineWidth:8,lineJoin:.round))
                            context.stroke(arc,with:.color(.white.opacity(0.32)),lineWidth:3.3)
                            context.stroke(arc,with:.color(.white),lineWidth:1.7)
                            context.stroke(forks,with:.color(.white),lineWidth:1.1)
                        }
                    }
                    return
                }
                if theme == .particles {
                    for i in 0..<max(5,Int(level*32)) {
                        let seed = Double(i)
                        let u = (time + seed*0.618).truncatingRemainder(dividingBy:1)
                        let p = point(u,sin(seed*13+time*9)*4)
                        let r = 1.2 + 0.7*sin(seed*32+time*7)
                        context.opacity = min(1,min(u,1-u)*12)
                        let box = CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2)
                        context.fill(Path(ellipseIn:box.insetBy(dx:-4,dy:-4)),with:.radialGradient(Gradient(colors:[color,.clear]),center:p,startRadius:0,endRadius:r+4))
                        context.fill(Path(ellipseIn:box),with:.color(.white))
                    }
                    return
                }
                for index in 0..<count {
                    let t = (time + Double(index)/Double(count)).truncatingRemainder(dividingBy:1)
                    context.opacity = min(1,min(t,1-t)*12)
                    let span = min(t,electric ? 0.24 : 0.32)
                    var previous = point(t)
                    for i in 1...48 {
                        let fraction = Double(i)/48
                        let u = t - span*fraction
                        let next = point(u)
                        var segment = Path()
                        segment.move(to:previous)
                        segment.addLine(to:next)
                        previous = next
                        let strength = 1-fraction
                        let width = 8-6*fraction
                        context.stroke(segment,with:.color(.white.opacity(strength)),style:StrokeStyle(lineWidth:width,lineCap:.round))
                    }
                    let head = point(t)
                    context.fill(Path(ellipseIn:CGRect(x:head.x-3,y:head.y-3,width:6,height:6)),with:.color(.white))
                }
            }
        }.onChange(of:rate) { previous, _ in
            let now = Date()
            offset = (offset + now.timeIntervalSince(anchor)*previous).truncatingRemainder(dividingBy:1)
            anchor = now
        }
    }
}

private extension DialTemperature {
    var color: Color {
        switch self {
        case .cold: return .blue
        case .normal: return .green
        case .warm: return .yellow
        case .hot: return .red
        }
    }
}

private struct FrostAmount: EnvironmentKey { static let defaultValue = 0.0 }
extension EnvironmentValues {
    var frostAmount:Double {
        get { self[FrostAmount.self] }
        set { self[FrostAmount.self] = newValue }
    }
}

// The texture stays fixed while a single edge advances over the casing.
private struct IceFront: Shape {
    var depth: Double
    let across: Bool
    var animatableData: Double {
        get { depth }
        set { depth = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x:0,y:rect.height))
        for i in 0...96 {
            let t = Double(i)/96
            let d = DialTemperature.iceEdge(depth, position:t)
            path.addLine(to: CGPoint(x:rect.width*(across ? d : t),
                                     y:rect.height*(1 - (across ? t : d))))
        }
        path.addLine(to: across ? .zero : CGPoint(x:rect.width,y:rect.height))
        path.closeSubpath()
        return path
    }
}

private struct FrostLayer:View {
    @Environment(\.gaugeStyle) private var gauge
    enum Direction { case up, across, ring }
    let direction:Direction
    let amount:Double
    let thaw:Bool
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        let coverage = visible || reduced ? amount : 0
        let ice = Color(red:0.56,green:0.87,blue:1)
        ZStack {
            LinearGradient(colors:[ice.opacity(0.65),.white.opacity(0.36),ice.opacity(0.48)],startPoint:.bottomLeading,endPoint:.topTrailing)
            Canvas { ctx, size in
                let density = min(170,max(12,Int(size.width * size.height / 60)))
                for i in 0..<density {
                    let x = CGFloat((i * 73) % 173)/173 * size.width
                    let y = CGFloat((i * i * 31 + 11) % 179)/179 * size.height
                    let r = CGFloat(1 + i % 5)
                    var crystal = Path()
                    for j in 0..<3 {
                        let a = Double(j)*Double.pi/3 + Double(i)
                        crystal.move(to:CGPoint(x:x-r*cos(a),y:y-r*sin(a)))
                        crystal.addLine(to:CGPoint(x:x+r*cos(a),y:y+r*sin(a)))
                    }
                    ctx.stroke(crystal,with:.color(.white.opacity(0.78)),lineWidth:0.8)
                }
            }
        }
        .mask {
            switch direction {
            case .ring:
                Circle().trim(from:0,to:0.82*coverage)
                    .stroke(style:StrokeStyle(lineWidth:gauge.ringWidth,lineCap:.round)).rotationEffect(.degrees(122.4)).padding(gauge.ringWidth/2)
            case .up,.across:
                IceFront(depth:coverage,across:direction == .across)
            }
        }
        .opacity(coverage > 0 ? 1 : 0)
        .animation(reduced ? nil : .linear(duration:1.4),value:coverage)
        // Warmth softens the ice without sending the freezing edge backwards.
        .opacity(thaw ? 0.54 : 1)
        .animation(reduced ? nil : .easeInOut(duration:2.4),value:thaw)
        .onAppear { visible = true }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DialPanel<Content: View>: View {
    let date: Date?
    let temperature: Double?
    var coldLimit: Int? = nil
    @AppStorage("useCelsius") private var celsius = false
    @Environment(\.gaugeStyle) private var gauge
    @Environment(\.shortLandscape) private var short
    @Environment(\.phonePageHeight) private var phoneHeight
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        let heightScale: CGFloat = gauge.layout == .horizontal || (gauge.layout == .circle && gauge.insideScreen) ? 1.12 : 1
        // Reserve the same portrait footprint when changing gauge style.
        let cardScale: CGFloat = PhoneDashboard.enabled && !short ? 1 : heightScale
        Color.clear.aspectRatio(1.78 / cardScale,contentMode:.fit)
            .frame(maxWidth:PhoneDashboard.enabled && short ? max(180,(phoneHeight - 150) * 1.78 / heightScale) : 460)
            .frame(maxWidth:.infinity)
            .overlay {
                GeometryReader { geometry in
                    let diameter = geometry.size.height / heightScale
                    let side = max(0,(geometry.size.width - diameter)/2 - 8)
                    ZStack(alignment:.bottom) {
                        content(diameter).environment(\.frostAmount,DialTemperature.frost(temperature,limit:coldLimit)).scaleEffect(gauge.scale)
                        HStack(alignment:.bottom,spacing:0) {
                            if let date {
                                VStack(alignment:.leading,spacing:2) {
                                    Text(date.formatted(date:.numeric,time:.omitted))
                                    Text(date.formatted(date:.omitted,time:.standard))
                                }
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.68)
                                .frame(width:side,alignment:.leading)
                                .accessibilityElement(children:.combine)
                            }
                            Spacer(minLength:0)
                            if let temperature, temperature.isFinite {
                                Label(String(format:"%.0f",celsius ? temperature : temperature*1.8+32) + (celsius ? "°C" : "°F"),systemImage:"thermometer.medium")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(DialTemperature(celsius:temperature,coldLimit:coldLimit).color)
                                    .frame(width:side,alignment:.trailing)
                            }
                        }.lineLimit(1).minimumScaleFactor(0.65)
                    }.frame(width:geometry.size.width,height:geometry.size.height)
                }
            }.card(vertical:PhoneDashboard.enabled && short ? 8 : 16)
    }
}

struct ChargeDial: View {
    @Environment(\.frostAmount) private var frost
    var heating = false
    private var icy:Bool { frost > 0 && (flow == .offline || surgeStart == nil) }
    let diameter: CGFloat
    let percent:Int?
    let status:String
    var duration:String? = nil
    let load: Double
    let flow: DialFlow
    var surgeStart: Date? = nil
    var cells: [Int] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.gaugeStyle) private var gauge
    private var tint:Color { chargeColor(flow.band(percent)) }
    var body:some View {
        let level = packFillFraction(percent ?? 0)
        if gauge.layout == .cells && !cells.isEmpty {
            VStack(spacing:0) {
                let width = diameter*1.72
                let columns = min(4,cells.count)
                let scale = min(width/CGFloat(columns)/46, (diameter*(duration == nil ? 0.73 : 0.60)-16)/62)
                let row = HStack(spacing:0) {
                    ForEach(cells.indices,id:\.self) { i in
                        let volts = String(format:"%.3f V",Double(cells[i])/1000)
                        VStack(spacing:3) {
                            CellBattery(heating:heating,bubbles:flow == .charging,percent:percent ?? 0,index:i,offline:flow == .offline)
                                .scaleEffect(scale)
                                .frame(width:38*scale,height:62*scale)
                                .saturation(flow == .offline ? 0 : 1)
                            Text("C\(i+1)").font(.system(size:11,weight:.bold)).foregroundStyle(.secondary)
                        }.frame(width:width/CGFloat(columns))
                         .accessibilityElement(children:.ignore)
                         .accessibilityLabel("Cell \(i+1), \(volts), pack charge \(percent ?? 0) percent")
                    }
                }
                if cells.count > columns {
                    ScrollView(.horizontal) { row }.frame(height:62*scale+18)
                } else { row }
                Group {
                    if let surgeStart, flow == .discharging {
                        TimelineView(.animation(minimumInterval:1.0/24,paused:phase != .active)) { tick in
                            let elapsed = max(0,tick.date.timeIntervalSince(surgeStart))
                            Text(status+" "+(duration ?? "")).font(.caption.bold())
                                .foregroundStyle(Color(red:1,green:0.85-0.69*Surge.progress(elapsed),blue:0.08))
                                .opacity(Surge.intensity(elapsed,reduce:reduceMotion))
                        }
                    } else {
                        VStack(spacing:0) {
                            if let duration {
                                Text(duration)
                                    .font(.system(size:diameter*0.21,weight:.bold,design:.rounded))
                                    .monospacedDigit()
                            }
                            if !status.isEmpty {
                                Text(status).font(.system(size:diameter*(duration == nil ? 0.12 : 0.085),weight:.bold))
                            }
                        }.foregroundStyle(tint)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width:diameter).frame(maxHeight:.infinity,alignment:.center)
            }.frame(width:diameter*1.72,height:diameter)
        } else if gauge.layout == .horizontal {
            VStack(spacing:diameter*0.05) {
                if let surgeStart, flow == .discharging {
                    TimelineView(.animation(minimumInterval:1.0/24,paused:phase != .active)) { tick in
                        let elapsed = max(0,tick.date.timeIntervalSince(surgeStart))
                        wide(level,Color(red:1,green:0.85-0.69*Surge.progress(elapsed),blue:0.08))
                            .opacity(Surge.intensity(elapsed,reduce:reduceMotion))
                    }
                } else { wide(level,tint) }
                Text(percent.map { "\($0)%" } ?? "—").font(.system(size:diameter*0.21,weight:.bold,design:.rounded)).foregroundStyle(tint)
                Text([duration,status.isEmpty ? nil : status].compactMap { $0 }.joined(separator:" "))
                    .font(.system(size:diameter*0.083,weight:.bold)).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width:diameter)
            }.frame(width:diameter*1.68,height:diameter*1.12).accessibilityElement(children:.combine)
        } else { circle(level) }
    }
    private func wide(_ level:Double,_ color:Color) -> some View {
        let count = gauge.bars ? 5 : 1
        let shape = RoundedRectangle(cornerRadius:diameter*0.077)
        return ZStack {
            HStack(spacing:diameter*0.03) {
                ForEach(0..<count,id:\.self) { i in
                    let fraction = segmentFill(level,index:i,count:count)
                    let bar = RoundedRectangle(cornerRadius:diameter*0.042)
                    ZStack {
                        bar.fill(.white.opacity(0.065))
                        GeometryReader { box in
                            LinearGradient(colors:[color.opacity(0.68),color,color.opacity(0.53)],startPoint:.bottom,endPoint:.top)
                                .frame(width:box.size.width*fraction,height:box.size.height)
                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                        }.clipShape(bar)
                        bar.strokeBorder(.white.opacity(0.16),lineWidth:1)
                    }
                }
            }.padding(diameter*0.046)
            if icy {
                FrostLayer(direction:.across,amount:frost,thaw:flow == .charging || (flow != .offline && heating))
                    .mask {
                        HStack(spacing:diameter*0.03) {
                            ForEach(0..<count,id:\.self) { _ in
                                RoundedRectangle(cornerRadius:diameter*0.042)
                            }
                        }
                    }
                    .padding(diameter*0.046)
            }
            shape.strokeBorder(color,lineWidth:3).shadow(color:color.opacity(0.55),radius:5)
                    .overlay(alignment:.trailing) { Capsule().fill(color).frame(width:diameter*0.05,height:diameter*0.21).offset(x:diameter*0.055) }
            if !reduceMotion && phase == .active && flow.moving && load > 0 && level > 0 {
                FlowMarkers(level:level,charging:flow == .charging,rate:surgeStart == nil ? DialFlow.rate(load) : 1.7,columns:count,gap:diameter*0.03,color:color)
                    .padding(diameter*0.046)
            }
            if flow == .charging {
                Image(systemName:"bolt.fill").font(.system(size:diameter*0.30,weight:.bold))
                    .foregroundStyle(.white).shadow(color:.black.opacity(0.8),radius:3)
            }
        }.frame(width:diameter*1.55,height:diameter*0.60)
        .offset(x:-diameter*0.028)
    }
    private func circle(_ level:Double) -> some View {
        ZStack {
            Circle().trim(from:0,to:0.82).stroke(Color.secondary.opacity(0.22),style:StrokeStyle(lineWidth:gauge.ringWidth,lineCap:.round)).rotationEffect(.degrees(122.4))
            let ring = Circle().trim(from:0,to:0.82 * level)
            let style = StrokeStyle(lineWidth:gauge.ringWidth,lineCap:.round)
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
            if icy {
                FrostLayer(direction:.ring,amount:frost,thaw:flow == .charging || (flow != .offline && heating)).padding(-gauge.ringWidth/2)
            }
            if !reduceMotion && phase == .active && flow.moving && load > 0 && level > 0 {
                FlowMarkers(level:level,charging:flow == .charging,rate:surgeStart == nil ? DialFlow.rate(load) : 1.7,color:tint)
                    .padding(-16)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            VStack(spacing:2) {
                Text(percent.map { String($0)+"%" } ?? "—").font(.system(size:diameter*0.295,weight:.bold,design:.rounded)).foregroundStyle(tint)
                if let duration {
                    Text(duration).font(.system(size:diameter*0.105,weight:.semibold,design:.rounded)).monospacedDigit()
                }
                if !status.isEmpty {
                    Text(status).font(.system(size:diameter*0.085,weight:.bold)).foregroundStyle(.secondary)
                }
            }.lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal,10)
            Image(systemName:"bolt.fill").font(.system(size:diameter*0.12,weight:.bold)).foregroundStyle(tint).offset(y:diameter*0.41)
        }.padding(max(0,(gauge.ringWidth - 10)/2)).frame(width:diameter,height:diameter)
        .accessibilityElement(children:.combine)
    }
}

private struct ChargeCard: View {
    let heat:HeatRange
    let sample: Dashboard
    let coldLimit: Int?
    let live: Bool
    let surgeStart: Date?
    let limit: Double
    var body:some View {
        DialPanel(date:sample.date,temperature:sample.temperatures.first,coldLimit:coldLimit) { diameter in
            TimelineView(.periodic(from:.now,by:1)) { tick in
                let time = live ? sample.dialTime(at:tick.date) : nil
                let age = tick.date.timeIntervalSince(sample.date)
                let flow = DialFlow(state:sample.state,live:live,age:age)
                let surge = flow == .discharging && sample.redodo != nil ? surgeStart : nil
                let heating = flow != .offline && sample.redodo?.indicators(heat:heat,live:live).last?.attention == true
                ChargeDial(heating:heating,diameter:diameter,percent:sample.percent,status:surge != nil ? "SURGE" : time?.label ?? sample.state,
                           duration:surge != nil ? String(format:"%.0f A",abs(sample.amps)) : time?.duration,
                           load:abs(sample.amps)/max(1,limit), flow:flow,surgeStart:surge,cells:sample.cells)
            }
        }
    }
}

private struct PackTile: View {
    static let gap:CGFloat = 4
    static var height:CGFloat { PhoneDashboard.enabled ? 64 : 72 }
    let icon:String
    let title:String
    let value:String
    let tint:Color
    var emphasized = false
    var body:some View {
        let shape = RoundedRectangle(cornerRadius:11)
        VStack(spacing:4) {
            Image(systemName:icon).font(.system(size:18,weight:.semibold))
                .frame(height:20).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.caption2.bold())
            Text(value).font(.caption2.monospacedDigit()).foregroundStyle(tint)
        }.lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal,2)
         .frame(minWidth:0,maxWidth:.infinity,minHeight:Self.height)
         .background(surface,in:shape)
         .overlay(shape.fill(tint.opacity(emphasized ? 0.13 : 0.045)))
         .overlay(shape.stroke(tint.opacity(emphasized ? 0.65 : 0.20)))
         .contentShape(shape)
    }
}

private struct EmergencyControl: View {
    var quick = false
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
                            Text(quick ? "Emergency Discharge?" : "Restore power?").font(.caption.bold())
                            Text("Loads off?").font(.caption2)
                            (quick ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:6))) {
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
                                if quick {
                                    PackTile(icon:"bolt.shield.fill",title:"Override",value:ready ? "Review" : "—",tint:ready ? alertRed : .gray)
                                } else {
                                    VStack(spacing:4) {
                                        Image(systemName:"bolt.shield.fill").font(.title2)
                                        Text("Emergency Discharge").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal,4)
                                        if ready { Text("Review").font(.caption2) }
                                    }.frame(maxWidth:.infinity,minHeight:112).contentShape(Rectangle())
                                }
                            }.disabled(!ready)
                        }
                    }.multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).frame(maxWidth:.infinity,minHeight:quick ? PackTile.height : 112)
                    .buttonStyle(.plain).foregroundStyle(ready ? alertRed : Color.gray)
                    .background((ready ? alertRed : Color.gray).opacity(quick && !confirming ? 0 : (ready ? 0.22 : 0.12)),in:RoundedRectangle(cornerRadius:14))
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
    var focus: String? = nil
    var quick = false
    @Environment(\.scenePhase) private var phase
    private struct Intent {
        let reserve: Bool
        let wake: Bool
        let target: Bool
        let expires: Date
    }
    @State private var pending: Intent?
    private func control(_ reserve: Bool, state: Bool?, now: Date, wake:Bool = false) -> some View {
        let title = wake ? "Wake" : reserve ? (quick ? "Reserve" : "Power Reserve") : "Discharge"
        let color = wake ? signalBlue : reserve ? startOrange : lime
        let ready = connected && phase == .active && state != nil && (!wake || state == false) && radio.canSwitch(id,reserve:reserve,target:state == false)
        let activeTint = ready ? color : Color.gray
        let shape = RoundedRectangle(cornerRadius:15)
        return Group {
            if let action = pending, action.reserve == reserve, action.wake == wake, action.expires > now, state == !action.target {
                VStack(spacing:7) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(wake ? "Enable output?" : action.target ? "Turn on?" : "Turn off?").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    (quick ? AnyLayout(VStackLayout(spacing:6)) : AnyLayout(HStackLayout(spacing:10))) {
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
                }.padding(quick ? 6 : 10).frame(maxWidth:.infinity,minHeight:quick ? PackTile.height : 112)
                    .background(surface,in:shape).overlay(shape.stroke(action.target ? lime.opacity(0.5) : Color.red.opacity(0.55)))
            } else {
                Button {
                    guard ready, let state else { return }
                    pending = Intent(reserve:reserve,wake:wake,target:!state,expires:Date().addingTimeInterval(12))
                } label: {
                    let icon = wake ? "sunrise.fill" : reserve ? "battery.25percent" : "bolt.horizontal.fill"
                    if quick {
                        let value = wake ? (ready ? "Ready" : "—") : (state.map { $0 ? "ON" : "OFF" } ?? "—")
                        PackTile(icon:icon,title:title,value:value,tint:activeTint,emphasized:ready && !wake && state == true)
                    } else {
                        VStack(spacing:7) {
                            Image(systemName:icon).font(.title3).foregroundStyle(color)
                            Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                            if !wake, let state { Text(state ? "ON" : "OFF").font(.caption.bold()).foregroundStyle(color) }
                        }.padding(10).frame(maxWidth:.infinity,minHeight:112)
                            .outputButtonSurface(color,quick:false)
                    }
                }.buttonStyle(.plain).disabled(!ready).accessibilityHint("Requires confirmation")
            }
        }.onChange(of:state) { _,_ in if pending?.reserve == reserve { pending = nil } }
    }
    var body: some View {
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    let r = connected && radio.active?.identifier == id ? radio.sample : nil
                    let fresh = r.map { (0...10).contains(tick.date.timeIntervalSince($0.date)) } ?? false
                    VStack(alignment:.center,spacing:quick ? 6 : 12) {
                        if !quick || focus != nil {
                        if focus != nil { Text("DEVICE CONTROLS").font(.caption.bold()).tracking(1.2).foregroundStyle(lime) }
                        if fresh, let event = radio.emergencyEvent {
                            Label(event,systemImage:"bolt.shield.fill").font(.subheadline).foregroundStyle(startOrange)
                        }
                        if fresh, let reading = r, !reading.switchStateKnown, !reading.hasFreshCutoff(at:tick.date) {
                            LabeledContent("Output",value:reading.outputState).foregroundStyle(startOrange)
                            Text(reading.outputDetail).font(.caption)
                        }
                        }
                        if let focus {
                            if !fresh {
                                Text("Connect to this battery for a live reading.").font(.caption)
                            } else if focus == "Emergency" {
                                EmergencyControl(radio:radio,id:id,connected:radio.active?.identifier == id)
                            } else {
                                let reserve = focus == "Reserve"
                                control(reserve,state:reserve ? r?.reserveEnabled : r?.dischargeEnabled,now:tick.date,wake:focus == "Wake")
                            }
                        } else if quick {
                            HStack(spacing:PackTile.gap) {
                                control(false,state:fresh ? r?.dischargeEnabled : nil,now:tick.date,wake:true)
                                control(false,state:fresh ? r?.dischargeEnabled : nil,now:tick.date)
                                control(true,state:fresh ? r?.reserveEnabled : nil,now:tick.date)
                                VStack {
                                    EmergencyControl(quick:true,radio:radio,id:id,connected:connected && (pending?.expires ?? .distantPast) <= tick.date)
                                }.frame(maxWidth:.infinity)
                            }
                        }
                        if let action = pending, tick.date < action.expires {
                            Text("Engine off. Disconnect loads and chargers. " + (action.reserve ? (action.target ? "Reserve can interrupt output near 25%." : "Starting capacity will no longer be reserved.") : (action.target ? "This can energize the terminals." : "This interrupts output.")))
                                .font(.caption).foregroundStyle(startOrange)
                        }
                        if !quick && (radio.capturing || (fresh && focus != nil) || radio.controlMessage != nil) {
                            Text(radio.capturing ? "Read-only capture · controls and polling paused" : radio.controlMessage ?? "Confirm changes with the engine off and loads disconnected.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.multilineTextAlignment(.center).padding(quick ? 0 : 16).background(quick ? Color.clear : surface,in:RoundedRectangle(cornerRadius:18))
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
        Control("Self-Heating","thermometer.medium",startOrange,"Self-heating is automatic. This indicator is read-only."),
        Control("Cutoff","battery.0percent",.cyan,"The controller cutoff is separate from the warning in Settings. An adjustable cutoff has not been confirmed."),
        Control("Override","bolt.shield.fill",alertRed,"Redodo calls this Emergency Discharge. Review the Override button below the battery after resolving the cutoff."),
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
        case "Self-Heating":
            switch item.value {
            case "Normal": return .green
            case "Cold", "Off": return signalBlue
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
            HStack(spacing:PackTile.gap) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    let tint = self.tint(for:item)
                    Button {
                        withAnimation(.easeInOut(duration:0.2)) {
                            selection = selection == index ? nil : index
                        }
                    } label: {
                        PackTile(icon:item.icon,title:item.name,value:item.value,tint:tint,emphasized:selection == index)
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

private func drawLiquid(_ context:inout GraphicsContext, _ size:CGSize, _ fill:CellLiquid,
                        _ time:Double, _ index:Int, _ bubbles:Bool) {
    guard fill.level > 0 else { return }
    for inner in [false,true] {
        let angle = time * (inner ? -1.65 : 1.22) + Double(index) * 0.83 + (inner ? 0 : 2.2)
        var path = Path()
        path.move(to:CGPoint(x:0,y:size.height))
        for step in 0...32 {
            let x = Double(step)/32
            let y = fill.surface(x:x,phase:angle,inner:inner)
            path.addLine(to:CGPoint(x:x*size.width,y:y*size.height))
        }
        path.addLine(to:CGPoint(x:size.width,y:size.height))
        path.closeSubpath()
        let hue = chargeColor(DialFlow.idle.band(Int((fill.level*100).rounded())))
        let colors = inner ? [hue,hue.opacity(0.65),hue.opacity(0.28)] : [hue.opacity(0.6),hue.opacity(0.18)]
        let top = CGPoint(x:0,y:(1-fill.level)*size.height)
        context.fill(path,with:.linearGradient(Gradient(colors:colors),startPoint:top,endPoint:CGPoint(x:0,y:size.height)))
    }
    if bubbles {
        for i in 0..<7 {
            let seed = Double(index*7+i)
            let cycle = time * (0.4+Double(i%3)*0.07) + seed*0.38197
            let t = cycle - floor(cycle)
            let x = 0.5 + sin(seed*15.3)*0.32 + sin(t*7+seed)*0.06
            let y = 1 - t * min(1,fill.level+0.18)
            let r = min(3,size.width*0.033) * (1+0.35*sin(seed))
            let rect = CGRect(x:x*size.width-r,y:y*size.height-r,width:2*r,height:2*r)
            context.fill(Path(ellipseIn:rect),with:.color((y < 1-fill.level ? chargeColor(DialFlow.idle.band(Int((fill.level*100).rounded()))) : .white).opacity(0.8*sin(t * .pi))))
        }
    }
}

private struct CellBattery: View {
    @Environment(\.frostAmount) private var frost
    var heating = false
    let bubbles: Bool
    let percent: Int
    let index: Int
    let offline: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    private let casing = RoundedRectangle(cornerRadius: 7, style: .continuous)

    private var liquid: some View {
        let fill = CellLiquid(percent:percent)
        let paused = offline || reduceMotion || phase != .active || fill.level == 0
        return TimelineView(.animation(minimumInterval:1.0/24,paused:paused)) { tick in
            let time = reduceMotion ? 0 : tick.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                drawLiquid(&context,size,fill,time,index,bubbles)
            }
        }
    }

    var body: some View {
        VStack(spacing: 1) {
            Capsule().fill(.white.opacity(0.9)).frame(width:12,height:3)
            ZStack {
                Color(white:0.035)
                liquid.clipShape(RoundedRectangle(cornerRadius:5)).padding(2)
                if frost > 0 {
                    FrostLayer(direction:.up,amount:frost,thaw:!offline && (bubbles || heating))
                        .clipShape(RoundedRectangle(cornerRadius:5)).padding(2)
                }
                Capsule().fill(.white.opacity(0.35)).frame(width:2,height:11).offset(x:-14,y:13)
                Capsule().fill(.white.opacity(0.65)).frame(width:1,height:7).offset(x:15,y:-19)
                Text("\(percent)%").font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,2)
                    .foregroundStyle(.white).shadow(color:.black,radius:2)
            }
            .frame(width: 38, height: 58)
            .clipShape(casing)
            .overlay(casing.strokeBorder(.white.opacity(0.8),lineWidth:1))
        }.accessibilityHidden(true)
    }
}

private struct CellVoltageBars: View {
    let cells: [Int]
    var body: some View {
        ForEach(cells.indices,id:\.self) { i in
            HStack {
                Text("Cell \(i+1)").font(.caption)
                GeometryReader { box in
                    Capsule().fill(.white.opacity(0.16))
                        .overlay(alignment:.leading) {
                            Capsule().fill(Color(red:0.12,green:0.88,blue:0.32))
                                .frame(width:box.size.width*LiFeScale.cellFraction(cells[i]))
                        }
                }.frame(height:4)
                Text(String(format:"%.3f V",Double(cells[i])/1000)).monospacedDigit()
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Cell \(i+1), \(cells[i]) millivolts")
        }
    }
}

private struct CellPanel: View {
    @Environment(\.insideLandscape) private var split
    @Environment(\.shortLandscape) private var short
    private var strip:Bool { split && sample.redodo != nil && sample.cells.count == 4 }
    let sample: Dashboard
    let live: Bool
    let showGrid: Bool

    private func tile(_ index: Int) -> some View {
        let voltage = String(format: "%.3f V", Double(sample.cells[index]) / 1000)
        let layout = strip ? AnyLayout(VStackLayout(spacing:3)) : AnyLayout(HStackLayout(spacing:10))
        return layout {
            if !strip || !short { CellBattery(bubbles:live && sample.state == "CHARGING",percent:sample.percent,index:index,offline:!live) }
            VStack(alignment: strip ? .center : .leading, spacing: 5) {
                Text("Cell \(index + 1)").font(.subheadline.weight(.medium))
                Text(voltage).font((strip ? Font.subheadline : Font.title3).bold().monospacedDigit())
                if strip && short {
                    ProgressView(value:Double(min(100,max(0,sample.percent))),total:100)
                        .progressViewStyle(.linear)
                        .tint(sample.percent <= 10 ? Color.red : sample.percent <= 20 ? Color.orange : accent)
                        .padding(.horizontal,4)
                        .animation(.easeInOut(duration:0.35),value:sample.percent)
                }
            }.lineLimit(1).minimumScaleFactor(0.72)
        }
        .padding(.vertical, strip ? 5 : 12).padding(.horizontal, strip ? 2 : 7)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cell \(index + 1), \(voltage), pack charge \(sample.percent) percent")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                LabeledContent("Cell Voltages", value: sample.cells.isEmpty ? "Pending" : "Δ \(sample.spread) mV").font(.headline)
                if !sample.cells.isEmpty, let balance = sample.indicators.first(where: { $0.name == "Balance" }),
                   !balance.value.hasPrefix("Δ") {
                    Text(balance.value).font(.subheadline)
                        .foregroundStyle(balance.attention ? startOrange : accent)
                }
            }
            if showGrid {
                if !sample.cells.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum:0), spacing:7), count:strip ? 4 : 2), spacing: 7) {
                        ForEach(sample.cells.indices, id: \.self) { i in tile(i) }
                    }.padding(.horizontal, -7)
                }
            } else {
                CellVoltageBars(cells:sample.cells)
            }
            Divider()
            if let r = sample.redodo { LabeledContent("Lifetime Discharge",value:String(format:"%.2f Ah",r.total)) }
            if let r = sample.epoch, r.remaining <= r.full {
                LabeledContent("Reported Remaining",value:String(format:"%.2f Ah",r.remaining))
            }
            if let r = sample.epoch {
                if let switches = r.switches {
                    LabeledContent("Charge MOS",value:switches & 1 == 0 ? "Off" : "On")
                    LabeledContent("Discharge MOS",value:switches & 2 == 0 ? "Off" : "On")
                }
                if let manufacture = r.manufacture { LabeledContent("Manufactured",value:manufacture) }
                if !r.balancingCells.isEmpty {
                    LabeledContent("Balancing Cells",value:r.balancingCells.map(String.init).joined(separator:", "))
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
    private var lastCommand = Date.distantPast
    private var lastIncoming = Date.distantPast
    func activityLabel(at date:Date) -> String {
        guard ready else { return status }
        guard active != nil else { return "Ready" }
        if failed && pulse >= max(lastCommand,lastIncoming) { return status }
        if date.timeIntervalSince(lastCommand) < 0.8 { return "Sending command…" }
        if date.timeIntervalSince(lastIncoming) < 1.4 { return "Receiving data…" }
        return "Ready"
    }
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
            data["packID"] = page
            data["redodo"] = item.brand == .redodo
            if selected, available, item.brand == .redodo, let sample,
               (0...10).contains(Date().timeIntervalSince(sample.date)) {
                data["discharge"] = sample.dischargeEnabled
                data["reserve"] = sample.reserveEnabled
                data["emergency"] = canRecover(item.id)
            }
            if item.brand == .anker, let r = station ?? logs[item.id]?.last?.station {
                data["date"] = r.date
                if let input = r.values[173], let output = r.values[174] {
                    data["power"] = String(format:"%+d W",input-output)
                }
                data["charge"] = "\(r.percent)%"
                data["in"] = r.values[173].map { "\($0) W" }
                data["out"] = r.values[174].map { "\($0) W" }
            } else if item.brand == .redodo, let r = snapshots[item.id] {
                data["in"] = String(format:"%.1f W",max(0,r.volts*r.amps))
                data["out"] = String(format:"%.1f W",max(0,-r.volts*r.amps))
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
        for key in ["snapshot.","epoch.","elite.","ratedAh.","cells.","warning.","ampLimit.","heatLow.","heatHigh.","heatMinimum.","chargeTheme.","gauge.","iconSize.","iconSize.Circle.","iconSize.Horizontal.","iconSize.Cells.","ringWidth.","bars."] { UserDefaults.standard.removeObject(forKey:key + item.id.uuidString) }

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
        lastCommand = Date()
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
        lastCommand = Date()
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
        lastCommand = Date()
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
            lastCommand = .distantPast
            lastIncoming = .distantPast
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
        if p === active, error == nil, c.value?.isEmpty == false, c === input || capturing {
            lastIncoming = Date()
        }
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


// Display bands only. A custom heater threshold cannot mask the warm or hot bands.
enum DialTemperature {
    static func iceEdge(_ depth:Double, position:Double) -> Double {
        let d = min(1,max(0,depth))
        let grain = 0.08*sin(position*37) + 0.06*sin(position*109) + 0.04*sin(position*211)
        return d + grain*d*(1-d)
    }
    static func frost(_ temperature:Double?, limit:Int?) -> Double {
        guard let t = temperature, t.isFinite, DialTemperature(celsius:t,coldLimit:limit) == .cold else { return 0 }
        let threshold = limit.map(Double.init) ?? (40.0-32)/1.8
        return min(1,0.15 + (threshold - t) * 0.085)
    }
    case cold, normal, warm, hot
    init(celsius:Double, coldLimit:Int? = nil) {
        let fahrenheit = celsius * 1.8 + 32
        if fahrenheit >= 90 { self = .hot }
        else if fahrenheit >= 80 { self = .warm }
        else if coldLimit.map({ celsius <= Double($0) }) ?? (fahrenheit < 40) { self = .cold }
        else { self = .normal }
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
            value = "Off"
            detail = cell < low ? "Below the configured heating range." : "Below the minimum charging current. Discharge alone cannot identify heater activity."
        } else {
            value = "Normal"
            detail = live ? "No BMS warnings." : "Saved reading. No live heating estimate."
        }
        return PackIndicator(name:"Self-Heating",icon:"thermometer.medium",value:value,
            detail:detail+" Heating is automatic. Heater activity is unconfirmed.",attention:value == "≈ Enabled")
    }
}

extension Array where Element == PackIndicator {
    var dashboardOrder: [PackIndicator] {
        let order = ["Balance","BMS","Cells","Self-Heating"]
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
        width >= 535 && height >= 320 && width > height * 1.1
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
                detail:"Cell Voltages · "+range+". "+(healthy ? "Healthy describes voltage agreement only. Capacity health is separate." : "Showing the lowest cell voltage."),attention:false),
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
        return (duration, amps > 0 ? "TO FULL" : reserve ? "TO RESERVE" : "")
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
            PackIndicator(name:"Self-Heating",icon:"thermometer.medium",value:"Unknown",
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
            PackIndicator(name:"Self-Heating",icon:"thermometer.medium",value:"Unknown",detail:"Heater state unavailable.",attention:true)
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
