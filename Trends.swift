import SwiftUI
import Charts

private enum Metric: String, CaseIterable {
    case charge = "Charge", volts = "Volts", amps = "Amps", watts = "Watts", temperature = "Temp"
    var tint: Color {
        switch self { case .charge: lime; case .volts: .cyan; case .amps: startOrange; case .watts: .purple; case .temperature: .pink }
    }
    func value(_ p: BatteryPoint) -> Double {
        switch self { case .charge: Double(p.percent); case .volts: p.volts; case .amps: p.amps; case .watts: p.watts; case .temperature: p.temperature(celsius:true) ?? .nan }
    }
    func label(_ p: BatteryPoint,celsius:Bool) -> String {
        switch self {
        case .temperature: p.temperature(celsius:celsius).map { String(format:"%.1f", $0) + (celsius ? " °C" : " °F") } ?? "—"
        case .charge: "\(p.percent)%"
        case .volts: String(format:"%.2f V",p.volts)
        case .amps: String(format:"%+.2f A",p.amps)
        case .watts: String(format:"%+.1f W",p.watts)
        }
    }
}

private struct PlotPoint: Identifiable {
    let point: BatteryPoint
    let segment: Int
    var id: Date { point.date }
}

private struct HistorySummary:View {
    let rows:[BatteryPoint]
    let keys:[String]
    let labels:[String]
    let unit:String
    var body:some View {
        let stats = BatteryPoint.stats(rows)
        VStack(spacing:8) {
            ForEach(keys.indices,id:\.self) { i in
                if let values = stats[keys[i]] {
                    let numbers = [values.low,values.high,values.average]
                    let titles = ["Min","Max","Avg"]
                    VStack(spacing:5) {
                        if !labels[i].isEmpty {
                            Text(labels[i]).font(.subheadline.bold())
                                .foregroundStyle(i == 0 ? Color.cyan : startOrange)
                        }
                        HStack(alignment:.firstTextBaseline,spacing:4) {
                            ForEach(titles.indices,id:\.self) { column in
                                HStack(spacing:4) {
                                    Text(titles[column]).font(.caption2).foregroundStyle(.secondary)
                                    Text(format(numbers[column]) + (unit == "%" ? "" : " ") + unit)
                                        .font(.caption.bold().monospacedDigit())
                                }
                                .lineLimit(1).minimumScaleFactor(0.65)
                                .frame(maxWidth:.infinity)
                                .accessibilityElement(children:.combine)
                            }
                        }
                    }
                }
            }
        }.frame(maxWidth:.infinity)
    }
    func format(_ v:Double) -> String {
        String(format:unit == "V" ? "%.3f" : unit == "A" ? "%.2f" : "%.1f",unit == "°F" ? v*1.8+32 : v)
    }
}

struct Trends: View {
    @Environment(\.insideLandscape) private var split
    @Environment(\.shortLandscape) private var short
    let redodo:Bool
    @AppStorage("temperatureOverlay") private var overlay = false
    let seriesCount: Int
    let ampLimit: Double
    let points: [BatteryPoint]
    let saveError: Bool
    var compact = false
    @AppStorage("useCelsius") private var celsius = false
    @State private var metric = Metric.charge
    @State private var duration = 900
    @State private var cursor: Date?
    private func plot(_ rows: [BatteryPoint], output:Bool = false) -> [PlotPoint] {
        var segment = 0
        var data = [PlotPoint]()
        for var p in rows {
            if output {
                guard let v = p.outputVolts else { segment += 1; continue }
                p.volts = v
            }
            if metric == .temperature && p.temperature(celsius:true) == nil { segment += 1; continue }
            if let last = data.last, (p.hourSummary?.first ?? p.date).timeIntervalSince(last.point.date) > BatteryPoint.maxGap { segment += 1 }
            data.append(PlotPoint(point:p,segment:segment))
        }
        guard data.count > 480 else { return data }
        let width = (data.count + 239)/240
        return stride(from:0,to:data.count,by:width).flatMap { i -> [PlotPoint] in
            let group = data[i..<min(i+width,data.count)]
            let low = group.min { metric.value($0.point) < metric.value($1.point) }!
            let high = group.max { metric.value($0.point) < metric.value($1.point) }!
            return [group.first!,low,high,group.last!].reduce(into:[Date:PlotPoint]()) { $0[$1.id] = $1 }.values.sorted { $0.id < $1.id }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:compact ? 4 : 12) {
            HStack {
                Text("History").font(.headline).frame(maxWidth:.infinity,alignment:.leading)
                Menu {
                    Picker("Reading",selection:$metric) {
                        ForEach(Metric.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    HStack(spacing:3) {
                        Text(metric.rawValue).font(.subheadline.bold())
                        Image(systemName:"chevron.up.chevron.down").font(.caption2)
                    }.frame(minHeight:44)
                }
                Picker("Time range",selection:$duration) {
                    Text("15 min").tag(900)
                    Text("1 hour").tag(3600)
                    Text("6 hours").tag(21600)
                    Text("24 hours").tag(86400)
                    Text("48 hours").tag(172800)
                    Text("72 hours").tag(259200)
                    Text("7 days").tag(604800)
                    Text("14 days").tag(1209600)
                    Text("21 days").tag(1814400)
                    Text("1 month").tag(-1)
                    Text("6 months").tag(-6)
                    Text("9 months").tag(-9)
                    Text("12 months").tag(-12)
                }.labelsHidden().frame(maxWidth:.infinity,alignment:.trailing)
            }.lineLimit(1).minimumScaleFactor(0.7)
            if saveError { Text("History storage unavailable. Readings may be missing.").font(.caption).foregroundStyle(startOrange) }
            if let latest = points.last {
                let cutoff = BatteryLog.cutoff(latest.date,range:duration)
                let rows = points.filter { $0.date >= cutoff }
                let samples = metric == .temperature ? rows.filter { $0.temperature(celsius:true) != nil || $0.temperature(celsius:true,second:true) != nil } : rows
                if let last = samples.last {
                let selected = cursor.flatMap { t in samples.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } } ?? last
                if metric == .temperature {
                    HistorySummary(rows:rows,keys:["Cell","BMS"],labels:redodo ? ["Cell","BMS"] : ["T1","T2"],unit:celsius ? "°C" : "°F")
                } else if metric == .volts {
                    HistorySummary(rows:rows,keys:["Volts","Output"],labels:["Pack","Output"],unit:"V")
                } else {
                    HistorySummary(rows:rows,keys:[metric.rawValue],labels:[""],unit:metric == .charge ? "%" : metric == .amps ? "A" : "W")
                }
                if metric == .temperature {
                    temperaturePanel(rows,selected)
                } else if metric == .volts && redodo {
                    HStack {
                        Text(String(format:"Pack %.3f V",selected.volts)).foregroundStyle(Color.cyan)
                        Spacer()
                        Text(selected.outputVolts.map { String(format:"Output %.3f V",$0) } ?? "Output —").foregroundStyle(startOrange)
                    }.font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    HStack {
                        Text(selected.date.formatted(date:.abbreviated,time:.standard))
                        Spacer()
                        if let out = selected.outputVolts { Text(String(format:"Δ %+.3f V",selected.volts-out)) }
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    graph(rows,selected)
                    Text("Solid pack · Dashed output · Δ is pack minus output").font(.caption2).foregroundStyle(.secondary)
                } else {
                if cursor != nil {
                HStack(alignment:.firstTextBaseline) {
                    Text(metric.label(selected,celsius:celsius)).font(.title2.bold()).foregroundStyle(metric.tint)
                    Spacer()
                    Text(selected.date.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                graph(rows,selected)
                }
                if metric == .amps || metric == .watts {
                    let peak = rows.map { peakValue($0) }.max() ?? 0
                    let limit = scaleLimit(rows)
                    let unit = metric == .amps ? "A" : "W"
                    Text("±\(Int(limit)) \(unit) · " + (abs(selected.amps) < 0.05 ? "Idle" : selected.amps > 0 ? "Charging" : "Discharging"))
                        .font(.caption).foregroundStyle(.secondary)
                    if peak > limit {
                        Text(String(format:"Recorded peak %.2f ",peak) + unit + " exceeds the scale. Red points mark clipped readings.")
                            .font(.caption).foregroundStyle(startOrange)
                    }
                }
                if samples.count == 1 {
                    Text("The line begins with the next reading.").font(.caption).foregroundStyle(.secondary)
                }
                } else {
                    Text("No battery temperature recorded in this range.").font(.caption).foregroundStyle(.secondary)
                }
                if compact {
                    DisclosureGroup("Charging Details") { chargingDetails(rows) }.font(.caption)
                } else {
                    Divider()
                    chargingDetails(rows)
                }
            } else { EmptyView() }
        }.onChange(of:metric) { _,_ in cursor = nil }.onChange(of:duration) { _,_ in cursor = nil }
    }
    @ViewBuilder private func chargingDetails(_ rows:[BatteryPoint]) -> some View {
        let totals = BatteryPoint.charging(rows)
        if !compact { Text("Charging").font(.caption.bold()).foregroundStyle(.secondary) }
        HStack {
            Text(String(format:"%.2f Ah",totals.ah))
            Spacer()
            Text(String(format:"%.1f Wh",totals.wh))
            Spacer()
            Text(Duration.seconds(totals.seconds).formatted(.time(pattern:.hourMinuteSecond)))
        }.font(.subheadline.bold().monospacedDigit())
        let count = rows.reduce(0) { $0 + ($1.hourSummary?.backgroundCount ?? ($1.background == true ? 1 : 0)) }
        let totalCount = rows.reduce(0) { $0 + ($1.hourSummary?.count ?? 1) }
        if rows.contains(where:{ $0.hourSummary != nil }) {
            Text("Older hours show their last reading. Charging totals include the original samples.").font(.caption2).foregroundStyle(.secondary)
        }
        Text("\(totalCount) readings · \(count) in background")
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
    private func peakValue(_ p:BatteryPoint) -> Double {
        guard let h = p.hourSummary else { return abs(metric.value(p)) }
        return metric == .amps ? h.peakAmps : h.peakWatts
    }
    private func scaleLimit(_ rows:[BatteryPoint]) -> Double {
        metric == .watts ? BatteryPoint.wattScale(rows,amps:ampLimit,series:seriesCount) : ampLimit
    }
    private func graph(_ rows:[BatteryPoint], _ selected:BatteryPoint) -> some View {
        let dual = redodo && metric == .volts
        let outputs = dual ? rows.compactMap { $0.outputVolts } : []
        let values = rows.map(metric.value).filter { $0.isFinite } + outputs
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        let pad = max(metric == .charge || metric == .temperature ? 1 : 0.1,(hi-lo)*0.1)
        let magnitude = metric == .amps || metric == .watts
        let limit = scaleLimit(rows)
        let unit = metric == .amps ? " A" : " W"
        let voltage = metric == .volts ? LiFeScale.bounds(series:seriesCount,low:lo,high:hi) : nil
        let lower = magnitude ? -limit : metric == .charge ? 0.0 : (voltage?.lowerBound ?? lo-pad)
        let upper = metric == .charge ? 100.0 : (magnitude ? limit : (voltage?.upperBound ?? hi+pad))
        let end = rows.last!.date
        let start = min(rows.first!.date,end.addingTimeInterval(-30))
        let data = plot(rows)
        let terminal = dual ? plot(rows,output:true) : []
        return Chart {
            if magnitude {
                RuleMark(y:.value("Zero",0.0)).foregroundStyle(.secondary.opacity(0.65))
            }
            ForEach(data) { d in
                LineMark(x:.value("Time",d.id),y:.value(metric.rawValue,max(lower,min(upper,metric.value(d.point)))),series:.value("Session",d.segment))
                    .foregroundStyle(metric.tint).lineStyle(StrokeStyle(lineWidth:2))
                if magnitude && abs(metric.value(d.point)) > limit {
                    PointMark(x:.value("Time",d.id),y:.value(metric.rawValue,metric.value(d.point) < 0 ? -limit : limit)).symbolSize(30).foregroundStyle(Color.red)
                } else if data.count < 100 || d.point.hourSummary != nil {
                    PointMark(x:.value("Time",d.id),y:.value(metric.rawValue,max(lower,min(upper,metric.value(d.point))))).symbolSize(8).foregroundStyle(metric.tint)
                }
            }
            ForEach(terminal) { d in
                LineMark(x:.value("Time",d.id),y:.value("Output",d.point.volts),series:.value("Session",-1-d.segment))
                    .foregroundStyle(startOrange).lineStyle(StrokeStyle(lineWidth:2,dash:[6,4]))
                if terminal.count < 100 || d.point.hourSummary != nil {
                    PointMark(x:.value("Time",d.id),y:.value("Output",d.point.volts)).symbolSize(8).foregroundStyle(startOrange)
                }
            }
            if dual, let out = selected.outputVolts {
                PointMark(x:.value("Time",selected.date),y:.value("Output",out)).foregroundStyle(startOrange).symbolSize(80)
            }
            if cursor != nil {
            RuleMark(x:.value("Reading",selected.date)).foregroundStyle(.secondary.opacity(0.5))
            PointMark(x:.value("Time",selected.date),y:.value(metric.rawValue,max(lower,min(upper,metric.value(selected))))).foregroundStyle(metric.tint).symbolSize(42)
            }
        }.chartXScale(domain:start...end).chartYScale(domain:lower...upper)
         .chartXAxis { AxisMarks(values:.automatic(desiredCount:3)) }
          .chartYAxis {
             if magnitude {
                 AxisMarks(values:[-limit,0.0,limit]) { value in
                     AxisGridLine()
                     AxisTick()
                     AxisValueLabel {
                         if let n = value.as(Double.self) { Text((n > 0 ? "+" : "") + n.formatted() + unit) }
                     }
                 }
             } else if metric == .charge {
                 AxisMarks(values:[0.0,25.0,50.0,75.0,100.0]) { value in
                     AxisGridLine()
                     AxisTick()
                     AxisValueLabel {
                         if let n = value.as(Double.self) { Text("\(Int(n))%") }
                     }
                 }
             } else if dual && lower < 9.9 {
                 AxisMarks(values:.automatic(desiredCount:5))
             } else if let voltage {
                 AxisMarks(values: [voltage.lowerBound, 3.0*Double(seriesCount), 3.2*Double(seriesCount), 3.4*Double(seriesCount), voltage.upperBound]) { value in
                     AxisGridLine()
                     AxisTick()
                     AxisValueLabel {
                         if let v = value.as(Double.self) { Text(v.formatted(.number.precision(.fractionLength(1...2))) + " V") }
                     }
                 }
             } else { AxisMarks(values:.automatic(desiredCount:4)) }
         }
         .chartXSelection(value:$cursor).frame(height:compact ? 180 : (split && !short ? 240 : 194))
    }
}

struct StationPanel: View {
    @Environment(\.shortLandscape) private var short
    @Environment(\.connectionGap) private var connectionGap
    @Environment(\.phonePageHeight) private var phoneHeight
    @Environment(\.insideLandscape) private var insideLandscape
    @ObservedObject var radio:Radio
    let id:UUID
    let celsius:Bool
    let lane:DashboardLane
    let swipe:Bool
    var outputsOnly = false
    var outputFocus:String? = nil
    @Environment(\.historyFace) private var historyVisible
    @Environment(\.scenePhase) private var phase
    @State private var showingSOS = false
    @State private var pending:Change?
    struct Change {
        let op:Int, value:Int, title:String
        let expected:Int?
        let session:ObjectIdentifier
        let expiry:Date
    }
    var stationStatus:String {
        switch latest?.values[0xba] {
        case 1: return "DISCHARGING"
        case 2: return "CHARGING"
        case 0: return "STANDBY"
        default: return "CHARGE"
        }
    }
    var latest:StationReading? { radio.station ?? radio.logs[id]?.last?.station }
    func reading(_ key:Int) -> String {
        latest?.values[key].map { "\($0) W" } ?? "—"
    }
    func stage(_ op:Int,_ value:Int,_ title:String) {
        pending = Change(op:op,value:value,title:title,expected:radio.station?.values[Radio.stationKey(op)],session:radio.stationSession,expiry:Date().addingTimeInterval(12))
    }
    func send(_ op:Int,_ value:Int) {
        pending = nil
        radio.setStation(id,op:op,value:value,expected:radio.station?.values[Radio.stationKey(op)],session:radio.stationSession)
    }
    func choices(_ title:String,_ icon:String,_ op:Int,_ labels:[String],_ values:[Int],_ tint:Color) -> some View {
        VStack(spacing:6) {
            HStack {
                Label(title,systemImage:icon).font(.subheadline.bold())
                Spacer()
                if op == 79 {
                    Button("SOS") { stage(79,4,"Start SOS flashing"); showingSOS = true }.tint(startOrange)
                }
            }
            HStack(spacing:5) {
                ForEach(labels.indices,id:\.self) { i in
                    let selected = op == 79 && latest?.values[207] == values[i]
                    Button { send(op,values[i]) } label: {
                        Text(labels[i]).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth:.infinity,minHeight:44)
                            .foregroundStyle(selected ? Color.black : tint)
                            .background(selected ? tint : tint.opacity(0.11),in:RoundedRectangle(cornerRadius:10))
                    }.accessibilityLabel(title + " " + labels[i])
                }
            }
        }
    }
    private func confirmationIcon(_ symbol:String, _ color:Color) -> some View {
        Image(systemName:symbol)
            .font(.system(size:17,weight:.bold)).foregroundStyle(color)
            .frame(maxWidth:.infinity).frame(height:32)
            .background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:9))
            .frame(height:44).contentShape(Rectangle())
    }
    private var inlineConfirm: Bool { !outputsOnly || PhoneDashboard.enabled }
    private var outputHeight: CGFloat {
        if outputsOnly { return PhoneDashboard.enabled ? 52 : 62 }
        return PhoneDashboard.enabled ? 44 : 49
    }
    func output(_ op:Int,_ title:String,_ key:Int,_ tint:Color,_ now:Date,live:Bool) -> some View {
        let state = latest?.values[Radio.stationKey(op)]
        let on = state == 1
        let ready = live && (state == 0 || on)
        let color = ready && on ? (op == 74 ? lime : Color.cyan) : Color.gray
        let shape = RoundedRectangle(cornerRadius:14)
        return ZStack {
            if let change = pending, change.op == op, change.expiry > now,
               change.session == radio.stationSession, change.expected == state {
                VStack(spacing:0) {
                    if !inlineConfirm {
                        Text("Confirm?")
                            .font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                            .frame(height:18).offset(y:4)
                            .accessibilityLabel("Confirm " + change.title + "?")
                    }
                    HStack(spacing:inlineConfirm ? 3 : 8) {
                        Button { pending = nil } label: {
                            confirmationIcon("xmark", .white)
                        }.accessibilityLabel("Cancel")
                        if inlineConfirm {
                            Text(change.title + "?").font(.caption2.bold()).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.75).frame(width:42)
                        }
                        Button {
                            guard pending?.expiry == change.expiry, Date() < change.expiry else { return }
                            pending = nil
                            radio.setStation(id,op:op,value:change.value,expected:change.expected,session:change.session)
                        } label: {
                            confirmationIcon("checkmark", lime)
                        }.accessibilityLabel("Confirm " + change.title)
                    }.buttonStyle(.plain)
                }.padding(.horizontal,inlineConfirm ? 5 : 10)
                    .frame(maxWidth:.infinity).frame(height:outputHeight)
                    .background(Color(white:0.075),in:shape)
                    .overlay(shape.strokeBorder(lime.opacity(0.55),lineWidth:1))
            } else {
                Button { stage(op,on ? 0 : 1,title + (on ? " off" : " on")) } label: {
                    HStack(spacing:0) {
                        HStack(spacing:4) {
                            Text(title).font(.subheadline.bold()).foregroundStyle(color)
                            Text(on ? "ON" : state == 0 ? "OFF" : "—").foregroundStyle(.white)
                        }.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65)
                        Spacer(minLength:6)
                        Text(reading(key))
                            .font(.subheadline.bold()).monospacedDigit().foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }.padding(.horizontal,inlineConfirm ? 12 : 28).frame(maxWidth:.infinity).frame(height:outputHeight)
                     .outputButtonSurface(ready ? tint : Color.gray,
                                          fill:ready ? (on ? 0.19 : 0) : 0.025,
                                          border:ready ? (on ? 0.5 : 0.36) : 0.12)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Requires confirmation")
            }
        }.frame(maxWidth:.infinity).frame(height:outputHeight)
         .tint(color).disabled(state != 0 && state != 1)
    }
    var quickOutputs:some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let live = radio.stationReady && phase == .active && (0...10).contains(Date().timeIntervalSince(radio.station?.date ?? .distantPast))
            VStack(spacing:6) {
                if outputFocus == nil || outputFocus == "AC" { output(74,"AC",166,.yellow,tick.date,live:live) }
                if outputFocus == nil || outputFocus == "DC" { output(75,"DC",171,Color(red:0.25,green:0.59,blue:1),tick.date,live:live) }
            }.disabled(!live)
        }.onDisappear { pending = nil }.onChange(of:phase) { _,_ in pending = nil }
    }
    var controls:some View {
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let live = radio.stationReady && phase == .active && (0...10).contains(tick.date.timeIntervalSince(radio.station?.date ?? .distantPast))
            VStack(spacing:12) {
                Text("DEVICE CONTROLS").font(.caption.bold()).tracking(1.2).foregroundStyle(lime)
                choices("Light","lightbulb",79,["Off","Low","Mid","High"],[0,1,2,3],startOrange)
                choices("Screen","display",82,["Off","On"],[0,1],lime)
                choices("Screen Brightness","sun.max",76,["Low","Mid","High"],[1,2,3],lime)
                choices("Screen Timeout","timer",70,["20s","30s","1m","5m","30m"],[20,30,60,300,1800],lime)
                Text(radio.stationNotice).font(.caption).foregroundStyle(.secondary)
                    .frame(minHeight:18)
            }.disabled(!live).multilineTextAlignment(.center).card()
        }.onDisappear { pending = nil }.onChange(of:phase) { _,_ in pending = nil }
         .confirmationDialog("Start SOS flashing?",isPresented:$showingSOS,titleVisibility:.visible) {
            Button("Start SOS") {
                guard let change = pending, change.op == 79, change.expiry > Date() else { pending = nil; return }
                pending = nil
                radio.setStation(id,op:79,value:4,expected:change.expected,session:change.session)
            }
            Button("Cancel",role:.cancel) { pending = nil }
         }
    }
    var body:some View {
        if outputsOnly { quickOutputs } else { dashboard }
    }
    private func powerRow(_ key:Int,_ title:String,_ symbol:String,_ tint:Color) -> some View {
        HStack(spacing:4) {
            Image(systemName:symbol).accessibilityHidden(true)
            Text(title)
            Spacer(minLength:0)
            Text(reading(key)).font(.headline.monospacedDigit()).foregroundStyle(.white)
        }.foregroundStyle(tint).font(.subheadline.weight(.medium))
         .lineLimit(1).minimumScaleFactor(0.7).frame(height:outputHeight)
         .accessibilityElement(children:.combine)
    }
    private var portInset: CGFloat {
        guard PhoneDashboard.enabled else { return short ? 2 : 12 }
        return short ? 2.5 + max(0,phoneHeight-286)/4 : 10
    }
    @ViewBuilder private var dashboard:some View {
        let history = StationGraph(compact:swipe,celsius:celsius,points:radio.logs[id] ?? []).card(vertical:swipe ? 6 : 16)
        if lane != .details {
            DialPanel(date:latest?.date,temperature:latest?.values[185].map { Double($0) }) { diameter in
                TimelineView(.periodic(from:.now,by:1)) { tick in
                    let duration = radio.station?.dialTime(at:tick.date)
                    ChargeDial(diameter:diameter,percent:latest?.percent,
                               status:duration == nil ? stationStatus : (radio.station?.values[0xba] == 2 ? "TO FULL" : ""),
                               duration:duration,
                               load:DialFlow.stationLoad(radio.station?.values ?? [:]),
                               flow:DialFlow(state:stationStatus,live:radio.stationReady,
                                             age:tick.date.timeIntervalSince(radio.station?.date ?? .distantPast)))
                }
            }
            .historySwipeZone(swipe,showingHistory:historyVisible,graph:history)
        }
        if short ? lane != .controls : lane != .details {
            HStack(spacing:8) {
                VStack(spacing:0) {
                    powerRow(174,"Output","arrow.up.right",.cyan)
                    Divider().frame(height:6)
                    powerRow(173,"Input","arrow.down.left",lime)
                }.padding(.horizontal,10).frame(maxWidth:.infinity).background(Color(red:0.072,green:0.089,blue:0.081),in:RoundedRectangle(cornerRadius:16))
                quickOutputs.frame(maxWidth:.infinity)
            }.padding(.bottom,lane == .details ? connectionGap : 0)
        }
        if lane != .controls {
            if lane == .details && !short { history }
            if !insideLandscape {
                Text("PORT STATUS").font(.caption.bold()).tracking(1.2).foregroundStyle(lime)
                    .frame(maxWidth:.infinity)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:3),spacing:8) {
                ForEach([6,7,8,9,5,2],id:\.self) { i in
                    VStack(spacing:5) {
                        Image(systemName:i == 5 ? "sun.max" : i == 2 ? "powerplug" : "cable.connector")
                            .foregroundStyle(i == 5 || i == 2 ? lime : Color.cyan)
                        Text(i == 5 ? "Solar" : i == 2 ? "AC" : StationReading.labels[i])
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        Text(reading(StationReading.ports[i])).font(.title3.bold().monospacedDigit())
                    }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth:.infinity)
                     .padding(.vertical,portInset).padding(.horizontal,4)
                     .background(Color(white:0.08),in:RoundedRectangle(cornerRadius:14))
                     .accessibilityElement(children:.combine)
                }
            }
            if lane == .details && short { history }
        }
        if lane != .details { controls }
        if lane != .controls {
            if lane == .combined && !swipe { history }
            if radio.logErrors.contains(id) { Text("History storage unavailable").foregroundStyle(startOrange) }
        }
    }
}

private struct StationGraph:View {
    @Environment(\.insideLandscape) private var split
    @Environment(\.shortLandscape) private var short
    let compact:Bool
    var metricName:String {
        if key == 187 { return "Charge" }
        if key == 185 { return "Temp" }
        guard let index = StationReading.ports.firstIndex(of:key) else { return "Reading" }
        return StationReading.labels[index]
    }
    let celsius:Bool
    let points:[BatteryPoint]
    @State private var duration = 900
    @State private var key = 187
    let spans = [900,3600,21600,86400,172800,259200,604800,1209600,1814400,-1,-6,-9,-12]
    let names = ["15 min","1 h","6 h","24 h","48 h","72 h","7 d","14 d","21 d","1 mo","6 mo","9 mo","12 mo"]
    struct Entry:Identifiable { let id:Date, value:Int, group:Int }
    var rows:[Entry] {
        guard let end = points.last?.date else { return [] }
        let start = BatteryLog.cutoff(end,range:duration)
        var result = [Entry](), group = 0
        for p in points where p.date >= start {
            guard let r = p.station, let v = r.values[key] else { group += 1; continue }
            if let last = result.last, p.date.timeIntervalSince(last.id) > (p.hourSummary == nil ? 20 : 3700) { group += 1 }
            result.append(Entry(id:p.date,value:v,group:group))
        }
        let size = max(1,result.count/200)
        return stride(from:0,to:result.count,by:size).flatMap { i -> [Entry] in
            let block = result[i..<min(i+size,result.count)]
            guard let lo = block.min(by:{$0.value < $1.value}), let hi = block.max(by:{$0.value < $1.value}) else { return [] }
            return lo.id == hi.id ? [lo] : [lo,hi].sorted{$0.id < $1.id}
        }
    }
    var body:some View {
        let series = rows
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:4) {
                Text("History").font(.headline).frame(maxWidth:.infinity,alignment:.leading)
                Menu {
                    Picker("Reading",selection:$key) {
                        Text("Charge (%)").tag(187)
                        Text(celsius ? "Temperature (°C)" : "Temperature (°F)").tag(185)
                        ForEach(StationReading.ports.indices,id:\.self) { i in
                            Text(StationReading.labels[i]+" (W)").tag(StationReading.ports[i])
                        }
                    }
                } label: {
                    HStack(spacing:3) {
                        Text(metricName).font(.subheadline.bold())
                        Image(systemName:"chevron.up.chevron.down").font(.caption2)
                    }.frame(minHeight:44)
                }
                Picker("Range",selection:$duration) {
                    ForEach(spans.indices,id:\.self) { i in Text(names[i]).tag(spans[i]) }
                }.labelsHidden().frame(maxWidth:.infinity,alignment:.trailing)
            }.lineLimit(1).minimumScaleFactor(0.7)
            if let end = points.last?.date, !series.isEmpty {
                let cutoff = BatteryLog.cutoff(end,range:duration)
                HistorySummary(rows:points.filter { $0.date >= cutoff },keys:[String(key)],labels:[""],unit:key == 185 ? (celsius ? "°C" : "°F") : key == 187 ? "%" : "W")
            }
            if key == 185 {
                if let last = series.last {
                    Text(String(format:"%.1f",celsius ? Double(last.value) : Double(last.value)*1.8+32) + (celsius ? " °C" : " °F")).font(.title2.bold()).foregroundStyle(.pink)
                    Chart(series) { e in
                        let n = celsius ? Double(e.value) : Double(e.value)*1.8+32
                        LineMark(x:.value("Time",e.id),y:.value("Temperature",n),series:.value("Session",e.group))
                        PointMark(x:.value("Time",e.id),y:.value("Temperature",n)).symbolSize(6)
                    }.chartXAxis { AxisMarks(values:.automatic(desiredCount:2)) }.chartYScale(domain:.automatic(includesZero:false)).foregroundStyle(.pink).frame(height:compact ? 150 : (split && !short ? 240 : 194))
                } else { Text("No temperature recorded in this range.").foregroundStyle(.secondary) }
            } else if series.isEmpty { EmptyView() }
            else {
                Chart(series) { e in
                    LineMark(x:.value("Time",e.id),y:.value("Reading",e.value),series:.value("Session",e.group))
                    PointMark(x:.value("Time",e.id),y:.value("Reading",e.value)).symbolSize(6)
                }.chartXAxis { AxisMarks(values:.automatic(desiredCount:2)) }.chartYScale(domain:0...(key == 187 ? 100 : max(10,series.map(\.value).max() ?? 0)))
                .foregroundStyle(key == 187 ? lime : Color.cyan).frame(height:compact ? 180 : (split && !short ? 240 : 194))
            }
        }.tint(lime)
    }
}

private extension Trends {
    func temperaturePanel(_ rows:[BatteryPoint],_ selected:BatteryPoint) -> some View {
        let first = plot(rows)
        let second = plot(rows.map { point in
            var copy = point
            copy.batteryC = point.secondC
            return copy
        })
        let dual = redodo || !second.isEmpty
        let end = rows.last?.date ?? selected.date
        let start = min(rows.first?.date ?? end,end.addingTimeInterval(-30))
        let values = (first + second).compactMap { $0.point.temperature(celsius:celsius) }
        let low = values.min() ?? 0, high = values.max() ?? 0
        let margin = max(1,(high-low)*0.1)
        let bounds = floor(low-margin)...ceil(high+margin)
        return VStack(spacing:12) {
            if dual {
                Picker("Temperature charts",selection:$overlay) {
                    Text("Separate").tag(false)
                    Text("Overlay").tag(true)
                }.pickerStyle(.segmented)
            }
            Text(selected.date.formatted(date:.abbreviated,time:.standard))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if dual && overlay {
                HStack {
                    sensorLabel(selected,false)
                    sensorLabel(selected,true)
                }
                sensorChart(first,second,selected,start...end,bounds)
            } else {
                sensorLabel(selected,false)
                sensorChart(first,[],selected,start...end,bounds)
                if dual {
                    Divider()
                    sensorLabel(selected,true)
                    sensorChart([],second,selected,start...end,bounds)
                }
            }
        }
    }

    func sensorLabel(_ selected:BatteryPoint,_ second:Bool) -> some View {
        let title = redodo ? (second ? "BMS" : "Cell") : (second ? "Sensor 2" : "Sensor 1")
        let value = selected.temperature(celsius:celsius,second:second)
        return HStack(spacing:5) {
            Image(systemName:second ? "cpu" : "thermometer.medium")
            Text(title)
            Text(value.map { String(format:"%.1f",$0) + (celsius ? " °C" : " °F") } ?? "—")
        }.font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
         .foregroundStyle(second ? startOrange : Color.cyan).frame(maxWidth:.infinity)
         .accessibilityElement(children:.combine)
    }

    @ChartContentBuilder
    func trace(_ data:[PlotPoint],_ second:Bool,_ selected:BatteryPoint) -> some ChartContent {
        let tint = second ? startOrange : Color.cyan
        let title = redodo ? (second ? "BMS" : "Cell") : (second ? "Sensor 2" : "Sensor 1")
        ForEach(data) { entry in
            if let n = entry.point.temperature(celsius:celsius) {
                LineMark(x:.value("Time",entry.id),y:.value(title,n),series:.value("Sensor",title + String(entry.segment)))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth:second ? 2 : 2.5,dash:second ? [6,4] : []))
                if data.count < 100 {
                    PointMark(x:.value("Time",entry.id),y:.value(title,n)).symbolSize(8).foregroundStyle(tint)
                }
            }
        }
        if !data.isEmpty, let n = selected.temperature(celsius:celsius,second:second) {
            PointMark(x:.value("Time",selected.date),y:.value(title,n))
                .symbolSize(second ? 30 : 68).foregroundStyle(tint)
        }
    }

    @ViewBuilder
    func sensorChart(_ first:[PlotPoint],_ second:[PlotPoint],_ selected:BatteryPoint,
                     _ dates:ClosedRange<Date>,_ bounds:ClosedRange<Double>) -> some View {
        if first.isEmpty && second.isEmpty {
            Text("No readings for this sensor in this range.").font(.caption).foregroundStyle(.secondary)
        } else {
            Chart {
                trace(first,false,selected)
                trace(second,true,selected)
                RuleMark(x:.value("Reading",selected.date)).foregroundStyle(.secondary.opacity(0.5))
            }
            .chartXScale(domain:dates).chartYScale(domain:bounds)
            .chartXAxis { AxisMarks(values:.automatic(desiredCount:3)) }
            .chartYAxis {
                AxisMarks(values:.automatic(desiredCount:4)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let n = value.as(Double.self) {
                            Text(n.formatted(.number.precision(.fractionLength(0...1))) + (celsius ? "°C" : "°F"))
                        }
                    }
                }
            }
            .chartXSelection(value:$cursor)
            .frame(height:first.isEmpty || second.isEmpty ? 135 : 190)
        }
    }
}
