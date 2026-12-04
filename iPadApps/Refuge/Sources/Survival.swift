import simd

/// Health, hunger and body heat of the castaway, and what drives them.
struct Vitals: Codable {
    var health: Float = 100
    var food: Float = 80
    var warmth: Float = 100
    /// Seconds of fire or shelter comfort left after leaving it (keeps warmth from dropping at once).
    var comfort: Float = 0

    static let maxHealth: Float = 100
    static let maxFood: Float = 100
    static let maxWarmth: Float = 100

    var alive: Bool { health > 0 }
    var starving: Bool { food <= 0 }
    var freezing: Bool { warmth <= 0 }
}

/// The conditions around the player this frame.
struct Exposure {
    /// Air temperature in °C at the player.
    var temperature: Float
    var sheltered: Bool
    /// 0…1, how close a fire is (1 = right beside it).
    var heat: Float
    var wet: Bool
    var wearingCoat: Bool
    var running: Bool
    var sleeping: Bool
}

enum Survival {
    /// Air temperature from the hour, the altitude and the weather (°C).
    static func temperature(timeOfDay: Float, altitude: Float, rain: Float, cloud: Float, day: Int) -> Float {
        // Warmest at 15 h, coldest just before dawn.
        let daily = cos((timeOfDay - 0.62) * 2 * .pi)
        var t: Float = 7 + daily * 7
        t -= max(altitude, 0) * 0.0065 * 1.4       // a steep lapse rate: summits are cold
        t -= rain * 4 + cloud * 1.5
        t -= Float(min(day, 30)) * 0.12           // autumn creeps in
        return t
    }

    /// Advances the vitals by `dt` seconds of game time. Returns the damage taken this step (for feedback).
    @discardableResult
    static func update(_ v: inout Vitals, dt: Float, exposure e: Exposure) -> Float {
        guard v.alive else { return 0 }
        // Hunger: a full stomach lasts about two in-game days.
        let hungerRate: Float = e.sleeping ? 0.025 : (e.running ? 0.11 : 0.06)
        v.food = max(0, v.food - hungerRate * dt)

        // Heat balance.
        var feltTemperature = e.temperature
        if e.sheltered { feltTemperature += 9 }
        if e.wearingCoat { feltTemperature += 10 }
        if e.wet { feltTemperature -= 6 }
        if e.running { feltTemperature += 3 }
        let fireGain = e.heat * 26
        if e.heat > 0.2 || e.sheltered { v.comfort = 20 } else { v.comfort = max(0, v.comfort - dt) }
        var dWarmth: Float
        if fireGain > 0.5 {
            dWarmth = fireGain * 0.35
        } else if feltTemperature >= 10 {
            dWarmth = 0.6
        } else {
            // Below 10 °C the body loses heat, faster the colder it gets.
            dWarmth = (feltTemperature - 10) * 0.05
            if v.comfort > 0 { dWarmth *= 0.3 }
        }
        v.warmth = min(Vitals.maxWarmth, max(0, v.warmth + dWarmth * dt))

        // Health: regenerates when fed and warm, drains when starving or freezing.
        var damage: Float = 0
        if v.starving { damage += 0.25 * dt }
        if v.freezing { damage += 0.5 * dt }
        if damage > 0 {
            v.health = max(0, v.health - damage)
        } else if v.food > 40 && v.warmth > 40 {
            let regen: Float = e.sleeping ? 0.6 : 0.12
            v.health = min(Vitals.maxHealth, v.health + regen * dt)
        }
        return damage
    }
}
