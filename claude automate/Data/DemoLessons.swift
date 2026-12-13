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
        subtitle: "Your car weighs thousands of pounds, yet it takes just one foot to bring it to a stop. How is that possible?",
        readTimeMinutes: 3,
        blocks: [
            .paragraph("""
            A gentle push of your foot can bring a 4,000+ pound car to a complete stop. \
            How does such a small amount of force make that possible?
            """),
            .bullets([
                "A moving car carries energy, known as **kinetic energy**.",
                "Brakes use **friction** to convert that energy into heat.",
                "As the wheels slow down, the grip between your tires and the road brings your car to a stop.",
            ]),
            .heading("From your foot to the wheels"),
            .paragraph("Every time you press the brake pedal, a series of components work together almost instantly."),
            .numbered([
                "**Pedal** — Acts as a lever, increasing the force of your foot.",
                "**Brake booster** — Provides additional force so you don't have to press as hard.",
                "**Master cylinder** — Pushes against brake fluid, creating pressure.",
                "**Brake lines** — Carry that pressure to each wheel.",
                "**Caliper** — Squeezes the brake pads against a spinning metal disc.",
            ]),
            .paragraph("The harder you press the pedal, the more pressure builds throughout the system."),
            .heading("Why use fluid?"),
            .paragraph("""
            Liquids barely squash, so a push at one end arrives at the other almost instantly and at \
            the same pressure. Pressure is force spread over an area. A small piston at the pedal and \
            a much larger one at the wheel means the same pressure produces a far bigger force at the \
            wheel.
            """),
            .heading("What actually slows the wheels?"),
            .paragraph("Look through the spokes of your wheels. That large, circular metal disc is called a rotor."),
            .figure(.brakeAssembly3D, caption: """
            Drag to turn it and pinch to zoom. Tap any part to see what it does, take it apart, \
            or switch to Braking to watch the pads clamp the spinning rotor.
            """),
            .paragraph("Three components work together to slow it down."),
            .bullets([
                "**Disc/Rotor** — Spins with your wheel.",
                "**Brake pads** — Create friction against the rotor.",
                "**Caliper** — Holds and squeezes the pads together.",
            ]),
            .heading("What this means for your car"),
            .paragraph("""
            Every time you slow down, your brakes experience friction, heat and pressure. Over time, \
            these take a toll on individual components.
            """),
            .subheading("Brake pads"),
            .bullets([
                "Gradually wear thinner with every stop.",
                "Need replacing before their friction material runs out.",
            ]),
            .subheading("Brake rotors"),
            .bullets([
                "Experience repeated heating and cooling.",
                "Can develop uneven wear and become too thin.",
            ]),
            .subheading("Brake fluid"),
            .bullets([
                "Gradually absorbs moisture in most braking systems.",
                "Becomes more susceptible to boiling under extreme heat.",
                "Needs replacing according to your manufacturer's maintenance schedule.",
            ]),
            .subheading("Brake calipers"),
            .bullets([
                "Can develop leaks or become stuck.",
                "May cause uneven braking and premature pad wear.",
            ]),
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
