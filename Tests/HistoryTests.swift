import Foundation
@main struct HistoryTests {
    static func main() throws {
        assert(LiFeScale.bounds(series:4,low:13.34,high:13.34) == 10.0...14.6)
        assert(LiFeScale.bounds(series:8,low:26,high:27) == 20.0...29.2)
        assert(LiFeScale.bounds(series:4,low:9.8,high:14.8) == 9.8...14.8)
        assert(LiFeScale.bounds(series:0,low:12,high:13) == nil)
        assert(LiFeScale.cellFraction(2500) == 0 && LiFeScale.cellFraction(3650) == 1)
        for a in [-100.0,0,100] {
            let point = BatteryPoint(date:Date(),percent:80,volts:14,amps:a)
            assert(point.watts == 14*a)
            assert(BatteryPoint.wattScale([point],amps:100,series:4) == 1400)
        }
        let legacy = Data(#"{"date":0,"percent":80,"volts":13.2,"amps":0}"#.utf8)
        let old = try JSONDecoder().decode(BatteryPoint.self,from:legacy)
        assert(old.temperature(celsius:false) == nil)
        assert(old.outputVolts == nil)
        for output in [0.0,0.58,3.10,13.18] {
            let pair = BatteryPoint(date:Date(),percent:99,volts:13.33,amps:0,outputVolts:output)
            let roundTrip = try JSONDecoder().decode(BatteryPoint.self,from:JSONEncoder().encode(pair))
            assert(roundTrip.outputVolts == output && roundTrip.volts == 13.33)
            assert(BatteryPoint.summarize([old,pair])?.outputVolts == output)
            assert(LiFeScale.bounds(series:4,low:output,high:13.33)!.contains(output))
        }
        print("Paired pack and output voltage, legacy gaps and hourly storage PASS")
        var dip = old
        dip.outputVolts = 0.58
        var recoveredPoint = old
        recoveredPoint.outputVolts = 13.18
        let stats = BatteryPoint.stats([BatteryPoint.summarize([old,dip,recoveredPoint])!,recoveredPoint])
        assert(stats["Volts"]?.count == 4 && stats["Output"]?.count == 3)
        assert(stats["Output"]?.low == 0.58 && stats["Output"]?.high == 13.18)
        assert(abs(stats["Output"]!.average - 8.98) < 0.0001)
        print("Weighted history summaries and missing output PASS")
        var cold = old
        assert(old.temperature(celsius:true,second:true) == nil)
        cold.secondC = 5
        cold.batteryC = -10
        let saved = try JSONDecoder().decode(BatteryPoint.self,from:JSONEncoder().encode(cold))
        assert(saved.temperature(celsius:false) == 14 && saved.temperature(celsius:true) == -10)
        assert(saved.temperature(celsius:false,second:true) == 41)
        assert(BatteryPoint.summarize([saved])?.temperature(celsius:true,second:true) == 5)
        print("Independent temperature channels, units, legacy and hourly storage PASS")
        cold.batteryC = 0
        assert(BatteryPoint.summarize([cold])?.temperature(celsius:false) == 32)
        print("Legacy missing temperature, subzero, unit conversion, storage and hourly temperature PASS")
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appending(path:UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = BatteryLog(root:root), one = UUID(), two = UUID()
        let t = Date(timeIntervalSince1970:1_800_000_000)
        func point(_ seconds:Double,_ amps:Double) -> BatteryPoint {
            BatteryPoint(date:t.addingTimeInterval(seconds),percent:70,volts:14,amps:amps)
        }
        var rows = [point(-5,36),point(0,36),point(5,36),point(60,36),point(65,-36)]
        rows[1].background = true
        assert(BatteryPoint.wattScale(rows,amps:100) == 1400)
        assert(BatteryPoint.wattScale(rows,amps:80) == 1200)
        assert(BatteryPoint.wattScale([BatteryPoint(date:t,percent:99,volts:13.34,amps:-5)],amps:100) == 1400)
        let totals = BatteryPoint.charging(rows)
        assert(totals.seconds == 10 && abs(totals.ah-0.1)<0.00001 && abs(totals.wh-1.4)<0.00001)
        try store.append(point(-400*86400,0),for:one)
        for r in rows { try store.append(r,for:one) }
        try store.append(point(0,1),for:two)
        let restored = try store.load(one,now:t.addingTimeInterval(65))
        assert(restored.map(\.date) == rows.map(\.date))
        assert(restored[0].background == nil && restored[1].background == true)
        let archived = try store.load(one,now:t.addingTimeInterval(3*86400))
        assert(archived.count == 2 && archived.allSatisfy { $0.hourSummary != nil })
        assert(abs(BatteryPoint.charging(archived).ah-0.1)<0.00001)
        try store.append(point(3*86400,0),for:one)
        let rotated = try store.load(one,now:t.addingTimeInterval(3*86400))
        assert(rotated.count == 3 && rotated.first?.hourSummary != nil)
        assert(abs(BatteryPoint.charging(rotated).wh-1.4)<0.00001)
        for months in [1,6,9,12] {
            let d = BatteryLog.cutoff(t,range:-months)
            assert(Calendar.current.dateComponents([.month],from:d,to:t).month == months)
        }
        let expired = try store.load(one,now:t.addingTimeInterval(400*86400))
        assert(expired.isEmpty)
        try store.remove(one)
        let empty = try store.load(one,now:t)
        let other = try store.load(two,now:t)
        assert(empty.isEmpty && other.count == 1 && other.first?.amps == 1)
        print("History persistence, retention, isolation, charging totals and gaps PASS")
    }
}
