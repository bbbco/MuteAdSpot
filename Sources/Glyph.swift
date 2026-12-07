import AppKit

/// Speaker glyph shared by the menu bar icon and the app icon; draws in the current fill/stroke color.
enum Glyph {
    static func drawSpeaker(in rect: NSRect, muted: Bool) {
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        let stroke = rect.width * 0.08

        let speaker = NSBezierPath()
        speaker.move(to: p(0.08, 0.37))
        speaker.line(to: p(0.27, 0.37))
        speaker.line(to: p(0.50, 0.16))
        speaker.line(to: p(0.50, 0.84))
        speaker.line(to: p(0.27, 0.63))
        speaker.line(to: p(0.08, 0.63))
        speaker.close()
        speaker.lineJoinStyle = .round
        speaker.lineWidth = stroke * 0.5
        speaker.fill()
        speaker.stroke()

        if muted {
            let cross = NSBezierPath()
            cross.move(to: p(0.66, 0.36))
            cross.line(to: p(0.92, 0.64))
            cross.move(to: p(0.66, 0.64))
            cross.line(to: p(0.92, 0.36))
            cross.lineWidth = stroke
            cross.lineCapStyle = .round
            cross.stroke()
        } else {
            for radius in [0.17, 0.33] as [CGFloat] {
                let wave = NSBezierPath()
                wave.appendArc(withCenter: p(0.54, 0.5), radius: radius * rect.width,
                               startAngle: -48, endAngle: 48)
                wave.lineWidth = stroke
                wave.lineCapStyle = .round
                wave.stroke()
            }
        }
    }
}
