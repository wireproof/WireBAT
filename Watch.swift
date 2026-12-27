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
    @Environment(\.scenePhase) private var phase
    @State private var prompt: Review?
    @State private var feedback = ""
    @State private var sending = false
    private struct Review: Identifiable {
        let id = UUID()
        let title, op, pack: String
        let expiry = Date().addingTimeInterval(10)
    }
    var ready: Bool { link.reachable && flag("ready") }
    private var chargeTint: Color {
        guard let percent = Int(text("charge").dropLast()) else { return .gray }
        return percent <= 20 ? .red : percent < 40 ? .yellow : .green
    }
    var station: Bool { flag("station") }
    var body: some View {
        TabView {
            readings
            if flag("redodo") { controls }
        }.tabViewStyle(.page(indexDisplayMode:flag("redodo") ? .automatic : .never))
        .onChange(of:text("packID")) { _,_ in prompt = nil; feedback = "" }
        .onChange(of:phase) { _,value in if value != .active { prompt = nil } }
        .alert(item:$prompt) { review in
            Alert(title:Text(review.title),message:Text("Engine off. Disconnect loads and chargers."),
                  primaryButton:.destructive(Text("Confirm")) {
                    guard ready, phase == .active, review.pack == text("packID"), review.expiry > Date() else {
                        feedback = "Review expired"; return
                    }
                    submit(review.op)
                  },secondaryButton:.cancel())
        }
    }
    private func submit(_ op:String) {
        let id = text("packID")
        sending = true
        feedback = op == "arm" ? "Checking…" : "Sending…"
        link.command(id,op) { result in
            sending = false
            guard id == text("packID"), phase == .active else { return }
            if op == "arm", UUID(uuidString:result) != nil {
                feedback = ""
                prompt = Review(title:"Restore output?",op:result,pack:id)
            } else { feedback = result }
        }
    }
    private func action(_ name:String,_ key:String,_ icon:String,_ color:Color) -> some View {
        let emergency = key == "emergency"
        let state = link.data[key] as? Bool
        return Button {
            if emergency { submit("arm") }
            else if let state {
                prompt = Review(title:name + (state ? " off?" : " on?"),op:key + (state ? "Off" : "On"),pack:text("packID"))
            }
        } label: {
            VStack(spacing:2) {
                Image(systemName:icon).foregroundStyle(color)
                Text(name).font(.system(size:11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if !emergency { Text(state.map { $0 ? "ON" : "OFF" } ?? "—").font(.system(size:10)).foregroundStyle(color) }
            }.frame(maxWidth:.infinity,minHeight:52).background(color.opacity(0.14),in:RoundedRectangle(cornerRadius:11))
        }.buttonStyle(.plain).disabled(!ready || sending || (emergency ? state != true : state == nil))
    }
    private var controls: some View {
        ScrollView {
            VStack(spacing:7) {
                Text(text("name")).font(.caption.bold()).lineLimit(1)
                ZStack {
                    VStack(spacing:7) {
                        HStack(spacing:8) {
                            action("Discharge","discharge","bolt.horizontal.fill",lime)
                            action("Power Reserve","reserve","battery.25percent",startOrange)
                        }
                        action("Emergency Discharge","emergency","bolt.shield.fill",.red)
                    }.opacity(ready ? 1 : 0.4)
                    if !ready {
                        Button("Connect") { link.send("connect") }.tint(lime).foregroundStyle(.black)
                            .fixedSize().disabled(!link.reachable || flag("connecting"))
                    }
                }
                Text(link.reachable ? feedback : "Open WireBAT on iPhone").font(.caption2)
            }.padding(.horizontal,3)
        }.onDisappear { prompt = nil }
    }
    private var readings: some View {
        ScrollView {
            VStack(spacing:5) {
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
                    if station || flag("redodo") {
                        tile("Input","in",lime)
                        tile("Output","out",.cyan)
                        tile("Charge","charge",chargeTint)
                        tile(station ? "Net power" : "Voltage",station ? "power" : "voltage",startOrange)
                    } else {
                        tile("Voltage","voltage",.cyan)
                        tile("Current","current",startOrange)
                        tile("Charge","charge",chargeTint)
                        tile("Cycles","cycles",.mint)
                    }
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
            }.padding(.horizontal,3)
        }
    }
    func tile(_ title:String,_ key:String,_ color:Color) -> some View {
        VStack(spacing:4) {
            Text(text(key)).font(.system(size:18,weight:.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
            Text(title).font(.system(size:11,weight:.semibold))
        }.frame(maxWidth:.infinity,minHeight:34).padding(5)
            .background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:11))
    }
}
