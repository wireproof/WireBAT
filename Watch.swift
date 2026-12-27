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
        let ready = link.reachable && flag("ready")
        let station = flag("station")
        ScrollView {
            VStack(spacing:10) {
                HStack(spacing:8) {
                    Image(systemName:station ? "poweroutlet.type.b" : "battery.100percent.bolt")
                        .font(.system(size:12,weight:.bold)).foregroundStyle(.white)
                        .frame(width:24,height:24)
                        .background(ready ? Color.green.opacity(0.6) : Color.gray.opacity(0.45),
                                    in:RoundedRectangle(cornerRadius:6))
                        .frame(maxWidth:.infinity)
                        .accessibilityLabel(station ? "Power station" : "Battery")
                    Color.clear.frame(maxWidth:.infinity)
                }.frame(height:24)
                .overlay {
                    SignalLamp(ready:ready,connecting:link.reachable && flag("connecting"),
                               pulse:link.data["pulse"] as? Date ?? .distantPast,failed:flag("failed"))
                }
                Text(text("name")).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6)
                LazyVGrid(columns:[GridItem(.flexible(),spacing:8), GridItem(.flexible())], spacing:7) {
                    tile("Charge","charge",lime)
                    tile(station ? "Input" : "Voltage","voltage",.cyan)
                    tile(station ? "Output" : "Current","current",startOrange)
                    if station { tile("Power","power",.mint) }
                    else { tile("Cycles","cycles",.mint) }
                }
                Button {
                    link.send(ready ? "refresh" : "connect")
                } label: {
                    Label(ready ? "Refresh" : "Connect",systemImage:ready ? "arrow.clockwise" : "antenna.radiowaves.left.and.right")
                        .font(.system(size:13,weight:.bold)).foregroundStyle(.black)
                        .padding(.horizontal,14).padding(.vertical,8)
                        .background(lime,in:Capsule())
                }.buttonStyle(.plain).disabled(!link.reachable || flag("busy") || flag("connecting"))
                Text(link.reachable ? text("status") : "Open WireBAT on iPhone").font(.caption2)
                if let date = link.data["date"] as? Date {
                    Text(date.formatted(date:.numeric,time:.shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,3).padding(.top,16)
        }.ignoresSafeArea(.container,edges:.top)
    }
    func tile(_ title:String,_ key:String,_ color:Color) -> some View {
        VStack(spacing:4) {
            Text(text(key)).font(.system(size:18,weight:.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
            Text(title).font(.system(size:11,weight:.semibold))
        }.frame(maxWidth:.infinity,minHeight:42).padding(5)
            .background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:11))
    }
}
