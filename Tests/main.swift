for percent in -1...101 {
    assert(packFillFraction(percent) == Double(min(100,max(0,percent))) / 100)
}
print("Battery fill across the complete charge range PASS")
var frame = Data(repeating: 0, count: 104)
func put(_ i:Int,_ v:Int,_ size:Int = 2) {
    for j in 0..<size { frame[i+j] = UInt8(truncatingIfNeeded: v >> (8*j)) }
}
assert(PackSample(frame + Data([frame.reduce(UInt8(0), &+)])) == nil)
frame.replaceSubrange(0..<7, with:[0,0,0x65,1,0x93,0x55,0xaa])
put(8,14100,4)
put(12,14100,4)
put(54,-4)
put(64,10000)
put(92,99)
put(96,12,4)
put(100,250500,4)
for i in [16,18,20,22] { put(i,3525) }
put(48,39900,4); put(52,5); put(62,9900); put(90,99)
let a = PackSample(frame + Data([frame.reduce(UInt8(0), &+)]))!
assert(a.volts == 14.1 && a.amps == 39.9 && a.celsius == 5 && a.remaining == 99 && a.percent == 99)
put(48,-1234,4); assert(PackSample(frame + Data([frame.reduce(UInt8(0), &+)]))?.amps == -1.234)
assert(PackSample(frame.prefix(103)) == nil)
put(90,101); assert(PackSample(frame + Data([frame.reduce(UInt8(0), &+)])) == nil)
put(90,99)
put(8,0,4)
put(16,3520)
put(18,3530)
let off = PackSample(frame + Data([frame.reduce(UInt8(0), &+)]))!
assert(off.output == 0 && off.volts == 14.1 && off.spread == 10)
assert(off.board == -4 && off.cycles == 12 && off.full == 100 && off.health == 99 && off.total == 250.5)
assert(off.estimate == nil)
frame[2] = 0x11
assert(PackSample(frame + Data([frame.reduce(UInt8(0), &+)])) == nil)
frame.replaceSubrange(0..<7, with:[0,0,0x65,1,0x93,0x55,0xaa])
put(12,11000,4)
assert(PackSample(frame + Data([frame.reduce(UInt8(0), &+)])) == nil)
print("PASS")

func frameForTest(_ cmd: UInt8, _ body: [UInt8]) -> Data {
    var packet: [UInt8] = [221,cmd,0,UInt8(body.count)] + body
    let check = UInt16(truncatingIfNeeded: -(body.reduce(body.count) { $0 + Int($1) }))
    packet += [UInt8(check >> 8),UInt8(truncatingIfNeeded:check),119]
    return Data(packet)
}
assert(EpochReading.query(3) == Data([221,165,3,0,255,253,119]))
assert(EpochReading.query(4) == Data([221,165,4,0,255,252,119]))
let base = frameForTest(3,[5,40,255,6,19,136,39,16,0,12,0,0,0,0,0,0,0,4,1,50,3,4,1,11,165])
for i in 0..<base.count {
    let partial = try EpochReading.payload(base.prefix(i),3)
    assert(partial == nil)
}
let reading = try EpochReading(EpochReading.payload(base,3)!)
assert(reading.amps == -2.5 && reading.volts == 13.2 && reading.temps == [25] && reading.soc == 50 && reading.remaining == 50 && reading.full == 100 && reading.flags == 4)
let cellsFrame = frameForTest(4,[12,228,12,228,12,228,12,228])
let measured = try reading.decodeCells(EpochReading.payload(cellsFrame,4)!)
assert(measured == [3300,3300,3300,3300])
var bad = base
bad[7] ^= 1
assert((try? EpochReading.payload(bad,3)) == nil)
assert((try? EpochReading.payload(base,4)) == nil)
assert((try? reading.decodeCells([0,1])) == nil)
assert((try? EpochReading([1,2])) == nil)
print("Epoch PASS")

let live = Data("""
00 00 65 01 93 55 AA 00 7C 33 00 00 1C 34 00 00 07 0D 07 0D 07 0D 07 0D 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 B3 2E 74 27 00 00 00 00 21 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 63 00 65 00 00 00 0C 00 00 00 CC 04 00 00 88
""".split(separator:" ").map { UInt8($0,radix:16)! })
print(live.count,live.dropLast().reduce(UInt8(0), &+), live.firstIndex(of:179)!, PackSample(live) == nil)

let garage = PackSample(live)!
assert(garage.percent == 99 && garage.volts == 13.34 && garage.output == 13.18)
assert(garage.cells == [3335,3335,3335,3335] && garage.cycles == 12 && garage.amps == 0)
assert(garage.capacityValid && garage.full == 101 && garage.estimate == nil)
assert(garage.remaining == 119.55 && garage.estimatedRemaining == 99.99)
for percent in [0, 50, 100] {
    var packet = Data(live.dropLast())
    packet[90] = UInt8(percent)
    packet.append(packet.reduce(UInt8(0), &+))
    let test = PackSample(packet)!
    assert(test.estimatedRemaining == Double(percent) * 1.01)
}
func timedPack(_ milliamps:Int, _ reserve:Bool = false, _ off:Bool = false) -> Dashboard {
    var bytes = Data(live.dropLast())
    bytes[68] = off ? 128 : 0
    bytes[70] = reserve ? 33 : 1
    bytes[90] = 75
    bytes[64] = 16
    bytes[65] = 39
    for j in 0..<4 { bytes[48+j] = UInt8(truncatingIfNeeded:milliamps >> (8*j)) }
    bytes.append(bytes.reduce(UInt8(0),&+))
    return Dashboard(PackSample(bytes)!)
}
let lowLoad = timedPack(-1000)
assert(lowLoad.dialTime(at:lowLoad.date)?.duration == "≈3d 3h 00m")
assert(lowLoad.dialTime(at:lowLoad.date.addingTimeInterval(11)) == nil)
assert(timedPack(-10000).dialTime(at:Date())?.duration == "≈7h 30m")
assert(timedPack(-10000,true).dialTime(at:Date())?.duration == "≈5h 00m")
assert(timedPack(10000).dialTime(at:Date())?.duration == "≈2h 30m")
assert(timedPack(-1000,false,true).dialTime(at:Date()) == nil)
assert(Dashboard(garage).dialTime(at:Date()) == nil)
print("Gauge runtime, reserve, charging, stale and off states PASS")
print("Redodo 101 Ah capacity PASS")
assert(PackSample(live.prefix(104)) == nil)
var corrupted = live
corrupted[90] = 88
assert(PackSample(corrupted) == nil)
print("Redodo garage replay PASS")

let restored = try JSONDecoder().decode(PackSample.self, from: JSONEncoder().encode(garage))
assert(restored.estimatedRemaining == 99.99)
assert(restored.health == 101 && restored.percent == 99 && restored.cells == garage.cells)
print("Saved Redodo snapshot PASS")

assert(garage.indicators.map(\.name) == ["Balance","Cells","BMS","Self-heating"])
assert(garage.indicators[0].value == "Balanced" && garage.indicators[2].value == "Normal" && garage.indicators[1].value == "Healthy")
assert(garage.indicators[3].value == "Normal temp")
func changedFlag(_ offset: Int) -> PackSample {
    var bytes = Data(live.dropLast())
    bytes[offset] &+= 1
    bytes.append(bytes.reduce(UInt8(0), &+))
    return PackSample(bytes)!
}
assert(changedFlag(16).indicators[0].value == "Balanced")
assert(changedFlag(76).indicators[2].value == "Protection")
assert(changedFlag(80).indicators[2].value == "Fault flag")
assert(changedFlag(84).indicators[0].value == "Flag set")
print("Indicator replay PASS")

let epochScreen = Dashboard(reading,cells:measured)
assert(epochScreen.estimatedRemaining == 50 && epochScreen.watts == -33)
assert(epochScreen.indicators.count == 4 && epochScreen.indicators[0].value == "Equal")
assert(epochScreen.indicators[2].value == "Protection")
assert(Dashboard(reading,cells:[]).indicators[1].value == "Pending")
assert(Dashboard(garage).estimatedRemaining == 99.99)
var bigPayload = try EpochReading.payload(base,3)!
bigPayload[6] = 0x4e
bigPayload[7] = 0x20
bigPayload[13] = 1
let big = Dashboard(try EpochReading(bigPayload), cells:measured)
assert(big.capacityValid && big.full == 200 && big.estimatedRemaining == 100)
assert(big.indicators[0].value == "Balancing")
print("Shared dashboard PASS")
assert(big.epoch?.balancingCells == [1] && reading.switches == 3)
assert(reading.protections == ["Pack overvoltage"])
assert(EliteReading.request == Data([1,3,16,0,0,64,64,250]))
func eliteDemo(_ low:Bool) -> Data {
    var words = [Int](repeating:0,count:64)
    words[0] = 30125
    words[1] = 755
    words[3] = 132
    words[7] = 0x0204
    for i in 16...19 { words[i] = 3300 }
    words[52] = 0x4241
    var frame = Data([1,3,128])
    for word in words {
        let a = UInt8(word >> 8), b = UInt8(word & 255)
        frame.append(contentsOf:low ? [b,a] : [a,b])
    }
    return EliteReading.framed(frame)
}
for low in [true,false] {
    let bytes = eliteDemo(low)
    let r = try EliteReading.decode(bytes)!
    assert(r.percent == 76 && r.volts == 13.2 && r.amps == 12.5 && r.cells == measured)
    assert(r.lowFirst == low && r.temperatures == [25,26])
    assert(Dashboard(r,ratedAh:200).estimatedRemaining == 152)
    var invalid = bytes
    invalid[70] ^= 1
    assert((try? EliteReading.decode(invalid)) == nil)
    for i in 0..<bytes.count {
        let partial = try EliteReading.decode(bytes.prefix(i))
        assert(partial == nil)
    }
}
print("Elite synthetic frames, lengths, both register orders and CRC PASS")
