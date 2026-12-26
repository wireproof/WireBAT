import SwiftUI
import WatchConnectivity

let startOrange = Color(red: 1, green: 0.68, blue: 0.25)
let lime = Color(red: 0.63, green: 0.94, blue: 0.24)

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
    var receive: ((String)->Void)?
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if state == .activated { sessionReachabilityDidChange(session) }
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
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func publish(_ values: [String:Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(values, replyHandler:nil, errorHandler:nil)
    }
    #else
    func send(_ action: String) {
        guard reachable else { return }
        WCSession.default.sendMessage(["action":action], replyHandler:nil) { _ in
            DispatchQueue.main.async { self.data["status"] = "Open WireBAT on iPhone" }
        }
    }
    #endif
}
