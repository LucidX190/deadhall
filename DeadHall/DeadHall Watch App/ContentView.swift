import SwiftUI
import simd

struct ContentView: View {
    @StateObject private var game = GameEngine()
    @State private var lastTick = Date()

    // ~20 fps game loop. The Series 3 won't always hit it, but update() is
    // time-based (dt), so the game runs at the same speed regardless of framerate.
    private let timer = Timer.publish(every: 1.0 / 20.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Canvas { context, size in
                    render(context: context, size: size)
                }
                .gesture(moveGesture)

                if game.phase == .gameOver {
                    gameOverOverlay
                }
            }
            .ignoresSafeArea()
        }
        .onReceive(timer) { now in
            let dt = now.timeIntervalSince(lastTick)
            lastTick = now
            game.update(dt: dt)
        }
    }

    // Press and hold anywhere to walk forward. Slide left/right (relative to where
    // you first touched) to steer. Lift off to stop. Auto-fire handles shooting.
    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                game.isMoving = true
                let dx = value.location.x - value.startLocation.x
                game.steer = max(-1, min(1, dx / 45.0))
            }
            .onEnded { _ in
                game.isMoving = false
                game.steer = 0
            }
    }

    // MARK: - Rendering (classic raycaster)
    private func render(context: GraphicsContext, size: CGSize) {
        let w = size.width
        let h = size.height
        let colW: CGFloat = 2.0                 // one wall strip every 2 points
        let numCols = max(1, Int(w / colW))

        // Sky (dim) and floor (darker)
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: h / 2)),
                     with: .color(Color(white: 0.06)))
        context.fill(Path(CGRect(x: 0, y: h / 2, width: w, height: h / 2)),
                     with: .color(Color(white: 0.02)))

        let dir = SIMD2<Double>(cos(game.angle), sin(game.angle))
        let planeLen = tan(Tune.fov / 2)
        let plane = SIMD2<Double>(-dir.y, dir.x) * planeLen

        var zBuffer = [Double](repeating: .greatestFiniteMagnitude, count: numCols)

        // --- Walls ---
        for col in 0..<numCols {
            let cameraX = 2.0 * Double(col) / Double(numCols) - 1.0
            let rayDir = dir + plane * cameraX

            var mapX = Int(game.pos.x)
            var mapY = Int(game.pos.y)

            let deltaX = rayDir.x == 0 ? 1e30 : abs(1.0 / rayDir.x)
            let deltaY = rayDir.y == 0 ? 1e30 : abs(1.0 / rayDir.y)

            var stepX = 0, stepY = 0
            var sideX = 0.0, sideY = 0.0
            if rayDir.x < 0 { stepX = -1; sideX = (game.pos.x - Double(mapX)) * deltaX }
            else { stepX = 1; sideX = (Double(mapX) + 1.0 - game.pos.x) * deltaX }
            if rayDir.y < 0 { stepY = -1; sideY = (game.pos.y - Double(mapY)) * deltaY }
            else { stepY = 1; sideY = (Double(mapY) + 1.0 - game.pos.y) * deltaY }

            var hit = false
            var side = 0   // 0 = x-side (N/S), 1 = y-side (E/W)
            var guardSteps = 0
            while !hit && guardSteps < 64 {
                guardSteps += 1
                if sideX < sideY { sideX += deltaX; mapX += stepX; side = 0 }
                else { sideY += deltaY; mapY += stepY; side = 1 }
                if game.isWall(mapX, mapY) { hit = true }
            }

            let perpDist = side == 0
                ? (Double(mapX) - game.pos.x + Double(1 - stepX) / 2) / rayDir.x
                : (Double(mapY) - game.pos.y + Double(1 - stepY) / 2) / rayDir.y
            let dist = max(perpDist, 0.0001)
            zBuffer[col] = dist

            let lineH = Double(h) / dist
            let y0 = CGFloat(max(0, Double(h) / 2 - lineH / 2))
            let y1 = CGFloat(min(Double(h), Double(h) / 2 + lineH / 2))

            // Base wall tone, darker on E/W faces, then fogged by distance.
            let base = side == 0 ? 0.62 : 0.42
            let shade = fog(dist, base)
            let color = Color(red: shade * 0.80, green: shade * 0.85, blue: shade * 0.80)

            let rect = CGRect(x: CGFloat(col) * colW, y: y0, width: colW + 0.6, height: y1 - y0)
            context.fill(Path(rect), with: .color(color))
        }

        // --- Enemies (billboard sprites, back-to-front, occluded by zBuffer) ---
        let targetIndex = game.currentTargetIndex()
        var order = game.enemies.indices.filter { game.enemies[$0].alive }
        order.sort { simd_distance(game.enemies[$0].pos, game.pos) > simd_distance(game.enemies[$1].pos, game.pos) }

        for i in order {
            let e = game.enemies[i]
            let rel = e.pos - game.pos
            let invDet = 1.0 / (plane.x * dir.y - dir.x * plane.y)
            let transformX = invDet * (dir.y * rel.x - dir.x * rel.y)
            let depth = invDet * (-plane.y * rel.x + plane.x * rel.y)
            guard depth > 0.2 else { continue }

            let screenX = (Double(w) / 2.0) * (1.0 + transformX / depth)
            let spriteH = abs(Double(h) / depth) * 0.9
            let spriteW = spriteH * 0.55
            let top = Double(h) / 2 - spriteH / 2
            let left = screenX - spriteW / 2

            // Occlusion: only draw the slices of the sprite that are nearer than the wall.
            let colStart = max(0, Int(left / Double(colW)))
            let colEnd = min(numCols - 1, Int((left + spriteW) / Double(colW)))
            guard colStart <= colEnd else { continue }

            // If fully behind walls across its span, skip.
            var anyVisible = false
            for c in colStart...colEnd where depth < zBuffer[c] { anyVisible = true; break }
            guard anyVisible else { continue }

            drawGhoul(context: context,
                      left: CGFloat(left), top: CGFloat(top),
                      width: CGFloat(spriteW), height: CGFloat(spriteH),
                      depth: depth,
                      hurt: e.hurtFlash > 0,
                      targeted: (i == targetIndex))
        }

        drawHUD(context: context, size: size, targeted: targetIndex != nil)

        // Damage / muzzle full-screen flashes
        if game.damageFlashLevel > 0 {
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(Color.red.opacity(game.damageFlashLevel * 0.35)))
        }
        if game.muzzleFlash > 0 {
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(Color.yellow.opacity(game.muzzleFlash * 0.12)))
        }
    }

    // Distance fog: fades a base brightness toward black between fogStart and fogEnd.
    private func fog(_ dist: Double, _ base: Double) -> Double {
        if dist <= Tune.fogStart { return base }
        if dist >= Tune.fogEnd { return 0 }
        let t = (dist - Tune.fogStart) / (Tune.fogEnd - Tune.fogStart)
        return base * (1 - t)
    }

    // A crude but readable undead silhouette: body, head, glowing eyes.
    private func drawGhoul(context: GraphicsContext,
                           left: CGFloat, top: CGFloat,
                           width: CGFloat, height: CGFloat,
                           depth: Double, hurt: Bool, targeted: Bool) {
        let shade = fog(depth, 0.9)
        let bodyColor: Color = hurt
            ? Color(red: 1.0, green: 0.3, blue: 0.3)
            : Color(red: 0.25 * shade, green: 0.42 * shade, blue: 0.30 * shade)

        // Body (tapered rectangle)
        let bodyRect = CGRect(x: left + width * 0.18, y: top + height * 0.28,
                              width: width * 0.64, height: height * 0.72)
        context.fill(Path(roundedRect: bodyRect, cornerRadius: width * 0.15),
                     with: .color(bodyColor))

        // Head
        let headD = width * 0.5
        let headRect = CGRect(x: left + width * 0.25, y: top + height * 0.04,
                              width: headD, height: headD)
        context.fill(Path(ellipseIn: headRect), with: .color(bodyColor))

        // Eyes (glow brighter when it has line to you)
        let eyeColor = Color(red: 1.0, green: 0.85 * shade + 0.1, blue: 0.2 * shade)
        let eyeD = max(1.0, width * 0.12)
        let eyeY = top + height * 0.14
        context.fill(Path(ellipseIn: CGRect(x: left + width * 0.33, y: eyeY, width: eyeD, height: eyeD)),
                     with: .color(eyeColor))
        context.fill(Path(ellipseIn: CGRect(x: left + width * 0.55, y: eyeY, width: eyeD, height: eyeD)),
                     with: .color(eyeColor))

        // Target reticle brackets when it's the one being shot
        if targeted {
            let ring = CGRect(x: left - 2, y: top - 2, width: width + 4, height: height + 4)
            context.stroke(Path(roundedRect: ring, cornerRadius: 4),
                           with: .color(Color.red.opacity(0.8)), lineWidth: 1.5)
        }
    }

    // MARK: HUD
    private func drawHUD(context: GraphicsContext, size: CGSize, targeted: Bool) {
        let w = size.width, h = size.height
        let cx = w / 2, cy = h / 2

        // Crosshair: turns red/charged when locked onto an enemy.
        let locked = targeted
        let chColor = locked ? Color.red : Color.white.opacity(0.7)
        let len: CGFloat = locked ? 7 : 5
        var ch = Path()
        ch.move(to: CGPoint(x: cx - len, y: cy)); ch.addLine(to: CGPoint(x: cx - 2, y: cy))
        ch.move(to: CGPoint(x: cx + 2, y: cy)); ch.addLine(to: CGPoint(x: cx + len, y: cy))
        ch.move(to: CGPoint(x: cx, y: cy - len)); ch.addLine(to: CGPoint(x: cx, y: cy - 2))
        ch.move(to: CGPoint(x: cx, y: cy + 2)); ch.addLine(to: CGPoint(x: cx, y: cy + len))
        context.stroke(ch, with: .color(chColor), lineWidth: locked ? 2 : 1)

        // Health bar, bottom
        let barW = w * 0.6
        let barH: CGFloat = 4
        let barX = (w - barW) / 2
        let barY = h - 12
        context.fill(Path(roundedRect: CGRect(x: barX, y: barY, width: barW, height: barH), cornerRadius: 2),
                     with: .color(Color.white.opacity(0.15)))
        let frac = CGFloat(max(0, game.healthFraction))
        let hpColor = frac > 0.5 ? Color.green : (frac > 0.25 ? Color.yellow : Color.red)
        context.fill(Path(roundedRect: CGRect(x: barX, y: barY, width: barW * frac, height: barH), cornerRadius: 2),
                     with: .color(hpColor))

        // Wave + kills, top
        let info = Text("WAVE \(game.wave)   ✕\(game.kills)")
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .foregroundColor(.white.opacity(0.85))
        context.draw(info, at: CGPoint(x: cx, y: 12), anchor: .center)
    }

    private var gameOverOverlay: some View {
        VStack(spacing: 8) {
            Text("YOU DIED")
                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                .foregroundColor(.red)
            Text("Reached wave \(game.wave)")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.8))
            Text("✕ \(game.kills) slain")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.6))
            Button {
                game.reset()
                lastTick = Date()
            } label: {
                Text("Again")
                    .font(.system(size: 15, weight: .bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding()
        .background(Color.black.opacity(0.75))
    }
}

extension GameEngine {
    var healthFraction: Double { health / Tune.playerHealth }
}
