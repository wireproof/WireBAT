import WidgetKit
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
            publishWidgets(force:true)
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
        watch.control = { [weak self] id,op,time in
            guard let self, self.page == id, let radio = self.selected, let uuid = UUID(uuidString:id),
                  (-1...5).contains(Date().timeIntervalSince(time)) else { return "Refresh battery" }
            guard UIApplication.shared.applicationState == .active else { return "Open WireBAT on iPhone" }
            defer { radio.syncWatch() }
            switch op {
            case "arm":
                return radio.armRecovery(uuid)?.uuidString ?? "Emergency unavailable"
            case "reserveOn","reserveOff","dischargeOn","dischargeOff":
                let reserve = op.hasPrefix("reserve"), target = op.hasSuffix("On")
                guard radio.canSwitch(uuid,reserve:reserve,target:target) else { return "Unavailable · Check iPhone" }
                radio.changeDischarge(uuid,to:target,reserve:reserve)
                return radio.controlMessage ?? "Unconfirmed"
            default:
                guard let key = UUID(uuidString:op), radio.rechecked(uuid,key) else { return "Recheck failed" }
                radio.confirmRecovery(uuid,key)
                return radio.emergencyEvent ?? "Unconfirmed"
            }
        }
        watch.start()
        publishWidgets(force:true)
    }
    private var lastWidgetUpdate = Date.distantPast
    private var lastWidgetRequest = Date.distantPast
    func publishWidgets(force:Bool = false) {
        #if os(iOS)
        let now = Date()
        guard force || now.timeIntervalSince(lastWidgetUpdate) >= 30 else { return }
        let celsius = UserDefaults.standard.bool(forKey:"useCelsius")
        let selectedID = UUID(uuidString:page) ?? UserDefaults.standard.string(forKey:"selectedPack").flatMap(UUID.init(uuidString:))
        let ordered = records.filter { $0.id == selectedID } + records.filter { $0.id != selectedID }
        let packs = ordered.map { item -> WidgetPack in
            let point = sessions[item.id]?.logs[item.id]?.last
            let station = item.brand == .anker
            var watts = point?.watts
            if station {
                watts = nil
                if let values = point?.station?.values, let input = values[173], let output = values[174] {
                    watts = Double(input-output)
                }
            }
            let estimate = item.brand == .redodo ? sessions[item.id]?.dashboard(item,ratedAh:0).flatMap { sample in
                guard let date = point?.date, abs(date.timeIntervalSince(sample.date)) <= 10 else { return nil as (duration:String,label:String)? }
                return sample.dialTime(at:date)
            } : nil
            return WidgetPack(id:item.id,name:item.name,date:point?.date,percent:point?.percent,
                volts:station ? nil : point?.volts,watts:watts,cell:point?.temperature(celsius:celsius),
                board:point?.temperature(celsius:celsius,second:true),celsius:celsius,
                station:station,redodo:item.brand == .redodo,
                input:point?.station?.values[173],output:point?.station?.values[174],
                duration:point?.station.flatMap { $0.dialTime(at:$0.date) } ?? estimate?.duration,
                charging:station ? point?.station?.values[0xba] == 2 : estimate?.label == "TO FULL",
                toReserve:estimate?.label == "TO RESERVE")
        }
        guard WidgetData.save(packs) else { return }
        watch.sendPacks(packs)
        lastWidgetUpdate = now
        if force || now.timeIntervalSince(lastWidgetRequest) >= 900 {
            WidgetCenter.shared.reloadAllTimelines()
            lastWidgetRequest = now
        }
        #endif
    }
    func selectPage() {
        publishWidgets(force:true)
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
