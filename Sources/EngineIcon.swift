import SwiftUI

/// Each engine's picture: a sake flask with its cup, a vodka bottle, and a laptop for WinMac. SF Symbols has no such
/// bottles, so they are drawn here, on a grid of 32 a side.
struct EngineIcon: View {
    let engine: Engine
    var size: CGFloat = 32

    var body: some View {
        Group {
            switch engine {
            case .winmac: Image(systemName: "laptopcomputer").resizable().scaledToFit().fontWeight(.medium)
            case .sake: bottle(Sake.flask, label: Sake.band, cup: Sake.cup)
            case .vodka: bottle(Vodka.bottle, label: Vodka.label, cup: Vodka.cap)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// A lightly filled body with a clear outline, its label solid.
    private func bottle(_ body: Path, label: Path, cup: Path) -> some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 32, y: canvas.height / 32)
            let line = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
            context.fill(body, with: .style(.tint.opacity(0.28)))
            context.stroke(body, with: .style(.tint), style: line)
            context.fill(label, with: .style(.tint))
            context.fill(cup, with: .style(.tint))
        }
    }

    private enum Sake {
        /// A tokkuri: flared lip, narrow neck, round belly.
        static let flask = Path { p in
            p.move(to: CGPoint(x: 7.5, y: 3))
            p.addLine(to: CGPoint(x: 16.5, y: 3))
            p.addCurve(to: CGPoint(x: 15, y: 10), control1: CGPoint(x: 15, y: 5), control2: CGPoint(x: 14.6, y: 7.5))
            p.addCurve(to: CGPoint(x: 21, y: 20), control1: CGPoint(x: 15.6, y: 13), control2: CGPoint(x: 21, y: 14.5))
            p.addCurve(to: CGPoint(x: 17, y: 29), control1: CGPoint(x: 21, y: 24.5), control2: CGPoint(x: 19.5, y: 29))
            p.addLine(to: CGPoint(x: 7, y: 29))
            p.addCurve(to: CGPoint(x: 3, y: 20), control1: CGPoint(x: 4.5, y: 29), control2: CGPoint(x: 3, y: 24.5))
            p.addCurve(to: CGPoint(x: 9, y: 10), control1: CGPoint(x: 3, y: 14.5), control2: CGPoint(x: 8.4, y: 13))
            p.addCurve(to: CGPoint(x: 7.5, y: 3), control1: CGPoint(x: 9.4, y: 7.5), control2: CGPoint(x: 9, y: 5))
            p.closeSubpath()
        }
        static let band = Path(ellipseIn: CGRect(x: 8.5, y: 17, width: 7, height: 7))
        /// The ochoko beside it.
        static let cup = Path { p in
            p.move(to: CGPoint(x: 23.2, y: 22))
            p.addLine(to: CGPoint(x: 31, y: 22))
            p.addCurve(to: CGPoint(x: 28.6, y: 30), control1: CGPoint(x: 31, y: 26), control2: CGPoint(x: 30, y: 28.5))
            p.addLine(to: CGPoint(x: 25.6, y: 30))
            p.addCurve(to: CGPoint(x: 23.2, y: 22), control1: CGPoint(x: 24.2, y: 28.5), control2: CGPoint(x: 23.2, y: 26))
            p.closeSubpath()
        }
    }

    private enum Vodka {
        /// Straight sides, square shoulders, long neck.
        static let bottle = Path { p in
            p.move(to: CGPoint(x: 13.2, y: 6))
            p.addLine(to: CGPoint(x: 18.8, y: 6))
            p.addLine(to: CGPoint(x: 18.8, y: 10))
            p.addCurve(to: CGPoint(x: 22.5, y: 16), control1: CGPoint(x: 18.8, y: 13), control2: CGPoint(x: 22.5, y: 12.5))
            p.addLine(to: CGPoint(x: 22.5, y: 28))
            p.addQuadCurve(to: CGPoint(x: 20.5, y: 30), control: CGPoint(x: 22.5, y: 30))
            p.addLine(to: CGPoint(x: 11.5, y: 30))
            p.addQuadCurve(to: CGPoint(x: 9.5, y: 28), control: CGPoint(x: 9.5, y: 30))
            p.addLine(to: CGPoint(x: 9.5, y: 16))
            p.addCurve(to: CGPoint(x: 13.2, y: 10), control1: CGPoint(x: 9.5, y: 12.5), control2: CGPoint(x: 13.2, y: 13))
            p.closeSubpath()
        }
        static let label = Path(CGRect(x: 9.5, y: 18.5, width: 13, height: 6.5))
        static let cap = Path(roundedRect: CGRect(x: 12.1, y: 1, width: 7.8, height: 4.4), cornerRadius: 1.2)
    }
}
