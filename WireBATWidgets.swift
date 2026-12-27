import SwiftUI
import WidgetKit
import AppIntents

struct Snapshot:TimelineEntry {
    let date = Date()
    let packs:[WidgetPack]
    var missing = false
}
struct BatteryChoice: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Battery"
    static var defaultQuery = BatteryQuery()
    let id:String
    let name:String
    var displayRepresentation:DisplayRepresentation {
        DisplayRepresentation(title:"\(name)",subtitle:"\(String(id.suffix(6)))")
    }
}

struct BatteryQuery: EntityQuery {
    func suggestedEntities() async throws -> [BatteryChoice] {
        WidgetData.read().compactMap { pack in
            guard let id = pack.id else { return nil }
            return BatteryChoice(id:id.uuidString,name:pack.name)
        }
    }
    func entities(for identifiers:[String]) async throws -> [BatteryChoice] {
        let all = try await suggestedEntities()
        return identifiers.map { id in
            all.first { $0.id == id } ?? BatteryChoice(id:id,name:"Unavailable battery")
        }
    }
}

struct ChooseBattery: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Battery"
    @Parameter(title:"Battery") var battery:BatteryChoice?
}

struct Provider: AppIntentTimelineProvider {
    #if os(watchOS)
    func recommendations() -> [AppIntentRecommendation<ChooseBattery>] {
        let choices = WidgetData.read().compactMap { pack -> AppIntentRecommendation<ChooseBattery>? in
            guard let id = pack.id else { return nil }
            let choice = ChooseBattery()
            choice.battery = BatteryChoice(id:id.uuidString,name:pack.name)
            return AppIntentRecommendation(intent:choice,description:pack.name)
        }
        return [AppIntentRecommendation(intent:ChooseBattery(),description:"Follow iPhone")] + choices
    }
    #endif
    func placeholder(in context:Context) -> Snapshot {
        Snapshot(packs:[WidgetPack(name:"Truck battery",date:Date(),percent:84,volts:13.21,watts:-18,cell:43,board:45,celsius:false,station:false,redodo:true)])
    }
    func snapshot(for configuration:ChooseBattery,in context:Context) async -> Snapshot {
        let packs = WidgetData.selected(WidgetData.read(),id:configuration.battery?.id)
        if packs.isEmpty && context.isPreview && configuration.battery == nil { return placeholder(in:context) }
        return Snapshot(packs:packs,missing:configuration.battery != nil && packs.isEmpty)
    }
    func timeline(for configuration:ChooseBattery,in context:Context) async -> Timeline<Snapshot> {
        let entry = await snapshot(for:configuration,in:context)
        return Timeline(entries:[entry],policy:.after(Date().addingTimeInterval(900)))
    }
}

struct StatusWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let entry:Snapshot
    let lime = Color(red:0.19,green:0.93,blue:0.33)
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
            Text(value).contentTransition(.numericText()).font(.subheadline.bold()).foregroundStyle(color)
        }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth:.infinity)
    }
    func summary(_ pack:WidgetPack) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Label(pack.name,systemImage:"battery.100percent.bolt").font(.subheadline.bold()).lineLimit(1)
            Text(pack.charge).contentTransition(.numericText()).font(.system(size:38,weight:.bold,design:.rounded)).foregroundStyle(lime)
                .frame(maxWidth:.infinity,alignment:pack.redodo ? .center : .leading)
            if let percent = pack.percent { ProgressView(value:Double(percent),total:100).tint(lime) }
            #if os(iOS)
            if family == .systemSmall {
                Text(pack.station ? pack.power : pack.voltage).font(.caption.bold())
            }
            #endif
            #if os(iOS)
            if pack.redodo && family != .systemSmall {
                HStack {
                    metric("Input",pack.flow(true),lime)
                    metric("Output",pack.flow(false),.cyan)
                }
            } else { age(pack) }
            #else
            age(pack)
            #endif
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    #if os(iOS)
    func shortcut(_ id:UUID,_ key:String,_ icon:String,_ color:Color) -> some View {
        Link(destination:URL(string:"wirebat://controls/\(id.uuidString)/\(key)")!) {
            VStack(spacing:2) {
                Image(systemName:icon).font(.system(size:14)).foregroundStyle(color)
                Text(key == "Emergency" ? "Emergency\nDischarge" : key)
                    .font(.system(size:10,weight:.semibold)).lineLimit(key == "Emergency" ? 2 : 1)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.65).padding(.horizontal,5)
            }.frame(maxWidth:.infinity,minHeight:48).background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:10))
        }
    }
    #endif
    @ViewBuilder func details(_ pack:WidgetPack) -> some View {
        #if os(iOS)
        if pack.redodo, let id = pack.id {
            VStack(spacing:5) {
                HStack(spacing:5) {
                    shortcut(id,"Wake","sunrise.fill",.blue)
                    shortcut(id,"Reserve","battery.25percent",.orange)
                }
                HStack(spacing:5) {
                    shortcut(id,"Discharge","bolt.horizontal.fill",lime)
                    shortcut(id,"Emergency","bolt.shield.fill",.red)
                }
                age(pack).minimumScaleFactor(0.75).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity)
        } else if pack.station {
            VStack(spacing:10) {
                HStack {
                    metric("Input",pack.flow(true),lime)
                    metric("Output",pack.flow(false),.cyan)
                }
                HStack {
                    metric(pack.charging == true ? "To full" : "Runtime",pack.duration ?? "—",.primary)
                    metric("Temp",pack.temperature(pack.cell),.orange)
                }
            }.frame(maxWidth:.infinity)
        } else { sensors(pack) }
        #else
        sensors(pack)
        #endif
    }
    func sensors(_ pack:WidgetPack) -> some View {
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
                    } currentValueLabel: { Text(pack.charge).minimumScaleFactor(0.65).lineLimit(1) }.gaugeStyle(.accessoryCircular)
                    .accessibilityLabel(pack.name).accessibilityValue(pack.charge)
                case .accessoryInline:
                    Text("\(pack.name) · \(pack.charge) · \(pack.station ? pack.power : pack.voltage)")
                case .accessoryRectangular:
                    VStack(alignment:.leading) {
                        Text(pack.name).font(.headline).lineLimit(1)
                        Text(pack.charge + " · " + (pack.station ? pack.power : pack.voltage)).bold()
                        age(pack)
                    }
                #if os(watchOS)
                case .accessoryCorner:
                    Text(pack.charge).widgetLabel { Text(pack.name) }
                default: summary(pack)
                #else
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
                #endif
                }
            } else if family == .accessoryCircular {
                Image(systemName:"battery.0percent").accessibilityLabel(entry.missing ? "Choose another battery" : "Open WireBAT")
            } else { Label(entry.missing ? "Choose another battery" : "Open WireBAT",systemImage:"battery.100percent.bolt").font(.caption.bold()).minimumScaleFactor(0.6) }
        }.monospacedDigit().privacySensitive()
        .containerBackground(for:.widget) { Color(red:0.055,green:0.075,blue:0.065) }
        .environment(\.colorScheme,.dark)
    }
}

struct WireBATWidgets:Widget {
    var body:some WidgetConfiguration {
        AppIntentConfiguration(kind:WidgetData.kind,intent:ChooseBattery.self,provider:Provider()) { StatusWidgetView(entry:$0) }
            .configurationDisplayName("WireBAT")
            .description("Choose a battery or leave it blank to follow the iPhone selection.")
            #if os(watchOS)
            .supportedFamilies([.accessoryCircular,.accessoryRectangular,.accessoryInline,.accessoryCorner])
            #else
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline])
            #endif
    }
}

@main struct WireBATBundle: WidgetBundle {
    var body: some Widget {
        WireBATWidgets()
        #if os(iOS)
        DialWidget()
        TilesWidget()
        #endif
    }
}

#if os(iOS)
enum Stat: String, AppEnum {
    case charge, input, output, power, volts, temperature, board, duration
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Statistic"
    static var caseDisplayRepresentations: [Stat:DisplayRepresentation] = [
        .charge:"Charge", .input:"Input", .output:"Output", .power:"Net power",
        .volts:"Voltage", .temperature:"Temperature", .board:"BMS temperature", .duration:"Anker time remaining"
    ]
    func reading(_ p:WidgetPack) -> (String,String,Color) {
        switch self {
        case .charge: return ("Charge",p.charge,.green)
        case .input: return ("Input",p.flow(true),.green)
        case .output: return ("Output",p.flow(false),.cyan)
        case .power: return ("Net power",p.power,.mint)
        case .volts: return ("Voltage",p.voltage,.cyan)
        case .temperature: return ("Temp",p.temperature(p.cell),.orange)
        case .board: return ("BMS",p.temperature(p.board),.orange)
        case .duration: return (p.charging == true ? "To full" : "Runtime",p.duration ?? "—",.mint)
        }
    }
}

struct MetricChoices: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Battery and statistics"
    @Parameter(title:"Battery") var battery:BatteryChoice?
    @Parameter(title:"Top left",default:Stat.input) var first:Stat
    @Parameter(title:"Top right",default:Stat.output) var second:Stat
    @Parameter(title:"Bottom left",default:Stat.charge) var third:Stat
    @Parameter(title:"Bottom right",default:Stat.temperature) var fourth:Stat
}
struct MetricEntry:TimelineEntry {
    let date = Date()
    let pack:WidgetPack?
    let stats:[Stat]
}
struct MetricProvider:AppIntentTimelineProvider {
    func placeholder(in context:Context) -> MetricEntry {
        MetricEntry(pack:Provider().placeholder(in:context).packs.first,stats:[.input,.output,.charge,.temperature])
    }
    func snapshot(for configuration:MetricChoices,in context:Context) async -> MetricEntry {
        let pack = WidgetData.selected(WidgetData.read(),id:configuration.battery?.id).first
        if pack == nil && context.isPreview && configuration.battery == nil { return placeholder(in:context) }
        return MetricEntry(pack:pack,stats:[configuration.first,configuration.second,configuration.third,configuration.fourth])
    }
    func timeline(for configuration:MetricChoices,in context:Context) async -> Timeline<MetricEntry> {
        Timeline(entries:[await snapshot(for:configuration,in:context)],policy:.after(Date().addingTimeInterval(900)))
    }
}

struct DialWidget: Widget {
    var body:some WidgetConfiguration { metricConfiguration(ring:true) }
}
struct TilesWidget: Widget {
    var body:some WidgetConfiguration { metricConfiguration(ring:false) }
}
private func metricConfiguration(ring:Bool) -> some WidgetConfiguration {
        AppIntentConfiguration(kind:ring ? "WireBATDial" : "WireBATTiles",intent:MetricChoices.self,provider:MetricProvider()) { entry in
            Group {
                if let p = entry.pack {
                    HStack(spacing:12) {
                        if ring {
                            ZStack {
                                Circle().stroke(.gray.opacity(0.25),lineWidth:8)
                                Circle().trim(from:0,to:CGFloat(min(100,max(0,p.percent ?? 0)))/100)
                                    .stroke(Color(red:0.19,green:0.93,blue:0.33),style:StrokeStyle(lineWidth:8,lineCap:.round))
                                    .rotationEffect(.degrees(-90))
                                Text(p.charge).contentTransition(.numericText()).font(.title2.bold())
                            }.animation(.easeInOut(duration:0.65),value:p.percent).aspectRatio(1,contentMode:.fit).padding(5)
                        }
                        VStack(spacing:4) {
                            Text(p.name).font(.caption.bold())
                            ForEach(0..<2,id:\.self) { row in
                                HStack(spacing:4) {
                                    ForEach(0..<2,id:\.self) { col in
                                        let reading = entry.stats[row*2+col].reading(p)
                                        VStack(spacing:1) {
                                            Text(reading.0).font(.caption2).foregroundStyle(.secondary)
                                            Text(reading.1).contentTransition(.numericText()).font(.subheadline.bold()).foregroundStyle(reading.2)
                                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                                            .background(reading.2.opacity(0.11),in:RoundedRectangle(cornerRadius:9))
                                    }
                                }
                            }
                            if let date = p.date { Text(date,style:.relative).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:.infinity,alignment:.center) }
                        }.frame(maxWidth:.infinity)
                    }.lineLimit(1).minimumScaleFactor(0.6).monospacedDigit()
                } else { Text("Choose a saved battery").font(.caption) }
            }.privacySensitive().containerBackground(for:.widget) { Color(red:0.055,green:0.075,blue:0.065) }
             .environment(\.colorScheme,.dark)
        }.configurationDisplayName(ring ? "Charge Dial" : "Battery Tiles")
         .description("Choose a battery and four statistics. Unsupported readings show a dash.")
         .supportedFamilies(ring ? [.systemMedium] : [.systemSmall,.systemMedium])
}
#endif
