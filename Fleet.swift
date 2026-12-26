import SwiftUI
import CoreBluetooth

// One system central, one independent peripheral delegate per pack.
final class Fleet: NSObject, ObservableObject, CBCentralManagerDelegate {
    let watch = BatteryLink()
    private(set) var central: CBCentralManager!
    @Published var page = "add"
    @Published var records = (try? JSONDecoder().decode([BatteryRecord].self, from: UserDefaults.standard.data(forKey:"packs") ?? Data())) ?? [] {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(records),forKey:"packs")
            scanner?.objectWillChange.send()
        }
    }
    private(set) var sessions: [UUID:Radio] = [:]
    @Published private(set) var scanner: Radio!
    private var selected:Radio? { UUID(uuidString:page).flatMap { sessions[$0] } }
    private var all:[Radio] { Array(sessions.values) + [scanner] }

    override init() {
        super.init()
        central = CBCentralManager(delegate:self,queue:.main)
        scanner = Radio(self,item:nil)
        for item in records { sessions[item.id] = Radio(self,item:item) }
        let last = UserDefaults.standard.string(forKey:"selectedPack") ?? UserDefaults.standard.string(forKey:"lastID")
        page = (records.first { $0.id.uuidString == last } ?? records.first)?.id.uuidString ?? "add"
        watch.receive = { [weak self] action in
            guard let self else { return }
            if action == "refresh" { self.selected?.request() }
            if action == "connect" {
                self.selected?.manuallyDisconnected = false
                self.selectPage()
            }
            (self.selected ?? self.scanner!).syncWatch()
        }
        watch.start()
    }
    func selectPage() {
        guard let session = selected, let item = records.first(where: { $0.id.uuidString == page }) else {
            scanner.syncWatch()
            return
        }
        if scanner.scanning { scanner.cancelScan() }
        UserDefaults.standard.set(page, forKey:"selectedPack")
        if session.active == nil && session.ready && !session.manuallyDisconnected {
            session.reconnect(item)
        }
        session.syncWatch()
    }
    func adopt(_ session:Radio, item:BatteryRecord) {
        guard session === scanner, sessions[item.id] == nil else { return }
        let show = page == "add"
        sessions[item.id] = session
        scanner = Radio(self,item:nil)
        records.append(item)
        if show { page = item.id.uuidString }
    }
    func forget(_ item:BatteryRecord) {
        guard let session = sessions[item.id] else { return }
        session.disconnect()
        session.clearSaved(item)
        sessions[item.id] = nil
        records.removeAll { $0.id == item.id }
        if page == item.id.uuidString { page = "add" }
    }
    func pollIfDue() { for s in all { s.pollIfDue() } }
    func protectPendingRead() { for s in all { s.protectPendingRead() } }
    func centralManagerDidUpdateState(_ manager:CBCentralManager) {
        for s in all { s.centralManagerDidUpdateState(manager) }
        if manager.state == .poweredOn {
            selectPage()
            for s in sessions.values where s.resumeID != nil {
                if let item = records.first(where:{ $0.id == s.resumeID }) { s.reconnect(item) }
            }
        }
    }
    func centralManager(_ manager:CBCentralManager,didDiscover p:CBPeripheral,advertisementData:[String:Any],rssi RSSI:NSNumber) {
        scanner.centralManager(manager,didDiscover:p,advertisementData:advertisementData,rssi:RSSI)
    }
    private func owner(_ p:CBPeripheral) -> Radio? {
        let session = sessions[p.identifier] ?? scanner!
        return session.active === p ? session : nil
    }
    func centralManager(_ manager:CBCentralManager,didConnect p:CBPeripheral) {
        guard let s = owner(p) else { manager.cancelPeripheralConnection(p); return }
        s.centralManager(manager,didConnect:p)
    }
    func centralManager(_ manager:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?) {
        owner(p)?.centralManager(manager,didDisconnectPeripheral:p,error:error)
    }
    func centralManager(_ manager:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?) {
        owner(p)?.centralManager(manager,didFailToConnect:p,error:error)
    }
}
