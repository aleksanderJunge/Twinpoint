import Foundation

// The network protocol contains only normalized coordinates and a small set
// of edit operations. It has no PID, file, window selector, keycode, shortcut,
// pasteboard, shell or accessibility attribute chosen by a guest.
enum WindowEdit: String {
    case all = "All", back = "BackSpace", delete = "Delete"
    case left = "Left", right = "Right", home = "Home", end = "End", newline = "Return"
}
enum WindowInput {
    case down(CGPoint)
    case drag(CGPoint)
    case up(CGPoint)
    case wheel(CGPoint, Int)
    case text(String)
    case edit(WindowEdit, extend: Bool)
    case reset

    static func parse(_ m: Message) -> WindowInput? {
        let op = m.str("op")
        if op == "reset" { return .reset }
        if op == "key" {
            if let edit = WindowEdit(rawValue: m.str("k")), m.str("text").isEmpty {
                return .edit(edit,extend:m.flag("shift"))
            }
            let text = m.str("text")
            guard m.str("k").isEmpty, text.utf8.count <= 32, text.count == 1,
                text.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint &&
                    !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) &&
                    !(0xf700...0xf8ff).contains($0.value) }) else { return nil }
            return .text(text)
        }
        guard let coordinates=m.point else { return nil }
        let p=CGPoint(x:coordinates[0],y:coordinates[1])
        switch op {
        case "down": return .down(p)
        case "drag": return .drag(p)
        case "up": return .up(p)
        case "wheel":
            guard let amount = m["dir"] as? Int, [-1,1].contains(amount) else { return nil }
            return .wheel(p,amount)
        default: return nil
        }
    }
}

// Every edit is applied to a specific accessibility element. Work in UTF-16,
// the coordinate system of accessibility ranges, and keep composed characters
// intact during deletion and cursor movement. Never synthesize key events.
struct TextChange: Equatable {
    let selection: NSRange
    let insert: String?

    static func plan(_ input: WindowInput, selected: NSRange, in value: String, multiline: Bool) -> TextChange? {
        let text = value as NSString
        guard text.length <= 1_000_000, selected.location >= 0, selected.length >= 0,
              selected.location <= text.length, selected.length <= text.length - selected.location,
              Range(selected,in:value) != nil else { return nil }
        let lo=selected.location, hi=NSMaxRange(selected)
        func replace(_ str:String) -> TextChange { TextChange(selection:selected,insert:str) }
        func move(_ start:Int,_ end:Int) -> TextChange {
            TextChange(selection:NSRange(location:start,length:end-start),insert:nil)
        }
        switch input {
        case .text(let char):
            guard multiline || char.rangeOfCharacter(from:.newlines) == nil else { return nil }
            return replace(char)
        case .edit(let key, let extend):
            let prev = lo==0 ? 0 : text.rangeOfComposedCharacterSequence(at:lo-1).location
            let next = hi==text.length ? hi : NSMaxRange(text.rangeOfComposedCharacterSequence(at:hi))
            switch key {
            case .all: return move(0,text.length)
            case .newline: return multiline ? replace("\n") : nil
            case .back, .delete:
                if lo != hi {return replace("")}
                let range=key == .back ? NSRange(location:prev,length:lo-prev):NSRange(location:hi,length:next-hi)
                if range.length==0 {return move(lo,hi)}
                return TextChange(selection:range,insert:"")
            case .home: return extend ? move(0,hi):move(0,0)
            case .end: return extend ? move(lo,text.length):move(text.length,text.length)
            case .left:
                let target = lo==hi ? prev:lo
                return extend ? move(prev,hi):move(target,target)
            case .right:
                let target = lo==hi ? next:hi
                return extend ? move(lo,next):move(target,target)
            }
        default: return nil
        }
    }
}
