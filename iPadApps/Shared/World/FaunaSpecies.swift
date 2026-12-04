import simd

/// Animal calls the audio engine knows how to synthesize.
enum FaunaCall {
    case moo, baa, neigh, oink, cluck, rooster, quack, bark, meow, howl, growl, whale, dolphin, eagle, squeak, seal, owl
}

/// How an animal moves and reacts to the player.
enum FaunaBehavior {
    case wild, farm, dog, cat, hopper, groundBird, wader, duck, crab, turtle, seal, dolphin, whale, fishSchool, soarer, bat
}

/// Where wild animals spawn.
enum FaunaHabitat {
    case meadow, forest, mountain, summit, beach, shallows, coastSea, deepSea, underwater, anyLand, village
}

enum EarStyle { case none, pointy, long, floppy, round }
enum TailStyle { case none, stub, bushy, thin, tuft, fan, curly, flipper }
enum HornStyle { case none, antlers, curled, cow, tusks, crest, comb }
enum BodyPlan { case standard, crab, dolphin, whale, fish, eagle, bat }

/// Proportions and colours of a procedurally built animal (metres, facing -Z).
struct AnimalShape {
    var plan: BodyPlan = .standard
    var bodyLength: Float = 1.2
    var bodyHeight: Float = 0.5
    var bodyWidth: Float = 0.45
    var legLength: Float = 0.7
    var legRadius: Float = 0.06
    var legs: Int = 4
    var flippers = false
    var neckLength: Float = 0.4
    var neckTilt: Float = 0.6
    var neckRadius: Float = 0.1
    var head = float3(0.18, 0.2, 0.26)
    var snout: Float = 0.15
    var snoutRadius: Float = 0.08
    var beak = false
    var ears: EarStyle = .pointy
    var earSize: Float = 1
    var tail: TailStyle = .stub
    var tailLength: Float = 0.25
    var tailAngle: Float = -0.6
    var horns: HornStyle = .none
    var wool = false
    var spikes = false
    var mane = false
    var spots = 0
    var body = rgb(0x8A6A4A)
    var belly = rgb(0xC8B090)
    var headColor: float4? = nil
    var legColor: float4? = nil
    var hoof = rgb(0x2A2222)
    var accent = rgb(0x1E1A18)
    var spotColor = rgb(0x1E1E1E)
    var maneColor = rgb(0x2A1A12)
    var tailTip: float4? = nil
}

/// One kind of animal: look, gait, behaviour and where it lives.
struct FaunaSpecies {
    let id: String
    let name: String
    let behavior: FaunaBehavior
    var habitat: FaunaHabitat = .meadow
    var shape = AnimalShape()
    var scale: Float = 1
    var walkSpeed: Float = 1.2
    var runSpeed: Float = 6
    var stride: Float = 1
    var fleeDistance: Float = 14
    var group: ClosedRange<Int> = 1...1
    var maxGroups = 2
    var nocturnal: Float = 0          // 0 day and night, 1 night only, -1 day only
    var call: FaunaCall? = nil
    var callInterval: ClosedRange<Float> = 10...30
    var variants: [float3] = [float3(1, 1, 1)]
    var maxSlope: Float = 0.45
    var drawDistance: Float = 220
    var sightDistance: Float = 30
}

/// The animals of the open-world games.
enum FaunaCatalog {
    static func all() -> [FaunaSpecies] {
        var list: [FaunaSpecies] = []

        // MARK: Wild land animals
        var deer = FaunaSpecies(id: "deer", name: "Cerf élaphe", behavior: .wild, habitat: .meadow)
        deer.shape = AnimalShape(bodyLength: 1.4, bodyHeight: 0.6, bodyWidth: 0.45, legLength: 0.85, legRadius: 0.05,
                                 neckLength: 0.55, neckTilt: 0.45, neckRadius: 0.11, head: float3(0.12, 0.13, 0.2),
                                 snout: 0.14, snoutRadius: 0.07, ears: .pointy, tail: .stub, horns: .antlers,
                                 body: rgb(0x9A6A44), belly: rgb(0xD8C0A0), legColor: rgb(0x7A5434), hoof: rgb(0x2A2020),
                                 tailTip: rgb(0xF0E8DC))
        deer.walkSpeed = 1.3; deer.runSpeed = 9; deer.stride = 1.6; deer.fleeDistance = 18
        deer.group = 2...5; deer.maxGroups = 3; deer.drawDistance = 300; deer.sightDistance = 45
        list.append(deer)

        var fox = FaunaSpecies(id: "fox", name: "Renard roux", behavior: .wild, habitat: .forest)
        fox.shape = AnimalShape(bodyLength: 0.62, bodyHeight: 0.28, bodyWidth: 0.22, legLength: 0.32, legRadius: 0.03,
                                neckLength: 0.15, neckTilt: 1.0, neckRadius: 0.07, head: float3(0.09, 0.09, 0.12),
                                snout: 0.12, snoutRadius: 0.04, ears: .pointy, earSize: 1.3, tail: .bushy, tailLength: 0.45,
                                tailAngle: -0.25, body: rgb(0xE0682A), belly: rgb(0xF2EAE0), legColor: rgb(0x3A2A22),
                                hoof: rgb(0x2A2020), tailTip: rgb(0xF4F0EA))
        fox.walkSpeed = 1.5; fox.runSpeed = 8; fox.stride = 0.7; fox.fleeDistance = 15; fox.maxGroups = 2
        fox.call = .squeak; fox.callInterval = 25...60
        list.append(fox)

        var boar = FaunaSpecies(id: "boar", name: "Sanglier", behavior: .wild, habitat: .forest)
        boar.shape = AnimalShape(bodyLength: 1.1, bodyHeight: 0.62, bodyWidth: 0.45, legLength: 0.38, legRadius: 0.06,
                                 neckLength: 0.12, neckTilt: 1.3, neckRadius: 0.18, head: float3(0.15, 0.17, 0.24),
                                 snout: 0.2, snoutRadius: 0.09, ears: .pointy, tail: .thin, tailLength: 0.2, tailAngle: -1.2,
                                 horns: .tusks, mane: true, body: rgb(0x4E3E32), belly: rgb(0x5E4E40), legColor: rgb(0x2E2622),
                                 maneColor: rgb(0x2A2018))
        boar.walkSpeed = 1; boar.runSpeed = 7; boar.stride = 0.9; boar.fleeDistance = 12; boar.group = 1...4
        boar.call = .oink; boar.callInterval = 12...30
        list.append(boar)

        var rabbit = FaunaSpecies(id: "rabbit", name: "Lapin de garenne", behavior: .hopper, habitat: .meadow)
        rabbit.shape = AnimalShape(bodyLength: 0.32, bodyHeight: 0.22, bodyWidth: 0.2, legLength: 0.1, legRadius: 0.03,
                                   neckLength: 0.05, neckTilt: 0.8, neckRadius: 0.06, head: float3(0.07, 0.08, 0.09),
                                   snout: 0.04, snoutRadius: 0.035, ears: .long, tail: .stub, tailLength: 0.06,
                                   body: rgb(0x9A8268), belly: rgb(0xE8DCC8), tailTip: rgb(0xF4F0EA))
        rabbit.walkSpeed = 0.8; rabbit.runSpeed = 6; rabbit.stride = 0.5; rabbit.fleeDistance = 9
        rabbit.group = 1...3; rabbit.maxGroups = 5; rabbit.drawDistance = 90; rabbit.sightDistance = 20
        rabbit.variants = [float3(1, 1, 1), float3(0.75, 0.7, 0.65), float3(1.15, 1.1, 1.05)]
        list.append(rabbit)

        var bear = FaunaSpecies(id: "bear", name: "Ours brun", behavior: .wild, habitat: .forest)
        bear.shape = AnimalShape(bodyLength: 1.9, bodyHeight: 1.0, bodyWidth: 0.85, legLength: 0.6, legRadius: 0.13,
                                 neckLength: 0.25, neckTilt: 1.2, neckRadius: 0.26, head: float3(0.25, 0.25, 0.3),
                                 snout: 0.2, snoutRadius: 0.11, ears: .round, tail: .stub, tailLength: 0.1,
                                 body: rgb(0x5E3E26), belly: rgb(0x6E4E34), legColor: rgb(0x4A3020), hoof: rgb(0x2A1E16))
        bear.walkSpeed = 1.1; bear.runSpeed = 5; bear.stride = 1.4; bear.fleeDistance = 0; bear.maxGroups = 1
        bear.call = .growl; bear.callInterval = 20...45; bear.drawDistance = 300; bear.sightDistance = 45
        list.append(bear)

        var wolf = FaunaSpecies(id: "wolf", name: "Loup gris", behavior: .wild, habitat: .mountain)
        wolf.shape = AnimalShape(bodyLength: 1.1, bodyHeight: 0.42, bodyWidth: 0.3, legLength: 0.55, legRadius: 0.045,
                                 neckLength: 0.25, neckTilt: 0.9, neckRadius: 0.11, head: float3(0.11, 0.12, 0.15),
                                 snout: 0.15, snoutRadius: 0.05, ears: .pointy, tail: .bushy, tailLength: 0.45, tailAngle: -0.5,
                                 body: rgb(0x8A8A88), belly: rgb(0xDAD6CE), legColor: rgb(0x9A968E), hoof: rgb(0x3A3634))
        wolf.walkSpeed = 1.4; wolf.runSpeed = 9; wolf.stride = 1.2; wolf.fleeDistance = 26; wolf.group = 2...4
        wolf.maxGroups = 1; wolf.call = .howl; wolf.callInterval = 25...60; wolf.drawDistance = 300; wolf.sightDistance = 50
        list.append(wolf)

        var goat = FaunaSpecies(id: "goat", name: "Bouquetin", behavior: .wild, habitat: .mountain)
        goat.shape = AnimalShape(bodyLength: 0.95, bodyHeight: 0.48, bodyWidth: 0.34, legLength: 0.55, legRadius: 0.045,
                                 neckLength: 0.3, neckTilt: 0.5, neckRadius: 0.09, head: float3(0.1, 0.12, 0.15),
                                 snout: 0.1, snoutRadius: 0.06, ears: .pointy, earSize: 0.8, tail: .stub, horns: .curled,
                                 body: rgb(0x9A8A72), belly: rgb(0xD8CCB8), legColor: rgb(0x6A5E4E))
        goat.walkSpeed = 1; goat.runSpeed = 7; goat.fleeDistance = 16; goat.group = 2...4; goat.maxSlope = 0.8
        goat.call = .baa; goat.drawDistance = 300; goat.sightDistance = 45
        list.append(goat)

        var hedgehog = FaunaSpecies(id: "hedgehog", name: "Hérisson", behavior: .wild, habitat: .forest)
        hedgehog.shape = AnimalShape(bodyLength: 0.26, bodyHeight: 0.16, bodyWidth: 0.2, legLength: 0.04, legRadius: 0.02,
                                     neckLength: 0.02, neckTilt: 1.4, neckRadius: 0.04, head: float3(0.05, 0.05, 0.06),
                                     snout: 0.06, snoutRadius: 0.025, ears: .none, tail: .none, spikes: true,
                                     body: rgb(0x5A4A3A), belly: rgb(0xC8A880), headColor: rgb(0xC8A880))
        hedgehog.walkSpeed = 0.35; hedgehog.runSpeed = 0.8; hedgehog.stride = 0.15; hedgehog.fleeDistance = 0
        hedgehog.nocturnal = 0.5; hedgehog.drawDistance = 60; hedgehog.sightDistance = 12; hedgehog.call = .squeak
        list.append(hedgehog)

        var squirrel = FaunaSpecies(id: "squirrel", name: "Écureuil roux", behavior: .hopper, habitat: .forest)
        squirrel.shape = AnimalShape(bodyLength: 0.22, bodyHeight: 0.14, bodyWidth: 0.12, legLength: 0.08, legRadius: 0.02,
                                     neckLength: 0.05, neckTilt: 0.5, neckRadius: 0.04, head: float3(0.05, 0.05, 0.06),
                                     snout: 0.03, snoutRadius: 0.025, ears: .pointy, earSize: 0.7, tail: .bushy,
                                     tailLength: 0.26, tailAngle: 1.1, body: rgb(0xB4521E), belly: rgb(0xF2E2CA))
        squirrel.walkSpeed = 1; squirrel.runSpeed = 5; squirrel.stride = 0.35; squirrel.fleeDistance = 8
        squirrel.maxGroups = 3; squirrel.drawDistance = 60; squirrel.sightDistance = 15
        list.append(squirrel)

        // MARK: Farm and village animals
        var sheep = FaunaSpecies(id: "sheep", name: "Mouton", behavior: .farm, habitat: .village)
        sheep.shape = AnimalShape(bodyLength: 1.0, bodyHeight: 0.62, bodyWidth: 0.62, legLength: 0.35, legRadius: 0.04,
                                  neckLength: 0.15, neckTilt: 1.0, neckRadius: 0.12, head: float3(0.1, 0.11, 0.15),
                                  snout: 0.08, snoutRadius: 0.06, ears: .floppy, tail: .stub, wool: true,
                                  body: rgb(0xF2EEE4), belly: rgb(0xE4DED2), headColor: rgb(0x2E2A26), legColor: rgb(0x2E2A26))
        sheep.walkSpeed = 0.8; sheep.runSpeed = 3; sheep.stride = 0.7; sheep.fleeDistance = 4; sheep.call = .baa
        sheep.variants = [float3(1, 1, 1), float3(1, 1, 1), float3(0.55, 0.5, 0.48)]
        list.append(sheep)

        var cow = FaunaSpecies(id: "cow", name: "Vache", behavior: .farm, habitat: .village)
        cow.shape = AnimalShape(bodyLength: 1.7, bodyHeight: 0.8, bodyWidth: 0.7, legLength: 0.65, legRadius: 0.08,
                                neckLength: 0.3, neckTilt: 1.0, neckRadius: 0.2, head: float3(0.16, 0.18, 0.26),
                                snout: 0.12, snoutRadius: 0.12, ears: .pointy, earSize: 0.9, tail: .tuft, tailLength: 0.7,
                                tailAngle: -1.3, horns: .cow, spots: 7, body: rgb(0xF2F0EA), belly: rgb(0xF2F0EA),
                                accent: rgb(0xE8A8A0), spotColor: rgb(0x1E1E1E))
        cow.walkSpeed = 0.9; cow.runSpeed = 3; cow.stride = 1.2; cow.fleeDistance = 0; cow.call = .moo
        cow.variants = [float3(1, 1, 1), float3(0.95, 0.75, 0.55)]; cow.drawDistance = 280
        list.append(cow)

        var horse = FaunaSpecies(id: "horse", name: "Cheval", behavior: .farm, habitat: .village)
        horse.shape = AnimalShape(bodyLength: 1.6, bodyHeight: 0.7, bodyWidth: 0.5, legLength: 0.95, legRadius: 0.06,
                                  neckLength: 0.7, neckTilt: 0.55, neckRadius: 0.15, head: float3(0.12, 0.15, 0.3),
                                  snout: 0.18, snoutRadius: 0.09, ears: .pointy, earSize: 0.9, tail: .tuft, tailLength: 0.75,
                                  tailAngle: -1.0, mane: true, body: rgb(0x8E5A32), belly: rgb(0x8E5A32), legColor: rgb(0x6A4428),
                                  hoof: rgb(0x2A2020), maneColor: rgb(0x2A1A12))
        horse.walkSpeed = 1.4; horse.runSpeed = 10; horse.stride = 2; horse.fleeDistance = 0; horse.call = .neigh
        horse.variants = [float3(1, 1, 1), float3(0.4, 0.37, 0.35), float3(1.5, 1.45, 1.4), float3(1.2, 0.95, 0.7)]
        horse.drawDistance = 300
        list.append(horse)

        var pig = FaunaSpecies(id: "pig", name: "Cochon", behavior: .farm, habitat: .village)
        pig.shape = AnimalShape(bodyLength: 0.95, bodyHeight: 0.55, bodyWidth: 0.48, legLength: 0.28, legRadius: 0.05,
                                neckLength: 0.08, neckTilt: 1.3, neckRadius: 0.2, head: float3(0.16, 0.17, 0.18),
                                snout: 0.1, snoutRadius: 0.09, ears: .floppy, tail: .curly, body: rgb(0xF2B4A8),
                                belly: rgb(0xF6C4B8), hoof: rgb(0x8A5A50), accent: rgb(0xE88A84))
        pig.walkSpeed = 0.7; pig.runSpeed = 3; pig.stride = 0.6; pig.fleeDistance = 3; pig.call = .oink
        list.append(pig)

        var chicken = FaunaSpecies(id: "chicken", name: "Poule", behavior: .groundBird, habitat: .village)
        chicken.shape = AnimalShape(bodyLength: 0.3, bodyHeight: 0.28, bodyWidth: 0.22, legLength: 0.17, legRadius: 0.015,
                                    legs: 2, neckLength: 0.12, neckTilt: 0.3, neckRadius: 0.05, head: float3(0.05, 0.06, 0.06),
                                    snout: 0.05, snoutRadius: 0.02, beak: true, ears: .none, tail: .fan, tailLength: 0.14,
                                    tailAngle: 0.9, horns: .comb, body: rgb(0xEDE4D6), belly: rgb(0xE4D8C6),
                                    legColor: rgb(0xE8A030), hoof: rgb(0xE8A030), accent: rgb(0xE8A030))
        chicken.walkSpeed = 0.6; chicken.runSpeed = 3; chicken.stride = 0.25; chicken.fleeDistance = 3
        chicken.call = .cluck; chicken.callInterval = 5...16; chicken.drawDistance = 80; chicken.sightDistance = 20
        chicken.variants = [float3(1, 1, 1), float3(0.8, 0.55, 0.35), float3(0.35, 0.3, 0.3)]
        list.append(chicken)

        var rooster = chicken
        rooster = FaunaSpecies(id: "rooster", name: "Coq", behavior: .groundBird, habitat: .village)
        rooster.shape = chicken.shape
        rooster.shape.body = rgb(0xC8642A); rooster.shape.belly = rgb(0x2A3A2A); rooster.shape.tailTip = rgb(0x1E4A30)
        rooster.shape.tailLength = 0.24; rooster.scale = 1.15
        rooster.walkSpeed = 0.6; rooster.runSpeed = 3; rooster.stride = 0.28; rooster.fleeDistance = 3
        rooster.call = .rooster; rooster.callInterval = 30...80; rooster.drawDistance = 80; rooster.sightDistance = 20
        list.append(rooster)

        var dog = FaunaSpecies(id: "dog", name: "Chien", behavior: .dog, habitat: .village)
        dog.shape = AnimalShape(bodyLength: 0.78, bodyHeight: 0.36, bodyWidth: 0.27, legLength: 0.42, legRadius: 0.04,
                                neckLength: 0.22, neckTilt: 0.7, neckRadius: 0.09, head: float3(0.1, 0.11, 0.13),
                                snout: 0.13, snoutRadius: 0.05, ears: .floppy, tail: .thin, tailLength: 0.32, tailAngle: 0.7,
                                body: rgb(0xCCA472), belly: rgb(0xEDE0C8))
        dog.walkSpeed = 1.3; dog.runSpeed = 7; dog.stride = 0.8; dog.fleeDistance = 0; dog.call = .bark
        dog.variants = [float3(1, 1, 1), float3(0.35, 0.3, 0.28), float3(1.15, 1.08, 1.0), float3(0.7, 0.5, 0.35)]
        list.append(dog)

        var cat = FaunaSpecies(id: "cat", name: "Chat", behavior: .cat, habitat: .village)
        cat.shape = AnimalShape(bodyLength: 0.45, bodyHeight: 0.22, bodyWidth: 0.16, legLength: 0.22, legRadius: 0.025,
                                neckLength: 0.1, neckTilt: 0.6, neckRadius: 0.06, head: float3(0.07, 0.07, 0.075),
                                snout: 0.03, snoutRadius: 0.03, ears: .pointy, earSize: 0.9, tail: .thin, tailLength: 0.4,
                                tailAngle: 1.0, body: rgb(0xE48A3A), belly: rgb(0xF2DCC0))
        cat.walkSpeed = 0.7; cat.runSpeed = 5; cat.stride = 0.45; cat.fleeDistance = 4; cat.call = .meow
        cat.callInterval = 20...50; cat.drawDistance = 70; cat.sightDistance = 15
        cat.variants = [float3(1, 1, 1), float3(0.55, 0.55, 0.6), float3(0.22, 0.2, 0.2), float3(1.1, 1.05, 1.0)]
        list.append(cat)

        // MARK: Water birds and shore life
        var duck = FaunaSpecies(id: "duck", name: "Canard colvert", behavior: .duck, habitat: .shallows)
        duck.shape = AnimalShape(bodyLength: 0.42, bodyHeight: 0.24, bodyWidth: 0.25, legLength: 0.12, legRadius: 0.015, legs: 2,
                                 neckLength: 0.14, neckTilt: 0.2, neckRadius: 0.04, head: float3(0.055, 0.06, 0.07),
                                 snout: 0.07, snoutRadius: 0.025, beak: true, ears: .none, tail: .fan, tailLength: 0.08,
                                 tailAngle: 0.5, body: rgb(0xA8988A), belly: rgb(0xCCC0AC), headColor: rgb(0x1E6E3E),
                                 legColor: rgb(0xE8902A), hoof: rgb(0xE8902A), accent: rgb(0xE8C030))
        duck.walkSpeed = 0.5; duck.runSpeed = 2; duck.stride = 0.2; duck.fleeDistance = 6; duck.group = 3...6
        duck.maxGroups = 3; duck.call = .quack; duck.callInterval = 6...18; duck.drawDistance = 90; duck.sightDistance = 25
        list.append(duck)

        var heron = FaunaSpecies(id: "heron", name: "Héron cendré", behavior: .wader, habitat: .shallows)
        heron.shape = AnimalShape(bodyLength: 0.45, bodyHeight: 0.3, bodyWidth: 0.22, legLength: 0.65, legRadius: 0.015, legs: 2,
                                  neckLength: 0.5, neckTilt: 0.25, neckRadius: 0.035, head: float3(0.04, 0.045, 0.06),
                                  snout: 0.16, snoutRadius: 0.02, beak: true, ears: .none, tail: .stub, horns: .crest,
                                  body: rgb(0xA8B0B8), belly: rgb(0xE4E8EC), headColor: rgb(0xEEF0F2), legColor: rgb(0x8A8A70),
                                  hoof: rgb(0x8A8A70), accent: rgb(0xE8C040))
        heron.walkSpeed = 0.35; heron.runSpeed = 2.5; heron.stride = 0.5; heron.fleeDistance = 14; heron.maxGroups = 2
        heron.drawDistance = 160; heron.sightDistance = 35
        list.append(heron)

        var flamingo = FaunaSpecies(id: "flamingo", name: "Flamant rose", behavior: .wader, habitat: .shallows)
        flamingo.shape = AnimalShape(bodyLength: 0.42, bodyHeight: 0.3, bodyWidth: 0.22, legLength: 0.85, legRadius: 0.015, legs: 2,
                                     neckLength: 0.55, neckTilt: 0.15, neckRadius: 0.03, head: float3(0.04, 0.045, 0.06),
                                     snout: 0.1, snoutRadius: 0.025, beak: true, ears: .none, tail: .stub,
                                     body: rgb(0xF47A9C), belly: rgb(0xF8A4BC), headColor: rgb(0xF68AA8), legColor: rgb(0xE86A8A),
                                     hoof: rgb(0xE86A8A), accent: rgb(0x2A2A2A))
        flamingo.walkSpeed = 0.4; flamingo.runSpeed = 2.5; flamingo.stride = 0.6; flamingo.fleeDistance = 16
        flamingo.group = 5...10; flamingo.maxGroups = 2; flamingo.drawDistance = 220; flamingo.sightDistance = 45
        list.append(flamingo)

        var crab = FaunaSpecies(id: "crab", name: "Crabe", behavior: .crab, habitat: .beach)
        crab.shape = AnimalShape(plan: .crab, body: rgb(0xD8502A), belly: rgb(0xE8C8A0))
        crab.walkSpeed = 0.5; crab.runSpeed = 2.5; crab.fleeDistance = 4; crab.group = 1...3; crab.maxGroups = 6
        crab.drawDistance = 50; crab.sightDistance = 12
        crab.variants = [float3(1, 1, 1), float3(0.7, 0.9, 1.2), float3(1.1, 0.8, 0.5)]
        list.append(crab)

        var turtle = FaunaSpecies(id: "turtle", name: "Tortue marine", behavior: .turtle, habitat: .beach)
        turtle.shape = AnimalShape(bodyLength: 0.9, bodyHeight: 0.36, bodyWidth: 0.75, legLength: 0.06, legRadius: 0.05,
                                   flippers: true, neckLength: 0.12, neckTilt: 1.4, neckRadius: 0.07, head: float3(0.09, 0.08, 0.12),
                                   snout: 0.04, snoutRadius: 0.05, ears: .none, tail: .stub, tailLength: 0.06, spots: 9,
                                   body: rgb(0x5E6E3A), belly: rgb(0xC8B880), headColor: rgb(0x8A9A6A), legColor: rgb(0x8A9A6A),
                                   hoof: rgb(0x8A9A6A), spotColor: rgb(0x3A4626))
        turtle.walkSpeed = 0.22; turtle.runSpeed = 0.5; turtle.stride = 0.3; turtle.fleeDistance = 0; turtle.maxGroups = 2
        turtle.drawDistance = 120; turtle.sightDistance = 20
        list.append(turtle)

        var seal = FaunaSpecies(id: "seal", name: "Phoque", behavior: .seal, habitat: .beach)
        seal.shape = AnimalShape(bodyLength: 1.6, bodyHeight: 0.5, bodyWidth: 0.55, legLength: 0.02, legRadius: 0.05, legs: 2,
                                 flippers: true, neckLength: 0.2, neckTilt: 0.9, neckRadius: 0.2, head: float3(0.15, 0.15, 0.18),
                                 snout: 0.08, snoutRadius: 0.08, ears: .none, tail: .flipper, tailLength: 0.3, tailAngle: 0,
                                 spots: 10, body: rgb(0x6E6E76), belly: rgb(0xA8A8AE), legColor: rgb(0x5A5A62),
                                 hoof: rgb(0x5A5A62), spotColor: rgb(0x4A4A52))
        seal.walkSpeed = 0.5; seal.runSpeed = 1.5; seal.stride = 0.8; seal.fleeDistance = 9; seal.group = 1...3
        seal.call = .seal; seal.callInterval = 10...30; seal.drawDistance = 200; seal.sightDistance = 35
        list.append(seal)

        // MARK: Sea
        var dolphin = FaunaSpecies(id: "dolphin", name: "Grand dauphin", behavior: .dolphin, habitat: .coastSea)
        dolphin.shape = AnimalShape(plan: .dolphin, body: rgb(0x6E7E90), belly: rgb(0xD8DEE4))
        dolphin.walkSpeed = 7; dolphin.group = 3...5; dolphin.maxGroups = 1; dolphin.call = .dolphin
        dolphin.callInterval = 6...14; dolphin.drawDistance = 450; dolphin.sightDistance = 90
        list.append(dolphin)

        var whale = FaunaSpecies(id: "whale", name: "Baleine à bosse", behavior: .whale, habitat: .deepSea)
        whale.shape = AnimalShape(plan: .whale, body: rgb(0x3A4250), belly: rgb(0xC8CCD2))
        whale.walkSpeed = 2.2; whale.maxGroups = 1; whale.call = .whale; whale.callInterval = 14...30
        whale.drawDistance = 1400; whale.sightDistance = 260
        list.append(whale)

        var fish = FaunaSpecies(id: "fishSchool", name: "Banc de sardines", behavior: .fishSchool, habitat: .underwater)
        fish.shape = AnimalShape(plan: .fish, body: rgb(0xA8B8C8), belly: rgb(0xE8EEF2))
        fish.group = 12...18; fish.maxGroups = 2; fish.drawDistance = 70; fish.sightDistance = 15
        fish.variants = [float3(1, 1, 1), float3(1.2, 0.9, 0.5), float3(0.7, 1.0, 1.2)]
        list.append(fish)

        // MARK: Sky
        var eagle = FaunaSpecies(id: "eagle", name: "Aigle royal", behavior: .soarer, habitat: .summit)
        eagle.shape = AnimalShape(plan: .eagle, body: rgb(0x5A3E26), belly: rgb(0x7A5634), headColor: rgb(0xC8A878),
                                  accent: rgb(0xE8B030))
        eagle.walkSpeed = 0.18; eagle.maxGroups = 2; eagle.call = .eagle; eagle.callInterval = 15...40
        eagle.drawDistance = 700; eagle.sightDistance = 140
        list.append(eagle)

        var bat = FaunaSpecies(id: "bat", name: "Chauve-souris", behavior: .bat, habitat: .anyLand)
        bat.shape = AnimalShape(plan: .bat, body: rgb(0x2A2224), belly: rgb(0x3A3032))
        bat.group = 3...6; bat.maxGroups = 2; bat.nocturnal = 1; bat.drawDistance = 90; bat.sightDistance = 30
        list.append(bat)

        var owl = FaunaSpecies(id: "owl", name: "Chouette hulotte", behavior: .soarer, habitat: .forest)
        owl.shape = AnimalShape(plan: .eagle, body: rgb(0x8A7056), belly: rgb(0xC8B496), headColor: rgb(0x9A8066),
                                accent: rgb(0xE8C040))
        owl.scale = 0.55; owl.walkSpeed = 0.35; owl.maxGroups = 1; owl.nocturnal = 1; owl.call = .owl
        owl.callInterval = 8...20; owl.drawDistance = 160; owl.sightDistance = 40
        list.append(owl)
        return list
    }
}
