import SwiftUI

@main struct WireBATWatch: App {
    @StateObject private var link = BatteryLink()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            WatchPanel(link: link).onAppear { link.start() }
                .onChange(of: phase) { _, state in if state == .active { link.send("sync") } }
        }
    }
}

struct WatchPanel: View {
    @ObservedObject var link: BatteryLink
    func text(_ key: String) -> String { link.data[key] as? String ?? "—" }
    func flag(_ key: String) -> Bool { link.data[key] as? Bool == true }
    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                SignalLamp(ready: link.reachable && flag("ready"), connecting: link.reachable && flag("connecting"),
                           pulse: link.data["pulse"] as? Date ?? .distantPast, failed: flag("failed"))
                Text(text("name")).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6)
                LazyVGrid(columns:[GridItem(.flexible(),spacing:8), GridItem(.flexible())], spacing:7) {
                    tile("Charge","charge",lime)
                    tile("Voltage","voltage",.cyan)
                    tile("Current","current",startOrange)
                    tile("Cycles","cycles",lime)
                }
                Button(flag("ready") ? "Refresh" : "Connect") {
                    link.send(flag("ready") ? "refresh" : "connect")
                }.font(.system(size:13,weight:.bold)).tint(lime).foregroundStyle(.black)
                 .buttonStyle(.borderedProminent).disabled(!link.reachable || flag("busy") || flag("connecting"))
                Text(link.reachable ? text("status") : "Open WireBAT on iPhone").font(.caption2)
                if let date = link.data["date"] as? Date {
                    Text(date.formatted(date:.numeric,time:.shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,3)
        }
    }
    func tile(_ title:String,_ key:String,_ color:Color) -> some View {
        VStack(spacing:4) {
            Text(text(key)).font(.system(size:18,weight:.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
            Text(title).font(.system(size:11,weight:.semibold))
        }.frame(maxWidth:.infinity,minHeight:42).padding(5)
            .background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:11))
    }
}
