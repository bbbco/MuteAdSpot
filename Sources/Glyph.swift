import AppKit

/// "Spot speaker" mark: a disc with a speaker cut out, sending three lopsided bars as sound waves.
/// Muted swaps the waves for a cross.
enum Glyph {
    enum Style {
        /// Single-colour disc with the speaker knocked out, for template images.
        case template
        /// Mint disc with a dark speaker and a coral cross, for the app icon.
        case color
    }

    static let mintTop = NSColor(red: 0.30, green: 0.90, blue: 0.70, alpha: 1)
    static let mintBottom = NSColor(red: 0.10, green: 0.70, blue: 0.60, alpha: 1)
    static let ink = NSColor(white: 0.08, alpha: 1)
    static let coral = NSColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 1)

    static func draw(in rect: NSRect, muted: Bool, style: Style) {
        let disc = NSBezierPath(ovalIn: rect)
        switch style {
        case .template:
            NSColor.black.setFill()
            disc.fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.set()
            drawMarks(in: rect, muted: muted, crossColor: nil)
            NSGraphicsContext.current?.compositingOperation = .sourceOver
        case .color:
            NSGradient(starting: mintTop, ending: mintBottom)!.draw(in: disc, angle: -90)
            ink.set()
            drawMarks(in: rect, muted: muted, crossColor: coral)
        }
    }

    private static func drawMarks(in r: NSRect, muted: Bool, crossColor: NSColor?) {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)
        }

        let speaker = NSBezierPath()
        let outline: [(CGFloat, CGFloat)] = [(0.17, 0.395), (0.255, 0.395), (0.37, 0.29),
                                             (0.37, 0.71), (0.255, 0.605), (0.17, 0.605)]
        for (i, (x, y)) in outline.enumerated() {
            i == 0 ? speaker.move(to: p(x, y)) : speaker.line(to: p(x, y))
        }
        speaker.close()
        speaker.lineJoinStyle = .round
        speaker.lineWidth = r.width * 0.02
        speaker.fill()
        speaker.stroke()

        if muted {
            crossColor?.set()
            let cross = NSBezierPath()
            cross.move(to: p(0.56, 0.40)); cross.line(to: p(0.76, 0.60))
            cross.move(to: p(0.56, 0.60)); cross.line(to: p(0.76, 0.40))
            cross.lineWidth = r.width * 0.07
            cross.lineCapStyle = .round
            cross.stroke()
            return
        }

        // Each wave is a vertical arc bulging right, slightly lopsided so it echoes a hand-drawn bar.
        for (x, half) in [(0.53, 0.09), (0.63, 0.14), (0.73, 0.19)] as [(CGFloat, CGFloat)] {
            let wave = NSBezierPath()
            wave.move(to: p(x - 0.035, 0.5 + half))
            wave.curve(to: p(x - 0.02, 0.5 - half),
                       controlPoint1: p(x + 0.06, 0.5 + half * 0.35),
                       controlPoint2: p(x + 0.05, 0.5 - half * 0.45))
            wave.lineWidth = r.width * 0.055
            wave.lineCapStyle = .round
            wave.stroke()
        }
    }
}
