import SwiftUI
import WatchConnectivity
import WidgetKit

let startOrange = Color(red: 1, green: 0.68, blue: 0.25)
let lime = Color(red:0.19,green:0.93,blue:0.33)

struct SignalLamp: View {
    let ready: Bool
    let connecting: Bool
    let pulse: Date
    let failed: Bool
    @State private var flash: Color?
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.65)) { context in
            let blink = reduced || Int(context.date.timeIntervalSinceReferenceDate / 0.65) % 2 == 0
            let muted = Color(red: 0.62, green: 0.68, blue: 0.64)
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(flash ?? (ready || (connecting && blink) ? lime : muted))
        }.task(id: pulse) {
            flash = nil
            guard abs(pulse.timeIntervalSinceNow) < 1 else { return }
            for phase in 0..<6 {
                flash = reduced || phase % 2 == 0 ? (failed ? .red : .blue) : .gray
                do { try await Task.sleep(nanoseconds: 166_666_667) } catch { return }
            }
            flash = nil
        }.accessibilityLabel(ready ? "Connected" : connecting ? "Connecting" : "Disconnected")
    }
}

final class BatteryLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published var data: [String:Any] = [:]
    @Published var reachable = false
    var control: ((String,String,Date)->String)?
    var receive: ((String)->Void)?
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        #if os(watchOS)
        self.session(session,didReceiveApplicationContext:session.receivedApplicationContext)
        #else
        DispatchQueue.main.async { self.sendPacks(WidgetData.read()) }
        #endif
        sessionReachabilityDidChange(session)
    }
    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.reachable = session.isReachable
            #if os(watchOS)
            if self.reachable { self.send("sync") }
            else { self.data["ready"] = false }
            #else
            if self.reachable { self.receive?("sync") }
            #endif
        }
    }
    func session(_ session: WCSession, didReceiveMessage message: [String:Any]) {
        DispatchQueue.main.async {
            #if os(watchOS)
            self.data = message
            #else
            if let request = message["action"] as? String { self.receive?(request) }
            #endif
        }
    }
    #if os(iOS)
    func session(_ session:WCSession,didReceiveMessage message:[String:Any],replyHandler:@escaping ([String:Any])->Void) {
        DispatchQueue.main.async {
            guard let id = message["id"] as? String, let op = message["op"] as? String,
                  let time = message["time"] as? Date else { replyHandler(["result":"Invalid request"]); return }
            replyHandler(["result":self.control?(id,op,time) ?? "Unavailable"])
        }
    }
    func sendPacks(_ packs:[WidgetPack]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isWatchAppInstalled,
              let encoded = try? JSONEncoder().encode(packs) else { return }
        try? WCSession.default.updateApplicationContext(["packs":encoded])
    }
    func sessionWatchStateDidChange(_ session:WCSession) {
        DispatchQueue.main.async { self.sendPacks(WidgetData.read()) }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func publish(_ values: [String:Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(values, replyHandler:nil, errorHandler:nil)
    }
    #else
    func session(_ session:WCSession,didReceiveApplicationContext context:[String:Any]) {
        guard let bytes = context["packs"] as? Data,
              let packs = try? JSONDecoder().decode([WidgetPack].self,from:bytes),
              WidgetData.save(packs) else { return }
        WidgetCenter.shared.invalidateConfigurationRecommendations()
        WidgetCenter.shared.reloadTimelines(ofKind:WidgetData.kind)
    }
    func command(_ id:String,_ op:String,completion:@escaping (String)->Void) {
        guard reachable else { completion("Open WireBAT on iPhone"); return }
        WCSession.default.sendMessage(["id":id,"op":op,"time":Date()],replyHandler:{ response in
            DispatchQueue.main.async { completion(response["result"] as? String ?? "Unconfirmed") }
        },errorHandler:{ _ in DispatchQueue.main.async { completion("Unconfirmed · Check iPhone") } })
    }
    func send(_ action: String) {
        guard reachable else { return }
        WCSession.default.sendMessage(["action":action], replyHandler:nil) { _ in
            DispatchQueue.main.async { self.data["status"] = "Open WireBAT on iPhone" }
        }
    }
    #endif
}
