import Foundation
import simd

// MARK: - Tunables
// Tweak these to change the feel of the game. They're all in one place on purpose.
enum Tune {
    static let fov: Double = 66 * .pi / 180      // field of view
    static let moveSpeed: Double = 2.3           // cells per second while holding
    static let turnSpeed: Double = 2.6           // radians per second at full steer
    static let playerRadius: Double = 0.22       // collision radius
    static let fireRate: Double = 0.18           // seconds between auto-fire shots
    static let shotDamage: Double = 34           // damage per shot
    static let aimTolerance: Double = 0.16       // how close to center-screen an enemy must be to get shot (fraction of half-width)
    static let maxTargetDist: Double = 12        // can't shoot enemies past this
    static let enemySpeed: Double = 0.95         // cells per second
    static let enemyHealth: Double = 100
    static let enemyMeleeRange: Double = 0.55     // distance at which an enemy hits you
    static let enemyDamage: Double = 9           // damage per enemy hit
    static let enemyHitCooldown: Double = 0.8     // seconds between an enemy's hits
    static let playerHealth: Double = 100
    static let fogStart: Double = 2.0            // distance where fog begins
    static let fogEnd: Double = 11.0             // distance where everything is black
}

enum GamePhase {
    case playing
    case gameOver
}

struct Enemy {
    var pos: SIMD2<Double>
    var health: Double = Tune.enemyHealth
    var hitCooldown: Double = 0      // time until it can hit the player again
    var hurtFlash: Double = 0        // >0 means draw a hit flash
    var alive: Bool { health > 0 }
}

/// The whole game: world map, player, enemies, and the per-frame update.
/// Rendering lives in ContentView; this class is pure state + simulation.
final class GameEngine: ObservableObject {

    // A redraw ticker. Bumping this tells SwiftUI's Canvas to repaint.
    @Published var frame: Int = 0

    // Player
    var pos = SIMD2<Double>(10.5, 10.5)
    var angle: Double = 0            // facing, radians. 0 = +x

    // Input, set by the view's gesture
    var isMoving = false
    var steer: Double = 0            // -1 (left) ... +1 (right)

    // Combat / progress
    private(set) var enemies: [Enemy] = []
    private(set) var health: Double = Tune.playerHealth
    private(set) var wave: Int = 0
    private(set) var kills: Int = 0
    private(set) var phase: GamePhase = .playing

    // The column index the gun is "locked" onto this frame, for HUD feedback. nil = no target.
    var targetingLockFlash: Double = 0

    private var fireTimer: Double = 0
    private var damageFlash: Double = 0   // red screen flash when the player is hit
    var damageFlashLevel: Double { max(0, damageFlash) }
    var muzzleFlash: Double = 0           // brief flash when a shot lands

    // MARK: Map
    // '#' wall, '.' open. 20x20 arena with pillars for cover.
    static let mapRows = [
        "####################",
        "#..................#",
        "#..##..........##..#",
        "#..##..........##..#",
        "#..................#",
        "#..................#",
        "#......####........#",
        "#......#..#........#",
        "#......#..#........#",
        "#......####........#",
        "#..................#",
        "#..................#",
        "#........####......#",
        "#........#..#......#",
        "#........#..#......#",
        "#........####......#",
        "#..................#",
        "#..##..........##..#",
        "#..................#",
        "####################",
    ]
    let mapW = 20
    let mapH = 20
    private var grid: [[Bool]] = []   // true = wall

    init() {
        grid = Self.mapRows.map { row in row.map { $0 == "#" } }
        reset()
    }

    func isWall(_ x: Int, _ y: Int) -> Bool {
        if x < 0 || y < 0 || x >= mapW || y >= mapH { return true }
        return grid[y][x]
    }

    func reset() {
        pos = SIMD2<Double>(10.5, 10.5)
        angle = 0
        health = Tune.playerHealth
        wave = 0
        kills = 0
        enemies.removeAll()
        phase = .playing
        fireTimer = 0
        damageFlash = 0
        muzzleFlash = 0
        startNextWave()
    }

    // MARK: Waves
    private func startNextWave() {
        wave += 1
        let count = 2 + wave            // wave 1 = 3 enemies, grows from there
        for _ in 0..<count {
            if let spot = randomSpawn() {
                enemies.append(Enemy(pos: spot))
            }
        }
    }

    private func randomSpawn() -> SIMD2<Double>? {
        // Find an open cell at least 4 cells from the player so they don't appear in your face.
        for _ in 0..<200 {
            let x = Int.random(in: 1..<(mapW - 1))
            let y = Int.random(in: 1..<(mapH - 1))
            if grid[y][x] { continue }
            let p = SIMD2<Double>(Double(x) + 0.5, Double(y) + 0.5)
            if simd_distance(p, pos) > 4 { return p }
        }
        return nil
    }

    // MARK: Simulation step
    func update(dt: Double) {
        guard phase == .playing else { return }
        let dt = min(dt, 0.1)   // clamp so a hiccup doesn't teleport everything

        // Turn
        if steer != 0 {
            angle += steer * Tune.turnSpeed * dt
        }
        // Move forward while held, sliding along walls
        if isMoving {
            let dir = SIMD2<Double>(cos(angle), sin(angle))
            let step = dir * (Tune.moveSpeed * dt)
            tryMove(step)
        }

        updateEnemies(dt: dt)
        updateFiring(dt: dt)

        if damageFlash > 0 { damageFlash -= dt * 2.0 }
        if muzzleFlash > 0 { muzzleFlash -= dt * 6.0 }
        if targetingLockFlash > 0 { targetingLockFlash -= dt * 4.0 }

        if health <= 0 {
            health = 0
            if phase != .gameOver { Haptics.gameOver() }
            phase = .gameOver
            return
        }

        // Next wave once the hall is cleared
        if !enemies.isEmpty && enemies.allSatisfy({ !$0.alive }) {
            enemies.removeAll()
            startNextWave()
        }

        frame &+= 1
    }

    private func tryMove(_ delta: SIMD2<Double>) {
        let r = Tune.playerRadius
        // Resolve each axis separately so you slide along walls instead of sticking.
        var nx = pos.x + delta.x
        if !isWall(Int(nx + (delta.x > 0 ? r : -r)), Int(pos.y)) {
            pos.x = nx
        } else {
            nx = pos.x
        }
        let ny = pos.y + delta.y
        if !isWall(Int(nx), Int(ny + (delta.y > 0 ? r : -r))) {
            pos.y = ny
        }
    }

    private func updateEnemies(dt: Double) {
        for i in enemies.indices {
            guard enemies[i].alive else { continue }
            if enemies[i].hurtFlash > 0 { enemies[i].hurtFlash -= dt * 4 }
            if enemies[i].hitCooldown > 0 { enemies[i].hitCooldown -= dt }

            let toPlayer = pos - enemies[i].pos
            let dist = simd_length(toPlayer)

            if dist <= Tune.enemyMeleeRange {
                // Close enough to claw at you.
                if enemies[i].hitCooldown <= 0 {
                    health -= Tune.enemyDamage
                    enemies[i].hitCooldown = Tune.enemyHitCooldown
                    damageFlash = 1.0
                    Haptics.playerHurt()
                }
                continue
            }

            // Shamble toward the player, one axis at a time for cheap wall avoidance.
            let dir = toPlayer / max(dist, 0.0001)
            let step = dir * (Tune.enemySpeed * dt)
            var e = enemies[i].pos
            let tx = e.x + step.x
            if !isWall(Int(tx), Int(e.y)) { e.x = tx }
            let ty = e.y + step.y
            if !isWall(Int(e.x), Int(ty)) { e.y = ty }
            enemies[i].pos = e
        }
    }

    // MARK: Auto-fire
    // Finds the nearest living, visible enemy whose screen position sits under the
    // center crosshair, and shoots it on the fire-rate cadence.
    private func updateFiring(dt: Double) {
        if fireTimer > 0 { fireTimer -= dt }

        guard let targetIndex = currentTargetIndex() else {
            return
        }
        targetingLockFlash = 1.0
        if fireTimer <= 0 {
            fireTimer = Tune.fireRate
            enemies[targetIndex].health -= Tune.shotDamage
            enemies[targetIndex].hurtFlash = 1.0
            muzzleFlash = 1.0
            if enemies[targetIndex].health <= 0 {
                kills += 1
                Haptics.kill()
            } else {
                Haptics.hit()
            }
        }
    }

    /// Returns the index of the enemy currently under the crosshair, if any.
    func currentTargetIndex() -> Int? {
        let dir = SIMD2<Double>(cos(angle), sin(angle))
        // camera plane perpendicular to dir, scaled for FOV
        let planeLen = tan(Tune.fov / 2)
        let plane = SIMD2<Double>(-dir.y, dir.x) * planeLen

        var best: Int? = nil
        var bestDepth = Double.greatestFiniteMagnitude

        for i in enemies.indices {
            guard enemies[i].alive else { continue }
            let rel = enemies[i].pos - pos
            let invDet = 1.0 / (plane.x * dir.y - dir.x * plane.y)
            let transformX = invDet * (dir.y * rel.x - dir.x * rel.y)
            let depth = invDet * (-plane.y * rel.x + plane.x * rel.y) // distance in front of camera
            guard depth > 0.2, depth < Tune.maxTargetDist else { continue }
            // screenX normalized: 0 = center, ±1 = screen edge
            let screenNorm = transformX / depth
            if abs(screenNorm) <= Tune.aimTolerance {
                if hasLineOfSight(to: enemies[i].pos) && depth < bestDepth {
                    bestDepth = depth
                    best = i
                }
            }
        }
        return best
    }

    /// Simple DDA-free ray march to check nothing solid sits between player and point.
    private func hasLineOfSight(to target: SIMD2<Double>) -> Bool {
        let delta = target - pos
        let dist = simd_length(delta)
        let steps = Int(dist / 0.1)
        if steps <= 0 { return true }
        let inc = delta / Double(steps)
        var p = pos
        for _ in 0..<steps {
            p += inc
            if isWall(Int(p.x), Int(p.y)) { return false }
        }
        return true
    }
}
