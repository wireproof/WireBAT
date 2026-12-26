import SwiftUI
import Charts

private enum Metric: String, CaseIterable {
    case charge = "Charge", volts = "Volts", amps = "Amps", watts = "Watts"
    var tint: Color {
        switch self { case .charge: lime; case .volts: .cyan; case .amps: startOrange; case .watts: .purple }
    }
    func value(_ p: BatteryPoint) -> Double {
        switch self { case .charge: Double(p.percent); case .volts: p.volts; case .amps: p.amps; case .watts: p.watts }
    }
    func label(_ p: BatteryPoint) -> String {
        switch self {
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

struct Trends: View {
    let seriesCount: Int
    let ampLimit: Double
    let points: [BatteryPoint]
    let saveError: Bool
    @State private var metric = Metric.charge
    @State private var duration = 900
    @State private var cursor: Date?
    private func plot(_ rows: [BatteryPoint]) -> [PlotPoint] {
        var segment = 0
        var data = [PlotPoint]()
        for p in rows {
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
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("History",systemImage:"chart.xyaxis.line").font(.headline)
                Spacer()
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
                }.labelsHidden()
            }
            Picker("Reading",selection:$metric) {
                ForEach(Metric.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if saveError { Text("History storage unavailable. Readings may be missing.").font(.caption).foregroundStyle(startOrange) }
            if let latest = points.last {
                let cutoff = BatteryLog.cutoff(latest.date,range:duration)
                let rows = points.filter { $0.date >= cutoff }
                let selected = cursor.flatMap { t in rows.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) } } ?? latest
                HStack(alignment:.firstTextBaseline) {
                    Text(metric.label(selected)).font(.title2.bold()).foregroundStyle(metric.tint)
                    Spacer()
                    Text(selected.date.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                graph(rows,selected)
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
                if rows.count == 1 {
                    Text("The line begins with the next reading.").font(.caption).foregroundStyle(.secondary)
                }
                let totals = BatteryPoint.charging(rows)
                Divider()
                Text("Charging · observed intervals").font(.caption.bold()).foregroundStyle(.secondary)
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
                Text("Range ends at the last reading. Positive is charging. Negative is discharging. Gaps over 15 seconds are excluded.").font(.caption2).foregroundStyle(.secondary)
            } else { Text("Waiting for a battery reading").foregroundStyle(.secondary) }
        }.onChange(of:duration) { _,_ in cursor = nil }
    }
    private func peakValue(_ p:BatteryPoint) -> Double {
        guard let h = p.hourSummary else { return abs(metric.value(p)) }
        return metric == .amps ? h.peakAmps : h.peakWatts
    }
    private func scaleLimit(_ rows:[BatteryPoint]) -> Double {
        metric == .watts ? BatteryPoint.wattScale(rows,amps:ampLimit,series:seriesCount) : ampLimit
    }
    private func graph(_ rows:[BatteryPoint], _ selected:BatteryPoint) -> some View {
        let values = rows.map(metric.value)
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        let pad = max(metric == .charge ? 1 : 0.1,(hi-lo)*0.1)
        let magnitude = metric == .amps || metric == .watts
        let limit = scaleLimit(rows)
        let unit = metric == .amps ? " A" : " W"
        let voltage = LiFeScale.bounds(series:seriesCount,low:lo,high:hi)
        let lower = magnitude ? -limit : metric == .charge ? 0.0 : (voltage?.lowerBound ?? lo-pad)
        let upper = metric == .charge ? 100.0 : (magnitude ? limit : (voltage?.upperBound ?? hi+pad))
        let end = rows.last!.date
        let start = min(rows.first!.date,end.addingTimeInterval(-30))
        let data = plot(rows)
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
            RuleMark(x:.value("Reading",selected.date)).foregroundStyle(.secondary.opacity(0.5))
            PointMark(x:.value("Time",selected.date),y:.value(metric.rawValue,max(lower,min(upper,metric.value(selected))))).foregroundStyle(metric.tint).symbolSize(42)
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
         .chartXSelection(value:$cursor).frame(height:160)
    }
}
