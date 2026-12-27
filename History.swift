import Foundation

func packFillFraction(_ percent:Int) -> Double {
    Double(max(0,min(100,percent))) / 100
}

struct BatteryPoint: Codable, Identifiable {
    let date: Date
    let percent: Int
    var volts: Double
    let amps: Double
    var outputVolts: Double? = nil
    var background: Bool? = nil
    var station: StationReading? = nil
    var batteryC: Double? = nil
    var secondC: Double? = nil
    func temperature(celsius: Bool, second: Bool = false) -> Double? {
        let raw = second ? secondC : (batteryC ?? station?.values[185].map(Double.init))
        guard let c = raw, c.isFinite else { return nil }
        return celsius ? c : c * 1.8 + 32
    }
    struct Stats: Codable {
        var low, high, sum:Double
        var count:Int
        var average:Double { sum / Double(count) }
        mutating func merge(_ other:Stats) {
            low = min(low,other.low); high = max(high,other.high)
            sum += other.sum; count += other.count
        }
    }
    var statistics:[String:Stats]? = nil
    static func stats(_ rows:[BatteryPoint]) -> [String:Stats] {
        var result = [String:Stats]()
        func add(_ key:String,_ value:Double?) {
            guard let v = value, v.isFinite else { return }
            let entry = Stats(low:v,high:v,sum:v,count:1)
            if result[key] == nil { result[key] = entry } else { result[key]?.merge(entry) }
        }
        for row in rows {
            if let saved = row.statistics {
                for (k,v) in saved {
                    if result[k] == nil { result[k] = v } else { result[k]?.merge(v) }
                }
            } else if let station = row.station {
                for (k,v) in station.values { add(String(k),Double(v)) }
            } else {
                add("Charge",Double(row.percent)); add("Volts",row.volts); add("Output",row.outputVolts)
                add("Amps",row.amps); add("Watts",row.watts)
                add("Cell",row.batteryC); add("BMS",row.secondC)
            }
        }
        return result
    }
    struct Hour: Codable {
        let first:Date
        let firstAmps, firstWatts, maxVolts, peakAmps, peakWatts:Double
        let seconds, ah, wh:Double
        let count, backgroundCount:Int
    }
    var hourSummary:Hour? = nil
    static func summarize(_ rows:[BatteryPoint]) -> BatteryPoint? {
        guard let first = rows.first, var end = rows.last else { return nil }
        let totals = charging(rows)
        end.statistics = stats(rows)
        end.hourSummary = Hour(first:first.date,firstAmps:first.amps,firstWatts:first.watts,
            maxVolts:rows.map(\.volts).max() ?? first.volts,
            peakAmps:rows.map { abs($0.amps) }.max() ?? 0,
            peakWatts:rows.map { abs($0.watts) }.max() ?? 0,
            seconds:totals.seconds,ah:totals.ah,wh:totals.wh,
            count:rows.count,backgroundCount:rows.filter { $0.background == true }.count)
        return end
    }
    var id: Date { date }
    var watts: Double { volts * amps }
    static func wattScale(_ rows:[BatteryPoint],amps:Double,series:Int = 0) -> Double {
        if series == 4 { return ceil(14 * amps / 100) * 100 }
        let volts = rows.map { $0.hourSummary?.maxVolts ?? $0.volts }.max() ?? 0
        return max(100,ceil(volts * amps / 100) * 100)
    }
    static let maxGap: TimeInterval = 15
    static func charging(_ points: [BatteryPoint]) -> (seconds: Double, ah: Double, wh: Double) {
        var seconds = 0.0, ah = 0.0, wh = 0.0
        for p in points {
            if let summary = p.hourSummary {
                seconds += summary.seconds
                ah += summary.ah
                wh += summary.wh
            }
        }
        for (a,b) in zip(points, points.dropFirst()) {
            let dt = (b.hourSummary?.first ?? b.date).timeIntervalSince(a.date)
            guard dt > 0, dt <= maxGap, min(a.amps,b.hourSummary?.firstAmps ?? b.amps) >= 0.05 else { continue }
            seconds += dt
            ah += (a.amps + (b.hourSummary?.firstAmps ?? b.amps)) * dt / 7200
            wh += (a.watts + (b.hourSummary?.firstWatts ?? b.watts)) * dt / 7200
        }
        return (seconds,ah,wh)
    }
}

struct BatteryLog {
    let root: URL
    init(root: URL = URL.applicationSupportDirectory.appending(path:"BatteryHistory")) {
        self.root = root
    }
    private func folder(_ id: UUID) -> URL { root.appending(path:id.uuidString) }
    private func hour(_ date: Date) -> Int { Int(date.timeIntervalSince1970 / 3600) }
    func remove(_ id: UUID) throws {
        if FileManager.default.fileExists(atPath:folder(id).path) {
            try FileManager.default.removeItem(at:folder(id))
        }
    }
    static func cutoff(_ end:Date, range:Int) -> Date {
        if range < 0 { return Calendar.current.date(byAdding:.month,value:range,to:end) ?? end }
        return end.addingTimeInterval(-Double(range))
    }
    private func decodeFile(_ file:URL) throws -> [BatteryPoint] {
        let decoder = JSONDecoder()
        return try Data(contentsOf:file).split(separator:10).compactMap { try? decoder.decode(BatteryPoint.self,from:$0) }
    }
    func load(_ id: UUID, now: Date = Date()) throws -> [BatteryPoint] {
        let dir = folder(id)
        guard FileManager.default.fileExists(atPath:dir.path) else { return [] }
        let cutoff = Self.cutoff(now,range:-12)
        var points = [BatteryPoint]()
        for file in try FileManager.default.contentsOfDirectory(at:dir, includingPropertiesForKeys:nil) {
            if file.pathExtension == "hours" {
                let archive = try JSONDecoder().decode([Int:BatteryPoint].self,from:Data(contentsOf:file))
                points += archive.values.filter { $0.date >= cutoff && $0.date <= now }
            } else if let h = Int(file.lastPathComponent), h >= hour(cutoff) {
                let rows = try decodeFile(file).filter { $0.date <= now && $0.date >= cutoff }
                if h < hour(now)-24 {
                    if let summary = BatteryPoint.summarize(rows) { points.append(summary) }
                } else { points += rows }
            }
        }
        var seen = Set<Date>()
        return points.sorted { $0.date < $1.date }.filter { seen.insert($0.date).inserted }
    }
    private func rotate(_ dir:URL, now:Date) throws {
        let fm = FileManager.default
        let cutoff = Self.cutoff(now,range:-12)
        let files = try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        for file in files {
            if file.pathExtension == "hours", let bucket = Int(file.deletingPathExtension().lastPathComponent) {
                if bucket < hour(cutoff)/720 { try fm.removeItem(at:file) }
                continue
            }
            guard let n = Int(file.lastPathComponent), n < hour(now)-24 else { continue }
            if n >= hour(cutoff) {
                guard let summary = BatteryPoint.summarize(try decodeFile(file)) else { continue }
                let archive = dir.appending(path:"\(n/720).hours")
                var map = [Int:BatteryPoint]()
                if fm.fileExists(atPath:archive.path) {
                    map = try JSONDecoder().decode([Int:BatteryPoint].self,from:Data(contentsOf:archive))
                }
                map[n] = summary
                let bytes = try JSONEncoder().encode(map)
                #if os(iOS)
                try bytes.write(to:archive,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                #else
                try bytes.write(to:archive,options:.atomic)
                #endif
            }
            try fm.removeItem(at:file)
        }
    }
    func append(_ point: BatteryPoint, for id: UUID) throws {
        let dir = folder(id), h = hour(point.date)
        let url = dir.appending(path:String(h))
        let fm = FileManager.default
        var data = try JSONEncoder().encode(point)
        data.append(10)
        if !fm.fileExists(atPath:url.path) {
            try fm.createDirectory(at:dir,withIntermediateDirectories:true)
            #if os(iOS)
            try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to:url,options:.atomic)
            #endif
            try rotate(dir,now:point.date)
        } else {
            let handle = try FileHandle(forWritingTo:url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf:data)
        }
    }
}


// Chart references only. Expand for readings beyond the normal display range.
enum LiFeScale {
    static func cellFraction(_ millivolts:Int) -> Double {
        min(1,max(0,(Double(millivolts)-2500)/1150))
    }
    static func bounds(series:Int, low:Double, high:Double) -> ClosedRange<Double>? {
        guard (1...32).contains(series) else { return nil }
        return min(2.5*Double(series),low)...max(3.65*Double(series),high)
    }
}

struct StationReading: Codable {
    let date: Date
    let percent: Int
    let values: [Int:Int]
    static let chargeLimits = [100,200,300,330]
    var chargeLimit:Int? {
        guard let watts = values[0xc6], Self.chargeLimits.contains(watts) else { return nil }
        return watts
    }
    func dialTime(at now:Date) -> String? {
        guard (0...10).contains(now.timeIntervalSince(date)),
              let tenths = values[0xa4], (1..<65535).contains(tenths),
              values[0xba] == 1 || values[0xba] == 2 else { return nil }
        let minutes = tenths * 6
        let days = minutes >= 1440 ? String(minutes/1440) + "d " : ""
        return days + String(format:"%dh %02dm",(minutes/60)%24,minutes%60)
    }
    static let ports = [0xad,0xae,0xa5,0xa6,0xab,0xac,0xa7,0xa8,0xa9,0xaa]
    static let labels = ["Input","Output","AC input","AC output","Car output","Solar input","USB-C1","USB-C2","USB-C3","USB-A"]
    init?(_ fields:[Int:[UInt8]]) {
        var map = [Int:Int]()
        for key in Self.ports + [0xa4,0xba,0xc6,0xbb,0xb7,0xc1,0xcf,0xb9,0xb1,0xbd,0xbe,0xbf,0xc0] {
            guard let raw = fields[key], (2...5).contains(raw.count) else { continue }
            let n = raw.dropFirst().reversed().reduce(0) { $0 * 256 + Int($1) }
            if Self.ports.contains(key) && n > 5000 { continue }
            map[key] = key == 0xb9 ? Int(Int8(truncatingIfNeeded:n)) : n
        }
        guard let soc = map[0xbb], soc <= 100, map[0xad] != nil, map[0xae] != nil else { return nil }
        percent = soc
        date = Date()
        values = map
    }
}

// The rear surface tracks pack SOC. The inner crest stays visible even at full charge.
struct CellLiquid {
    let level: Double
    init(percent: Int) { level = packFillFraction(percent) }
    func surface(x: Double, phase: Double, inner: Bool) -> Double {
        let depth = inner ? min(0.055, level * 0.24) : 0
        let baseline = 1 - level + depth
        let amplitude = min(0.047, baseline, 1 - baseline)
        return baseline + amplitude * sin(2 * .pi * x + phase)
    }
}

func segmentFill(_ level:Double,index:Int,count:Int) -> Double {
    guard (0..<count).contains(index) else { return 0 }
    return min(1,max(0,level*Double(count)-Double(index)))
}
