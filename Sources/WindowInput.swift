import Foundation
import CoreGraphics

// The network protocol contains only normalized coordinates and a small set
// of edit operations. It has no PID, file, window selector, keycode, shortcut,
// pasteboard, shell or accessibility attribute chosen by a guest.
enum WindowEdit: String {
    case all = "All", back = "BackSpace", delete = "Delete"
    case left = "Left", right = "Right", home = "Home", end = "End", newline = "Return"
}
enum WindowInput {
    case down(CGPoint, word: Bool = false)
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
        case "down": return .down(p,word:m.flag("word"))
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

// AXRangeForPosition usually describes a character, not an insertion point.
// AppKit also returns {0, 0} for blank space after text, even in later lines.
// Use the verified control's own glyph bounds and UTF-16 indices. Never infer
// a character from a guessed font width or the guest's display scale.
enum TextGeometry {
    static func insertion(at point:CGPoint, hit:NSRange?, in value:String,
                          bounds:(NSRange)->CGRect?) -> Int? {
        let text=value as NSString
        let length=text.length
        guard length > 0 else { return 0 }
        guard length <= 1_000_000 else { return nil }
        func glyph(_ index:Int) -> NSRange { text.rangeOfComposedCharacterSequence(at:index) }
        func newline(_ range:NSRange) -> Bool {
            CharacterSet.newlines.contains(Unicode.Scalar(text.character(at:range.location)) ?? " ")
        }
        if let hit, hit.location >= 0, hit.location <= length,
           hit.length >= 0, hit.length <= length-hit.location {
            if hit.location == length { return length }
            let range=glyph(hit.location)
            if hit.length > 0 || hit.location > 0 {
                guard !newline(range), let box=bounds(range) else { return range.location }
                // A real insertion range can be zero-width. Do not snap it
                // to the far side of the following character.
                if hit.length == 0 { return range.location }
                // A WebKit search field reports the first glyph over its
                // clear button, even far to the right of the last glyph.
                // Resolve that out-of-bounds hint by the actual line.
                if box.insetBy(dx:-1,dy:-1).contains(point) {
                    return point.x <= box.midX ? range.location : NSMaxRange(range)
                }
            }
        }
        // A bounded search also covers controls exposing only AXBoundsForRange.
        // Stop at a hard line break, including CRLF as one grapheme.
        var lo=0, hi=length
        for _ in 0..<21 where lo < hi {
            let mid=lo+(hi-lo)/2
            let range=glyph(mid)
            guard let box=bounds(range), box.height>0 else { return nil }
            if point.y < box.minY {
                hi=range.location
            } else if point.y >= box.maxY {
                lo=NSMaxRange(range)
            } else if newline(range) || point.x <= box.midX {
                hi=range.location
            } else {
                lo=NSMaxRange(range)
            }
        }
        return lo == hi ? lo : nil
    }

    static func word(at index:Int, in value:String) -> NSRange? {
        let text=value as NSString
        guard text.length>0, index>=0, index<=text.length, text.length<=1_000_000 else { return nil }
        let offset=min(text.length-1,index)
        let line=text.lineRange(for:NSRange(location:offset,length:0))
        guard line.length<=16_384 else { return nil }
        var result:NSRange?
        text.enumerateSubstrings(in:line,options:[.byWords,.substringNotRequired]) { _,range,_,stop in
            if NSLocationInRange(offset,range) { result=range; stop.pointee=true }
            else if range.location>offset { stop.pointee=true }
        }
        return result ?? text.rangeOfComposedCharacterSequence(at:offset)
    }
}
