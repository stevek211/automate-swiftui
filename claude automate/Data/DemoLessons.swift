import Foundation

enum DemoLessons {
    static let all: [InteractiveLesson] = [engine, brakes]

    static func lesson(id: String) -> InteractiveLesson? {
        all.first { $0.id == id }
    }

    static let engine = InteractiveLesson(
        id: "engine-basics",
        title: "How an engine works",
        subtitle: "Thousands of small, controlled explosions a minute, turned into the smooth spin that moves your car. Drag and play the figures to see each step.",
        readTimeMinutes: 8,
        blocks: [
            .paragraph("""
            A car engine has one job: turn the energy stored in fuel into rotation. \
            It does that by burning a little fuel inside a sealed tube, letting the hot gas \
            push on something that can move, and then clearing the tube out to do it again.
            """),
            .paragraph("""
            The tube is the cylinder. The thing that moves is the piston, a metal plug that \
            slides up and down inside it. Most cars have four, six or eight cylinders, but \
            every one of them works the same way, so we'll start with just one.
            """),

            .heading("From up-and-down to round and round"),
            .paragraph("""
            Wheels need to spin, but a piston only goes up and down. The crankshaft solves this. \
            It has an offset pin, and a connecting rod links that pin to the piston. As the \
            crankshaft turns, the pin swings in a circle and drags the piston with it.
            """),
            .figure(.crankSlider, caption: """
            Drag the crank around, or press play. The chart tracks how high the piston is at each \
            angle. It's not a perfect wave: the piston spends a little longer near the bottom than \
            the top, because the rod tilts as the crank swings.
            """),
            .paragraph("""
            The highest point is called top dead centre and the lowest is bottom dead centre. \
            The distance between them is the stroke. Each trip from one to the other is one \
            half-turn of the crankshaft.
            """),

            .heading("Four strokes, two turns"),
            .paragraph("""
            Most car engines run on a four-stroke cycle: four trips of the piston, which take two \
            full turns of the crankshaft. Each stroke does one job, and the valves at the top of \
            the cylinder open and close to let the right gas in or out at the right time.
            """),
            .figure(.cylinderCutaway, caption: """
            The whole cycle in one cylinder. Blue is fresh air and fuel, warming as it's squeezed. \
            The spark lights it at the top, the burning gas glows as it drives the piston down, \
            and the grey exhaust is pushed out last.
            """),
            .paragraph("""
            Intake: the piston moves down with the intake valve open, drawing in air mixed with fuel. \
            Compression: both valves close and the piston rises, squeezing the mixture to about a \
            tenth of its volume. Power: the spark plug fires, the mixture burns in a fraction of a \
            second, and the pressure shoves the piston down. Exhaust: the exhaust valve opens and the \
            rising piston pushes the burnt gas out.
            """),
            .callout("""
            Only one stroke in four actually makes power. The other three are housekeeping, \
            paid for by momentum stored in a heavy flywheel and by the other cylinders.
            """),

            .heading("Valves have to open early"),
            .paragraph("""
            If the valves opened and shut exactly at the top and bottom of each stroke, the engine \
            would breathe badly. Gas has weight, and it takes time to get moving. So the intake valve \
            opens a little before the piston reaches the top, and the exhaust valve stays open a little \
            after. For a moment, both are open at once. That's called valve overlap.
            """),
            .figure(.valveTiming, caption: """
            How far each valve is open over a full cycle. Turn on the highlight to see the overlap \
            at the top of the exhaust stroke, where the outgoing exhaust helps pull the fresh charge in.
            """),
            .paragraph("""
            A camshaft spinning at half the crankshaft's speed does all this opening and closing. \
            It's driven by a timing belt or chain. If that belt slips or snaps, the valves and pistons \
            fall out of step, and in many engines they collide. That's why replacing the timing belt \
            on schedule matters so much.
            """),

            .heading("Where the power comes from"),
            .paragraph("""
            The best way to see the work an engine does is to plot the pressure inside the cylinder \
            against how much room the gas has. Squeezing the mixture takes some effort. Burning it \
            raises the pressure enormously, so the gas gives back far more on the way down than it \
            took on the way up.
            """),
            .figure(.pressureVolume, caption: """
            Pressure against volume as the engine turns. Compression climbs the right-hand curve, \
            the spark sends pressure shooting up, and the power stroke slides back down. \
            The shaded area between them is the useful work from one cycle.
            """),
            .paragraph("""
            Squeezing the mixture harder before lighting it makes the loop taller and the engine more \
            efficient. That's why high-compression engines often ask for premium fuel: it resists \
            igniting on its own before the spark, which would cause a damaging knock.
            """),

            .heading("Why engines have several cylinders"),
            .paragraph("""
            A single cylinder delivers one hard shove every two turns and coasts the rest of the time. \
            That's fine for a lawnmower but rough in a car. With four cylinders taking turns, \
            one of them is always on its power stroke.
            """),
            .figure(.multiCylinder, caption: """
            An inline four fires in the order 1, 3, 4, 2, so the power strokes are spread evenly. \
            Switch the chart between one cylinder on its own and all four together: the single \
            cylinder pushes once and then drags, while four deliver a push every half-turn.
            """),
            .paragraph("""
            More cylinders means smaller, more frequent pushes and a smoother engine. It's the same \
            reason a six- or eight-cylinder engine feels silkier than a four.
            """),

            .heading("What this means for your car"),
            .paragraph("""
            Nearly every engine service item ties back to this cycle. Oil keeps the piston rings and \
            bearings from grinding themselves apart thousands of times a minute. The air filter guards \
            the intake stroke. Spark plugs wear a little with every spark. And the timing belt keeps \
            the valves in step with the pistons.
            """),
            .callout("""
            A misfire happens when one cylinder skips its power stroke. You'll feel it as a stumble \
            or shake, and the check-engine light will often flash. Get it looked at soon: unburnt \
            fuel can overheat and damage the catalytic converter.
            """),
        ],
        relatedSystemName: "Engine",
        relatedTitle: "Engine parts and common issues",
        relatedSubtitle: "Components, warning signs and service schedule"
    )

    static let brakes = InteractiveLesson(
        id: "brakes-basics",
        title: "How brakes work",
        subtitle: "Your foot pushes with the weight of a bag of shopping. The brakes squeeze each wheel far harder than that. A sealed tube of fluid makes up the difference.",
        readTimeMinutes: 6,
        blocks: [
            .paragraph("""
            Stopping a car means getting rid of all the energy it has from moving. Brakes do it with \
            friction: they squeeze pads against a disc that spins with the wheel, and turn your speed \
            into heat. A hard stop from motorway speed makes enough heat to boil a kettle a couple of \
            times over.
            """),
            .heading("From your foot to the wheels"),
            .paragraph("""
            Pressing the pedal moves a rod into the brake booster, which adds extra push using engine \
            vacuum or an electric pump. The boosted rod drives a small piston into the master cylinder, \
            which is full of brake fluid. That pressure travels through thin metal pipes to a caliper \
            at every wheel.
            """),
            .heading("Why use fluid?"),
            .paragraph("""
            Liquids barely squash, so a push at one end arrives at the other almost instantly and at \
            the same pressure. Pressure is force spread over an area. A small piston at the pedal and \
            a much larger one at the wheel means the same pressure produces a far bigger force at the \
            wheel.
            """),
            .callout("""
            Brake fluid slowly soaks up water from the air. Water boils at a lower temperature, and \
            steam squashes easily, so a hard-working brake can feel soft. That's why the fluid is \
            usually changed every two years or so.
            """),
            .heading("Squeezing the disc"),
            .paragraph("""
            At each wheel, the caliper straddles the disc like a clamp. Fluid pressure pushes a piston, \
            which presses the inner pad onto the disc. The caliper slides across and pulls the outer \
            pad in from the other side. Let go of the pedal and the pressure drops, so the pads ease off.
            """),
            .figure(.brakeAssembly3D, caption: """
            Drag to turn it, and slide to take it apart: the disc, the two pads, the caliper piston, \
            the caliper and the bracket that bolts it all to the car.
            """),
            .heading("What this means for your car"),
            .paragraph("""
            Pads are made to wear away and need replacing every so often. Many have a small metal tab \
            that squeals when they get thin. Grinding means metal on metal, which damages the discs. A \
            shudder through the pedal usually points to uneven discs, and a car that pulls to one side \
            when braking may have a sticking caliper.
            """),
            .callout("""
            If the pedal sinks towards the floor or feels spongy, don't keep driving. It can mean a \
            fluid leak or air in the lines, and the brakes may not stop the car in time.
            """),
        ],
        relatedSystemName: "Brakes",
        relatedTitle: "Brake parts and common issues",
        relatedSubtitle: "Pads, discs, fluid and warning signs"
    )
}
