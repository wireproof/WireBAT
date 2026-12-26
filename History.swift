import Foundation

struct BatteryPoint: Codable, Identifiable {
    let date: Date
    let percent: Int
    let volts, amps: Double
    var background: Bool? = nil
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
