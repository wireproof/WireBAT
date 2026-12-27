import SwiftUI
import CoreBluetooth

struct PacketTrack {
    struct Entry: Identifiable {
        let id:Int
        let stamp, direction, title, raw:String
        let event:Bool
    }
    var sent = 0, received = 0, changes = 0
    var entries = [Entry]()
    var events = [Entry]()
    var lastState:String?
    var sequence = 0
    mutating func ingest(_ row:String) {
        let parts = row.split(separator:" ",maxSplits:3).map(String.init)
        guard parts.count >= 2 else { return }
        let dir = parts[1]
        var important = false
        var title = ""
        if dir == "MARK" {
            important = true
            title = parts.dropFirst(2).joined(separator:" ")
            if title.isEmpty { title = "Event marker" }
        } else if dir == "RX" || dir == "TX" {
            guard parts.count == 4 else { return }
            if dir == "TX" { sent += 1 } else { received += 1 }
            let tokens = parts[3].split(separator:" ")
            let bytes = Data(tokens.compactMap { UInt8($0,radix:16) })
            title = parts[2] + " · " + (bytes.count == tokens.count ? "\(bytes.count) bytes" : "Read error")
            if dir == "RX", parts[2] == "FFE1", bytes.count == tokens.count {
                if let sample = PackSample(bytes) {
                    let state = "Output " + sample.outputState.lowercased() + " · Reserve " + (sample.reserveEnabled == true ? "on" : "off")
                    let flags = String(format:" · P %08X F %08X",sample.protection,sample.fault)
                    let key = state + flags
                    if key != lastState {
                        if lastState != nil { changes += 1 }
                        important = true
                        lastState = key
                    }
                    title = state + (sample.protection == 0 && sample.fault == 0 ? "" : flags)
                } else if bytes.count == 9, bytes.starts(with:[0,0,5,1]), bytes[5] == 85, bytes[6] == 170, bytes.dropLast().reduce(UInt8(0),&+) == bytes.last {
                    important = true
                    switch bytes[4] {
                    case 0x99: title = "Reserve reply · check next status"
                    case 0x98: title = bytes[7] == 0 ? "Emergency discharge reply · verify output" : "Emergency discharge reply · unexpected result"
                    case 0x8c: title = "Discharge ON reply · verify output"
                    case 0x8d: title = "Discharge OFF reply · verify output"
                    default: title = String(format:"Short reply · %02X",bytes[4])
                    }
                } else if bytes.count == 105 {
                    important = true
                    title = "Unrecognized status"
                }
            }
        } else { return }
        sequence += 1
        let entry = Entry(id:sequence,stamp:parts[0],direction:dir,title:title,raw:row,event:important)
        entries.append(entry)
        if entries.count > 300 { entries.removeFirst() }
        if important {
            events.append(entry)
            if events.count > 300 { events.removeFirst() }
        }
    }
}

private struct PacketTimeline: View {
    let track:PacketTrack
    @State private var filter = "Events"
    var body: some View {
        Section {
            HStack {
                Text("TX \(track.sent)").foregroundStyle(.cyan)
                Spacer()
                Text("RX \(track.received)").foregroundStyle(.green)
                Spacer()
                Text("\(track.changes) changes")
            }.font(.subheadline.bold().monospacedDigit())
            Picker("Show",selection:$filter) {
                ForEach(["Events","All","TX","RX"],id:\.self) { Text($0) }
            }.pickerStyle(.segmented)
            let visible = filter == "Events" ? track.events : track.entries.filter { filter == "All" || filter == $0.direction }
            if visible.isEmpty { Text("No matching packets yet").foregroundStyle(.secondary) }
            ForEach(visible.reversed()) { entry in
                DisclosureGroup {
                    Text(entry.raw).font(.caption.monospaced()).textSelection(.enabled)
                } label: {
                    VStack(alignment:.leading,spacing:4) {
                        Text(entry.direction + "  " + String(entry.stamp.suffix(13))).font(.caption.monospaced())
                            .foregroundStyle(entry.event ? Color.orange : Color.secondary)
                        Text(entry.title).font(.subheadline).foregroundStyle(.primary)
                    }
                }
            }
        } header: { Text("Packet tracker") } footer: {
            Text("UTC · Latest 300 events or packets. TX shows WireBAT writes only. RX shows incoming data, including shared notifications. Reply labels are inferred. Full traffic is in the saved log.")
        }
    }
}

private struct LiveTracker: View {
    @ObservedObject var log:FieldLog
    var body:some View {
        List {
            if log.current != nil {
                Button("Mark event") { log.add("MARK Field observation") }
                Button("Stop and save",role:.destructive) { log.stop() }
            } else { Text("Recording stopped") }
            if !log.issue.isEmpty { Text(log.issue).foregroundStyle(.orange) }
            PacketTimeline(track:log.track)
        }.navigationTitle("Packet tracker").navigationBarTitleDisplayMode(.inline)
    }
}

final class FieldLog: ObservableObject {
    @Published private(set) var current: URL?
    @Published private(set) var recent = [String]()
    @Published private(set) var issue = ""
    private(set) var track = PacketTrack()
    private var handle: FileHandle?
    private var size = 0
    private let clock: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f
    }()
    private func folder(_ id: UUID) -> URL {
        URL.applicationSupportDirectory.appending(path:"Diagnostics/" + id.uuidString)
    }
    func files(_ id: UUID) -> [URL] {
        let urls = try? FileManager.default.contentsOfDirectory(at:folder(id),includingPropertiesForKeys:nil)
        return (urls ?? []).filter { $0.pathExtension == "txt" && $0 != current }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func start(_ id:UUID, title:String) {
        guard current == nil else { return }
        do {
            issue = ""
            track = PacketTrack()
            recent = []
            size = 0
            let dir = folder(id)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let stamp = clock.string(from:Date()).replacingOccurrences(of:":",with:"-")
            let file = dir.appending(path:"WireBAT-\(stamp)-\(id.uuidString.prefix(6)).txt")
            try Data().write(to:file,options:[.withoutOverwriting,.completeFileProtectionUntilFirstUserAuthentication])
            handle = try FileHandle(forWritingTo:file)
            current = file
            add("START " + title)
        } catch { issue = error.localizedDescription }
    }
    func add(_ line:String) {
        guard let handle else { return }
        let row = clock.string(from:Date()) + " " + line
        let bytes = Data((row + "\n").utf8)
        if size + bytes.count > 8_388_608 {
            issue = "Recording stopped at 8 MB. Start another log to continue."
            close()
            return
        }
        do {
            try handle.write(contentsOf:bytes)
            size += bytes.count
            track.ingest(row)
            recent = Array((recent + [row]).suffix(12))
        } catch { issue = error.localizedDescription; close() }
    }
    func stop() { add("STOP"); close() }
    private func close() {
        do { try handle?.close() } catch { issue = error.localizedDescription }
        handle = nil
        current = nil
    }
    func remove(_ file:URL) {
        guard file != current else { return }
        do { try FileManager.default.removeItem(at:file) } catch { issue = error.localizedDescription }
        objectWillChange.send()
    }
}

struct DiagnosticsView: View {
    @ObservedObject var radio: Radio
    @ObservedObject var log: FieldLog
    let item: BatteryRecord
    @State private var note = ""
    @State private var lastObservation = ""
    @State private var deletion: URL?
    var body: some View {
        let connected = radio.active?.identifier == item.id && radio.active?.state == .connected
        List {
            if item.brand == .redodo {
                Section {
                    Toggle("Capture mode",isOn:Binding(get:{ radio.capturing },set:{ radio.setCapture($0,item:item) })).tint(lime)
                    if !radio.captureStatus.isEmpty {
                        Text(radio.captureStatus).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if radio.capturing && radio.active == nil {
                        Button("Connect for capture") { radio.reconnect(item) }
                    }
                } header: { Text("Passive Bluetooth · " + item.name) } footer: {
                    Text("Listens to notifications and indications for this pack. Stops ordinary logging and polling. No commands are sent. Turn off to disconnect and finish the file. Capture mode stays on across reconnects.")
                }
                let files = radio.captures(item.id)
                if !files.isEmpty {
                    Section {
                        ForEach(files,id: \.self) { file in
                            ShareLink(item:file) {
                                Label(file.lastPathComponent,systemImage:"square.and.arrow.up")
                                    .font(.caption.monospaced()).lineLimit(2)
                            }.swipeActions { Button("Delete",role:.destructive) { deletion = file } }
                        }
                    } header: { Text("Share captures · JSONL") } footer: {
                        Text("XX marks masked bytes. iOS does not expose ATT handles. Channel numbers apply only to this connection.")
                    }
                }
            }
            if !radio.capturing {
            Section {
                Text(item.name).font(.headline)
                Text(radio.status).foregroundStyle(.secondary)
                if log.current == nil {
                    Button {
                        log.start(item.id,title:"WireBAT 0.19.5 (40) • " + item.brand.rawValue + " • " + item.name)
                        log.add(radio.status)
                        if radio.traceID == item.id {
                            log.add("Firmware " + radio.firmware)
                            for detail in radio.details.sorted() { log.add(detail) }
                        }
                    } label: { Label("Start recording",systemImage:"record.circle") }
                } else {
                    Button(role:.destructive) { log.stop() } label: { Label("Stop and save",systemImage:"stop.circle.fill") }
                    TextField("Event note (optional)",text:$note)
                    Button("Mark event") {
                        log.add("MARK " + String(note.prefix(200)))
                        note = ""
                    }
                }
                if !log.issue.isEmpty { Text(log.issue).foregroundStyle(.orange) }
            } footer: {
                Text("Logs stay on this iPhone across disconnects. Recording ends at 8 MB or when the app exits. iOS may pause background reads. Shared files include battery names, notes and raw Bluetooth data.")
            }
            Section {
                NavigationLink { LiveTracker(log:log) } label: {
                    Label("Packet tracker",systemImage:"waveform.path.ecg")
                    Spacer()
                    Text(log.current == nil ? "Stopped" : "Live").foregroundStyle(.secondary)
                }
            } footer: { Text("Start recording above to follow incoming replies and WireBAT writes. Other apps’ outgoing commands are invisible here.") }
            if item.brand == .redodo, log.current != nil {
                Section {
                    ForEach(["Reserve banner", "Emergency slider"],id: \.self) { feature in
                        Menu {
                            ForEach(["Visible","Hidden"],id: \.self) { result in
                                Button(result) {
                                    let info = connected ? radio.sample?.observation(at:Date()) : nil
                                    log.add("MARK Redodo observation · " + feature + " " + result.lowercased() + " · " + (info ?? "No fresh reading"))
                                    lastObservation = feature + " · " + result
                                }
                            }
                        } label: { Label(feature,systemImage:"eye") }
                    }
                    if !lastObservation.isEmpty { Text(lastObservation).font(.caption).foregroundStyle(.secondary) }
                } header: { Text("Redodo observations") } footer: {
                    Text("Mark what you saw in Redodo. The log pairs your note with the latest WireBAT reading at marking time. No battery commands are sent.")
                }.onDisappear { lastObservation = "" }
            }
            Section("Developer tools") {
                Toggle("Poll every 5 seconds",isOn:$radio.auto).disabled(!connected)
                Button("Request reading") { radio.request() }.disabled(!connected || radio.waiting)
                Button("Disconnect for " + item.brand.rawValue) {
                    log.add("Released Bluetooth for manufacturer app")
                    radio.disconnect()
                }.disabled(!connected)
                Text("Use the manufacturer’s app for hardware controls. WireBAT records only its own Bluetooth traffic.").font(.caption).foregroundStyle(.secondary)
            }
            if log.current != nil {
                Section("Live log") {
                    Text(log.recent.reversed().joined(separator:"\n")).font(.caption2.monospaced()).textSelection(.enabled)
                }
            }
            }
            Section("Saved logs") {
                let files = log.files(item.id)
                if files.isEmpty { Text("No saved logs yet").foregroundStyle(.secondary) }
                ForEach(files,id:\.self) { file in
                    NavigationLink {
                        LogReview(file:file)
                    } label: {
                        VStack(alignment:.leading) {
                            Text(file.lastPathComponent).font(.caption.monospaced())
                            Text("Review and share").font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions { Button("Delete",role:.destructive) { deletion = file } }
                }
            }
        }.navigationTitle("Diagnostics")
        .alert("Delete this log?",isPresented:Binding(get:{deletion != nil},set:{if !$0 { deletion = nil }}),presenting:deletion) { file in
            Button("Delete",role:.destructive) { log.remove(file) }
            Button("Cancel",role:.cancel) {}
        }
    }
}

private struct LogReview: View {
    let file: URL
    @State private var rows = [String]()
    @State private var track = PacketTrack()
    var body: some View {
        List {
            ShareLink(item:file) { Label("Share full log",systemImage:"square.and.arrow.up") }
            PacketTimeline(track:track)
            ForEach(rows.indices,id:\.self) { i in
                Text(rows[i]).font(.caption.monospaced()).textSelection(.enabled)
            }
        }.navigationTitle("Field log").task {
            let result = await Task.detached { () -> ([String],PacketTrack) in
                var parsed = PacketTrack()
                do { let lines = try String(contentsOf:file,encoding:.utf8).components(separatedBy:"\n"); for line in lines { parsed.ingest(line) }; return (lines,parsed) }
                catch { return ([error.localizedDescription],parsed) }
            }.value
            rows = result.0
            track = result.1
        }
    }
}
