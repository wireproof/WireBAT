import SwiftUI
import WidgetKit

struct Snapshot:TimelineEntry {
    let date = Date()
    let packs:[WidgetPack]
}
struct Provider:TimelineProvider {
    func placeholder(in context:Context) -> Snapshot {
        Snapshot(packs:[WidgetPack(name:"Truck battery",date:Date(),percent:84,volts:13.21,watts:-18,cell:43,board:45,celsius:false,station:false,redodo:true)])
    }
    func getSnapshot(in context:Context,completion:@escaping(Snapshot)->Void) {
        let items = WidgetData.read()
        completion(items.isEmpty && context.isPreview ? placeholder(in:context) : Snapshot(packs:items))
    }
    func getTimeline(in context:Context,completion:@escaping(Timeline<Snapshot>)->Void) {
        completion(Timeline(entries:[Snapshot(packs:WidgetData.read())],policy:.after(Date().addingTimeInterval(900))))
    }
}

struct StatusWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let entry:Snapshot
    let lime = Color(red:0.63,green:0.94,blue:0.24)
    func age(_ pack:WidgetPack) -> some View {
        HStack(spacing:4) {
            Image(systemName:"clock")
            if let stamp = pack.date {
                Text(stamp,style:.relative)
            } else { Text("No reading") }
        }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    }
    func metric(_ name:String,_ value:String,_ color:Color) -> some View {
        VStack(spacing:3) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold()).foregroundStyle(color)
        }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth:.infinity)
    }
    func summary(_ pack:WidgetPack) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Label(pack.name,systemImage:"battery.100percent.bolt").font(.subheadline.bold()).lineLimit(1)
            Text(pack.charge).font(.system(size:38,weight:.bold,design:.rounded)).foregroundStyle(lime)
            if let percent = pack.percent { ProgressView(value:Double(percent),total:100).tint(lime) }
            if family == .systemSmall {
                Text(pack.station ? pack.power : pack.voltage).font(.caption.bold())
            }
            age(pack)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func details(_ pack:WidgetPack) -> some View {
        VStack(spacing:10) {
            HStack {
                if !pack.station { metric("Voltage",pack.voltage,.primary) }
                metric(pack.station ? "Net power" : "Power",pack.power,.primary)
            }
            HStack {
                metric(pack.redodo ? "Cell" : pack.station ? "Temp" : "Sensor 1",pack.temperature(pack.cell),.cyan)
                if pack.redodo || pack.board != nil {
                    metric(pack.redodo ? "BMS" : "Sensor 2",pack.temperature(pack.board),.orange)
                }
            }
        }
    }
    @ViewBuilder var body:some View {
        Group {
            if let pack = entry.packs.first {
                switch family {
                case .accessoryCircular:
                    Gauge(value:Double(pack.percent ?? 0),in:0...100) {
                        Image(systemName:"battery.100percent.bolt")
                    } currentValueLabel: { Text(pack.charge) }.gaugeStyle(.accessoryCircular)
                case .accessoryInline:
                    Text("WireBAT · \(pack.charge) · \(pack.station ? pack.power : pack.voltage)")
                case .accessoryRectangular:
                    VStack(alignment:.leading) {
                        Text(pack.name).font(.headline).lineLimit(1)
                        Text(pack.charge + " · " + (pack.station ? pack.power : pack.voltage)).bold()
                        age(pack)
                    }
                case .systemSmall: summary(pack)
                default:
                    VStack(spacing:12) {
                        HStack(spacing:12) {
                            summary(pack)
                            Divider().frame(height:90)
                            details(pack)
                        }
                        if family == .systemLarge {
                            Divider()
                            if entry.packs.count == 1 {
                                Text("Latest saved reading").font(.caption).foregroundStyle(.secondary)
                                if let d = pack.date { Text(d,format:.dateTime.month().day().hour().minute()).bold() }
                                Spacer(minLength:0)
                            } else {
                                ForEach(Array(entry.packs.indices.dropFirst().prefix(3)),id:\.self) { i in
                                    let other = entry.packs[i]
                                    HStack {
                                        VStack(alignment:.leading) {
                                            Text(other.name).font(.subheadline.bold()).lineLimit(1)
                                            age(other)
                                        }
                                        Spacer()
                                        Text(other.station ? other.power : other.voltage).font(.caption)
                                        Text(other.charge).bold().foregroundStyle(lime)
                                    }
                                }
                                Spacer(minLength:0)
                            }
                        }
                    }
                }
            } else { Label("Open WireBAT",systemImage:"battery.100percent.bolt").font(.caption.bold()).minimumScaleFactor(0.6) }
        }.monospacedDigit().privacySensitive()
        .containerBackground(for:.widget) { Color(red:0.055,green:0.075,blue:0.065) }
        .environment(\.colorScheme,.dark)
    }
}

@main struct WireBATWidgets:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:WidgetData.kind,provider:Provider()) { StatusWidgetView(entry:$0) }
            .configurationDisplayName("WireBAT")
            .description("Last saved charge for the selected battery. Large shows up to four packs.")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
