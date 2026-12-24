// The strip of twelve red BBC function keys under the picture. From RUST/src/key_strip.rs (v1.0).

import Foundation

public let stripHeight: Float = 64

struct KeyButtonSpec {
    let fIndex: Int
    let fLabel: String
    let title: String
    let statusKey: String
}

let buttonSpecs: [KeyButtonSpec] = [
    .init(fIndex: 1, fLabel: "F1", title: "LAND 0000", statusKey: "f1"),
    .init(fIndex: 2, fLabel: "F2", title: "SECRET CODE", statusKey: "f2"),
    .init(fIndex: 3, fLabel: "F3", title: "EXP LAB", statusKey: "f3"),
    .init(fIndex: 4, fLabel: "F4", title: "SOUND", statusKey: "sound"),
    .init(fIndex: 5, fLabel: "F5", title: "FRAME RATE", statusKey: "fps"),
    .init(fIndex: 6, fLabel: "F6", title: "SIGHTS", statusKey: "sights"),
    .init(fIndex: 7, fLabel: "F7", title: "ABSORB (A)", statusKey: "absorb"),
    .init(fIndex: 8, fLabel: "F8", title: "TRANSFER(Q)", statusKey: "transfer"),
    .init(fIndex: 9, fLabel: "F9", title: "HYPERSP (H)", statusKey: "hyperspace"),
    .init(fIndex: 10, fLabel: "F10", title: "FULLSCREEN", statusKey: "fullscreen"),
    .init(fIndex: 11, fLabel: "F11", title: "TRAINING", statusKey: "training"),
    .init(fIndex: 12, fLabel: "F12", title: "RENDERER", statusKey: "renderer"),
]

enum BBCKeyStrip {
    static func buttonRect(_ strip: FRect, _ idx: Int) -> FRect {
        let s = strip.width / 1024.0
        let marginX = 8.0 * s
        let gap = 4.0 * s
        let totalW = strip.width - 2.0 * marginX
        let btnW = (totalW - gap * 11.0) / 12.0
        let btnH = strip.height - 12.0 * s
        let bx = strip.left + marginX + Float(idx) * (btnW + gap)
        let by = strip.top + 6.0 * s
        return FRect.fromMinSize(Pos2(bx, by), btnW, btnH)
    }

    static func hitTest(_ strip: FRect, _ pos: Pos2) -> Int? {
        if !strip.contains(pos) { return nil }
        for (idx, spec) in buttonSpecs.enumerated() where buttonRect(strip, idx).contains(pos) { return spec.fIndex }
        return nil
    }

    static func draw(_ p: Painter, _ strip: FRect, _ status: [String: String], _ hover: Pos2?, title: FrontPage.Page? = nil) {
        let s = fmaxF(strip.width / 1024.0, 0.25)
        p.rectFilled(strip, 0, Color32(28, 26, 24))
        p.lineSegment(Pos2(strip.left, strip.top), Pos2(strip.right, strip.top), fmaxF(2.0 * s, 1.0), Color32(110, 98, 82))

        // On the title page the keys for playing have nothing to do, and two of them open its other pages
        let onTitle: [Int: (String, String)] = title.map {
            [6: ("CONTROLS", $0 == .controls ? "OPEN" : ""), 7: ("BRIEFING", $0 == .briefing ? "OPEN" : ""), 8: ("", ""), 9: ("", "")]
        } ?? [:]

        for (idx, spec) in buttonSpecs.enumerated() {
            let rect = buttonRect(strip, idx)
            let words = onTitle[spec.fIndex] ?? (spec.title, status[spec.statusKey] ?? "")
            let dim = words.0.isEmpty
            let hovered = !dim && (hover.map { rect.contains($0) } ?? false)
            let base = dim ? Color32(72, 34, 30) : hovered ? Color32(218, 52, 34) : Color32(186, 36, 22)
            let topBevel = dim ? Color32(92, 46, 40) : hovered ? Color32(248, 108, 86) : Color32(225, 76, 56)
            let botBevel = dim ? Color32(42, 18, 16) : Color32(112, 16, 10)

            p.rectFilled(rect.expand(1.0 * s), 4, Color32(12, 10, 10))
            p.rectFilled(rect, 4, base)
            p.lineSegment(Pos2(rect.left + 2.0 * s, rect.top + 1.0 * s), Pos2(rect.right - 2.0 * s, rect.top + 1.0 * s), fmaxF(2.0 * s, 1.0), topBevel)
            p.lineSegment(Pos2(rect.left + 2.0 * s, rect.bottom - 2.0 * s), Pos2(rect.right - 2.0 * s, rect.bottom - 2.0 * s), fmaxF(2.0 * s, 1.0), botBevel)

            let cx = rect.center.x
            p.text(Pos2(cx, rect.top + 4.0 * s), .centerTop, spec.fLabel, 11.0 * s, dim ? Color32(140, 120, 112) : Color32(255, 240, 185))
            if !words.0.isEmpty {
                p.text(Pos2(cx, rect.top + 19.0 * s), .centerTop, words.0, 10.0 * s, .white)
            }
            if !words.1.isEmpty {
                p.text(Pos2(cx, rect.top + 33.0 * s), .centerTop, words.1, 10.0 * s, Color32(255, 228, 110))
            }
        }
    }
}
