import Foundation

extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String { self[key] as? String ?? "" }
    func num(_ key: String) -> Int { self[key] as? Int ?? -1 }
    func flag(_ key: String) -> Bool { self[key] as? Bool == true }
    var point: [Double]? {
        guard let x = self["x"] as? Double, let y = self["y"] as? Double,
              (0...1).contains(x), (0...1).contains(y) else { return nil }
        return [x, y]
    }
}

func clean(_ text: String, limit: Int, multiline: Bool = false) -> String {
    var output = ""
    for scalar in text.unicodeScalars.prefix(limit) {
        if multiline && scalar.value == 10 { output.unicodeScalars.append(scalar); continue }
        if !CharacterSet.controlCharacters.contains(scalar) &&
           !(0x202A...0x202E).contains(scalar.value) &&
           !(0x2066...0x2069).contains(scalar.value) {
            output.unicodeScalars.append(scalar)
        }
    }
    return output.trimmingCharacters(in: .whitespacesAndNewlines)
}

struct Member {
    let id: Int
    let name: String
    let color: Int
    var info: Message { ["id": id, "name": name, "color": color] }
}

struct Note {
    let id: Int
    var x, y: Double
    var text: String
    var tint: Int
    var rev = 0
    var owner = -1
    var touched: TimeInterval = 0

    var info: Message {
        ["id": id, "x": x, "y": y, "text": text, "tint": tint, "rev": rev, "owner": owner]
    }

    mutating func move(to p: [Double]) {
        x = min(0.897, max(0.103, p[0]))
        y = min(0.86, max(0.14, p[1]))
    }
}

struct Line {
    let id: Int
    let user: Int
    let color: Int
    var points: [[Double]]
    var info: Message { ["id": id, "user": user, "color": color, "p": points] }
}

struct Ink {
    var lines = [Line]()
    var active: [Int: Int] = [:]
    var count = 0
}

// The host is the only writer. A participant can hold one card at a time.
// Window annotations and board ink never share a coordinate space.
final class Board {
    private(set) var epoch = 1
    private(set) var live = ""
    private(set) var virtual = ""
    private(set) var aspect = 16.0 / 9.0
    private(set) var notes = [
        Note(id: 1, x: 0.31, y: 0.43, text: "Drag me anywhere", tint: 0),
        Note(id: 2, x: 0.65, y: 0.56, text: "Double-click to edit", tint: 1)
    ]
    private var boardInk = Ink()
    private(set) var ink = Ink()
    private var sequence = 10
    private var lastPing: [Int: TimeInterval] = [:]
    private var lastEdit: [Int: TimeInterval] = [:]
    var broadcast: (Message) -> Void = { _ in }
    var direct: (Int, Message) -> Void = { _, _ in }
    var sharing: Bool { !live.isEmpty }

    var snapshot: Message {
        ["t": "state", "epoch": epoch, "live": live, "aspect": aspect, "virtual": virtual,
         "notes": sharing ? [] : notes.map(\.info), "lines": ink.lines.map(\.info)]
    }

    func switchSurface(_ name: String, aspect ratio: Double = 16.0 / 9.0, virtual mode: String = "") {
        for i in notes.indices { notes[i].owner = -1 }
        ink.active = [:]
        if !sharing { boardInk = ink }
        live = name
        virtual = name.isEmpty ? "" : mode
        aspect = ratio.isFinite && ratio > 0 ? ratio : 16.0 / 9.0
        ink = sharing ? Ink() : boardInk
        epoch += 1
        broadcast(snapshot)
    }

    func removePeer(_ id: Int) {
        release(id)
        ink.active[id] = nil
        lastPing[id] = nil
        lastEdit[id] = nil
        broadcast(["t": "gone", "user": id])
    }

    func expire(_ now: TimeInterval) {
        for note in notes where note.owner >= 0 && now - note.touched > 5 { release(note.owner) }
    }

    private func release(_ id: Int) {
        guard let i = notes.firstIndex(where: { $0.owner == id }) else { return }
        notes[i].owner = -1
        broadcast(["t": "card", "note": notes[i].info])
    }

    func event(_ m: Message, from member: Member, now: TimeInterval = Date.timeIntervalSinceReferenceDate) {
        let id = member.id, t = m.str("t"), key = m.num("id")
        guard m.num("epoch") == epoch else { return }
        func warn(_ text: String) { direct(id, ["t": "notice", "text": text]) }
        switch t {
        case "cursor", "ping":
            guard let p = m.point else { return }
            if t == "ping" {
                guard now - (lastPing[id] ?? -1) >= 0.25 else { return }
                lastPing[id] = now
            }
            broadcast(["t": t, "user": id, "x": p[0], "y": p[1], "down": m.flag("down")])
        case "gone":
            broadcast(["t": "gone", "user": id])
        case "ink":
            guard let pts = m["p"] as? [[Double]], !pts.isEmpty, pts.count <= 48,
                  pts.allSatisfy({ $0.count == 2 && $0.allSatisfy { (0...1).contains($0) } }) else { return }
            if m.flag("start") {
                ink.active[id] = nil
                if ink.count >= 16_000 || ink.lines.count >= 450 {
                    warn("Ink limit reached. Undo a stroke or ask the host to clear the ink.")
                    return
                }
                sequence += 1
                ink.lines.append(Line(id: sequence, user: id, color: member.color, points: []))
                ink.active[id] = sequence
            }
            guard let n = ink.active[id], let i = ink.lines.firstIndex(where: { $0.id == n }),
                  ink.count < 16_000 else { return }
            ink.lines[i].points.append(contentsOf: pts)
            ink.count += pts.count
            broadcast(["t": "ink", "id": n, "user": id, "color": member.color, "p": pts])
            if m.flag("end") { ink.active[id] = nil }
        case "undo":
            guard let i = ink.lines.lastIndex(where: { $0.user == id }) else { return }
            let line = ink.lines.remove(at: i)
            ink.count -= line.points.count
            ink.active[id] = nil
            broadcast(["t": "undo", "id": line.id])
        case "clearInk" where id == 0:
            ink = Ink()
            broadcast(["t": "clearInk"])
        case "blank" where id == 0 && !sharing:
            notes = []
            ink = Ink()
            epoch += 1
            broadcast(snapshot)
        case "begin", "move", "end":
            guard !sharing, let i = notes.firstIndex(where: { $0.id == key }) else { return }
            if t == "begin" {
                guard notes[i].owner == -1 || notes[i].owner == id else {
                    direct(id, ["t": "card", "note": notes[i].info])
                    return
                }
                release(id)
                var note = notes.remove(at: i)
                note.owner = id
                note.touched = now
                notes.append(note)
                broadcast(["t": "card", "note": note.info, "front": true])
            } else if notes[i].owner == id {
                if let p = m.point { notes[i].move(to: p) }
                notes[i].touched = now
                if t == "end" { notes[i].owner = -1 }
                broadcast(["t": "card", "note": notes[i].info])
            }
        case "add", "edit", "delete":
            guard !sharing, now - (lastEdit[id] ?? -1) > 0.08 else { return }
            lastEdit[id] = now
            let text = clean(m.str("text"), limit: 160, multiline: true)
            let tint = (0...4).contains(m.num("tint")) ? m.num("tint") : 0
            if t == "add" {
                guard !text.isEmpty, let p = m.point else { return }
                guard notes.count < 60 else { warn("This board already has 60 notes."); return }
                sequence += 1
                var note = Note(id: sequence, x: 0.5, y: 0.5, text: text, tint: tint)
                note.move(to: p)
                notes.append(note)
                broadcast(["t": "card", "note": note.info, "front": true])
                return
            }
            guard let i = notes.firstIndex(where: { $0.id == key }), notes[i].owner == -1,
                  notes[i].rev == m.num("rev") else {
                warn("That note changed. Open it again to use the latest version.")
                return
            }
            if t == "delete" {
                notes.remove(at: i)
                broadcast(["t": "delete", "id": key])
            } else if !text.isEmpty {
                notes[i].text = text
                notes[i].tint = tint
                notes[i].rev += 1
                broadcast(["t": "card", "note": notes[i].info])
            }
        default: break
        }
    }
}
