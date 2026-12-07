import SwiftUI

/// Special animated treatments for the biggest competitions.
enum Marquee: Hashable {
    case starball      // Champions League: twinkling stars around a slowly turning star ring
    case gold          // Major international tournaments: gold shimmer and drifting confetti
    case spotlight     // Playoffs: a sweeping spotlight over a glowing trophy
    case chequered     // Formula 1: a waving chequered flag
    case octagon       // UFC: a pulsing octagon

    static func of(_ league: LeagueRef, playoffs: Bool = false) -> Marquee? {
        switch league.path {
        case "soccer/uefa.champions": return .starball
        case "soccer/fifa.world", "soccer/uefa.euro", "soccer/conmebol.america", "soccer/caf.nations",
             "soccer/afc.asian.cup", "soccer/concacaf.gold", "rugby/164205": return .gold
        case "racing/f1": return .chequered
        case "mma/ufc": return .octagon
        default:
            let month = Calendar.current.component(.month, from: Date())
            if league.hasBracket && !league.isCollege && (playoffs || league.playoffMonths.contains(month)) { return .spotlight }
            return nil
        }
    }

    /// Competitions that get their own Big Events card when they have games this week.
    static let featuredCompetitions = ["soccer/uefa.champions", "soccer/fifa.world", "soccer/uefa.euro", "soccer/conmebol.america",
                                       "soccer/caf.nations", "soccer/afc.asian.cup", "soccer/concacaf.gold", "rugby/164205"]
}

struct MarqueeLayer: View {
    let kind: Marquee
    var intensity: Double = 1

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: Snapshot.enabled)) { tl in
            let t = Snapshot.enabled ? 2.4 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                switch kind {
                case .starball: Self.starball(ctx, size, t, intensity)
                case .gold: Self.gold(ctx, size, t, intensity)
                case .spotlight: Self.spotlight(ctx, size, t, intensity)
                case .chequered: Self.chequered(ctx, size, t, intensity)
                case .octagon: Self.octagon(ctx, size, t, intensity)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // Deterministic pseudo-random numbers so particles don't jump between frames.
    private static func rnd(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i * 127 + salt * 311) * 12.9898) * 43758.5453
        return x - floor(x)
    }

    private static func star(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        for k in 0..<10 {
            let a = Double(k) * .pi / 5 - .pi / 2
            let rr = k.isMultiple(of: 2) ? r : r * 0.42
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }

    private static func starball(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ k: Double) {
        // Twinkling star field
        for i in 0..<46 {
            let x = rnd(i, 1) * size.width, y = rnd(i, 2) * size.height
            let tw = 0.5 + 0.5 * sin(t * (1.2 + rnd(i, 3) * 2) + rnd(i, 4) * 6.28)
            let r = 0.8 + rnd(i, 5) * 1.6
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.15 + 0.6 * tw * k)))
        }
        // Ring of eight stars turning slowly on the right
        let c = CGPoint(x: size.width * 0.82, y: size.height * 0.45)
        let R = min(size.width, size.height) * 0.36
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)), with: .color(.white.opacity(0.08 * k)), lineWidth: 1)
        for i in 0..<8 {
            let a = t * 0.25 + Double(i) * .pi / 4
            let p = CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R * 0.9)
            let glow = 0.55 + 0.45 * sin(t * 1.6 + Double(i))
            ctx.fill(star(p, R * 0.2), with: .color(.white.opacity((0.16 + 0.22 * glow) * k)))
        }
        // Sweeping highlight
        let sx = (t * 0.18).truncatingRemainder(dividingBy: 1.6) - 0.3
        var g = ctx
        g.opacity = 0.18 * k
        g.fill(Path(CGRect(x: sx * size.width, y: 0, width: size.width * 0.22, height: size.height)),
               with: .linearGradient(Gradient(colors: [.clear, Color(hex: "9DB8FF"), .clear]),
                                     startPoint: CGPoint(x: sx * size.width, y: 0), endPoint: CGPoint(x: (sx + 0.22) * size.width, y: 0)))
    }

    private static func gold(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ k: Double) {
        let palette = [Color(hex: "FFD54F"), Color(hex: "FFF3C4"), Color(hex: "E8B04B"), .white]
        for i in 0..<36 {
            let speed = 18 + rnd(i, 1) * 26
            let y = (rnd(i, 2) * (size.height + 40) + t * speed).truncatingRemainder(dividingBy: size.height + 40) - 20
            let x = rnd(i, 3) * size.width + sin(t * (0.8 + rnd(i, 4)) + Double(i)) * 14
            var c = ctx
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(t * (1 + rnd(i, 5) * 2) + Double(i)))
            let w = 3 + rnd(i, 6) * 4
            c.fill(Path(CGRect(x: -w / 2, y: -1.5, width: w, height: 3)), with: .color(palette[i % palette.count].opacity(0.75 * k)))
        }
        // Gold shimmer band
        let sx = (t * 0.22).truncatingRemainder(dividingBy: 1.8) - 0.4
        var g = ctx
        g.opacity = 0.22 * k
        g.fill(Path(CGRect(origin: .zero, size: size)),
               with: .linearGradient(Gradient(colors: [.clear, Color(hex: "FFD54F"), .clear]),
                                     startPoint: CGPoint(x: sx * size.width, y: 0), endPoint: CGPoint(x: (sx + 0.3) * size.width, y: size.height)))
    }

    private static func spotlight(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ k: Double) {
        let src = CGPoint(x: size.width * 0.5, y: -20)
        for (n, phase) in [0.0, 2.1].enumerated() {
            let a = sin(t * 0.6 + phase) * 0.55
            let len = size.height * 1.6
            let spread = 0.16
            var p = Path()
            p.move(to: src)
            p.addLine(to: CGPoint(x: src.x + sin(a - spread) * len, y: src.y + cos(a - spread) * len))
            p.addLine(to: CGPoint(x: src.x + sin(a + spread) * len, y: src.y + cos(a + spread) * len))
            p.closeSubpath()
            ctx.fill(p, with: .linearGradient(Gradient(colors: [.white.opacity((n == 0 ? 0.22 : 0.14) * k), .clear]),
                                               startPoint: src, endPoint: CGPoint(x: src.x, y: len * 0.7)))
        }
        // Glowing trophy halo on the right
        let c = CGPoint(x: size.width * 0.84, y: size.height * 0.5)
        let pulse = 0.5 + 0.5 * sin(t * 1.8)
        let r = min(size.width, size.height) * (0.3 + 0.04 * pulse)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [Color(hex: "FFD54F").opacity(0.35 * k), .clear]), center: c, startRadius: 0, endRadius: r))
    }

    private static func chequered(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ k: Double) {
        let cell: CGFloat = 16
        let cols = Int(size.width * 0.5 / cell) + 2, rows = Int(size.height / cell) + 2
        let x0 = size.width * 0.5
        for cx in 0..<cols {
            for cy in 0..<rows where (cx + cy).isMultiple(of: 2) {
                let fx = Double(cx) / Double(cols)
                let wave = sin(t * 3 - Double(cx) * 0.55) * 6 * fx
                let shade = 0.5 + 0.5 * sin(t * 3 - Double(cx) * 0.55 + 1.2)
                let rect = CGRect(x: x0 + CGFloat(cx) * cell, y: CGFloat(cy) * cell + wave, width: cell, height: cell)
                ctx.fill(Path(rect), with: .color(.white.opacity((0.05 + 0.1 * shade) * fx * k)))
            }
        }
    }

    private static func octagon(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ k: Double) {
        let c = CGPoint(x: size.width * 0.82, y: size.height * 0.5)
        for ring in 0..<3 {
            let phase = (t * 0.45 + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
            let r = min(size.width, size.height) * (0.15 + 0.55 * phase)
            var p = Path()
            for i in 0..<8 {
                let a = Double(i) * .pi / 4 + .pi / 8
                let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
            ctx.stroke(p, with: .color(Color(hex: "FFD43B").opacity((1 - phase) * 0.35 * k)), lineWidth: 2)
        }
    }
}

/// Small animated label for marquee events ("THE BIG ONE" style kicker).
struct MarqueeBadge: View {
    let kind: Marquee
    @State private var glow = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .heavy))
            Text(label).font(.system(size: 9.5, weight: .heavy)).tracking(0.8)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(glow ? 0.4 : 0.22)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.7), lineWidth: 0.8))
        .shadow(color: tint.opacity(glow ? 0.7 : 0.2), radius: glow ? 10 : 4)
        .onAppear { if !Snapshot.enabled { withAnimation(.easeInOut(duration: 1.4).repeatForever()) { glow = true } } }
    }
    private var tint: Color {
        switch kind { case .starball: Color(hex: "9DB8FF"); case .gold, .spotlight: Color(hex: "FFD54F"); case .chequered: .white; case .octagon: Color(hex: "FFD43B") }
    }
    private var symbol: String {
        switch kind { case .starball: "star.fill"; case .gold, .spotlight: "trophy.fill"; case .chequered: "flag.checkered"; case .octagon: "bolt.fill" }
    }
    private var label: String {
        switch kind { case .starball: "ELITE"; case .gold: "MAJOR TOURNAMENT"; case .spotlight: "POSTSEASON"; case .chequered: "GRAND PRIX"; case .octagon: "FIGHT WEEK" }
    }
}
