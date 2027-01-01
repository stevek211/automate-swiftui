import Foundation

enum DemoLessons {
    static let all: [InteractiveLesson] = [engine, oilChange, brakes, suspension, battery]

    static func lesson(id: String) -> InteractiveLesson? {
        all.first { $0.id == id }
    }

    static let engine = InteractiveLesson(
        id: "engine-basics",
        title: "How an engine works",
        subtitle: "Your engine turns fuel into movement. Here's how, one step at a time.",
        readTimeMinutes: 5,
        blocks: [
            .paragraph("""
            Inside your engine, fuel and air burn together to create pressure. That pressure pushes on \
            metal parts called **pistons**, and their movement ultimately turns your wheels.
            """),
            .paragraph("Think of your engine as the heart of your car."),

            .heading("From up and down to round and round"),
            .paragraph("Your pistons move up and down, but your wheels need to spin. So how does that happen?"),
            .paragraph("""
            Each piston connects to a spinning metal shaft called the **crankshaft**. It turns the \
            up-and-down movement into circles, much like your legs turn the pedals on a bicycle.
            """),
            .figure(.crankSlider, caption: """
            Move the slider to see how the piston and crankshaft move together. The curve shows how high \
            the piston is: one full turn takes it down and back up.
            """),
            .diveDeeper("The top and bottom of the trip", [
                .bullets([
                    "**Top dead center** — The piston's highest point.",
                    "**Bottom dead center** — The piston's lowest point.",
                    "**Stroke** — One trip between them. It takes half a turn of the crankshaft.",
                ]),
                .paragraph("""
                Look closely and the curve is a little wider at the bottom. The connecting rod tilts as \
                the crankshaft turns, so the piston lingers near the bottom slightly longer than the top.
                """),
            ]),

            .heading("The four steps of an engine"),
            .paragraph("""
            Your engine creates power by repeating four simple steps. Together, they're known as the \
            **four-stroke cycle**. A stroke is one trip of the piston, up or down.
            """),
            // The figure itself explains each step and names every part.
            .figure(.cylinderCutaway, caption: "Press play or move the slider to explore each step. Then the whole process starts again."),
            .callout("""
            Did you know? At 3,000 RPM, each piston completes this entire four-step cycle 25 times every second.
            """),
            .diveDeeper("What is RPM?", [
                .paragraph("""
                RPM stands for **revolutions per minute**. It tells you how many times your crankshaft \
                spins in one minute, so at 2,000 RPM it spins 2,000 times.
                """),
                .bullets([
                    "**Lower RPM** — The engine spins slowly, such as when you're stopped at a light or cruising.",
                    "**Higher RPM** — It spins faster, such as when you're speeding up or climbing a steep hill.",
                    "**Redline** — The upper limit of normal speed. Going beyond it can damage parts inside the engine.",
                ]),
            ]),

            .heading("How your engine breathes"),
            .paragraph("""
            Just like you, your engine needs to breathe in fresh air and breathe out waste gases. Small \
            metal parts called **valves** open and close to control what enters and leaves each cylinder.
            """),
            .bullets([
                "**Intake valve** — Opens to let fresh air and fuel into the cylinder.",
                "**Exhaust valve** — Opens to let burned gases escape.",
                "**Camshaft** — A rotating shaft with egg-shaped bumps that push the valves open. Springs close them again.",
            ]),
            .figure(.valveTiming, caption: """
            Move the slider to see when each valve opens and closes. The higher the line, the wider that \
            valve is open.
            """),
            .subheading("Why does timing matter?"),
            .paragraph("""
            Imagine trying to breathe through a door that opens too late or closes too early. Good timing \
            helps your engine get enough air in and push the leftover gases out.
            """),
            .diveDeeper("Why valves open early", [
                .paragraph("""
                Valves often begin opening before the piston finishes moving. This gives the gases more \
                time to flow, especially at higher speeds.
                """),
                .bullets([
                    """
                    **Valve overlap** — For a brief moment, both valves are open. The exhaust rushing out can \
                    help pull fresh air in. Turn on the switch in the diagram to see it.
                    """,
                    """
                    **Timing belt or chain** — Links the camshaft to the crankshaft and turns it at half the \
                    speed. If it breaks, the pistons can hit the valves in many engines.
                    """,
                ]),
            ]),

            .heading("Where does the power come from?"),
            .paragraph("""
            When the spark plug lights the air and fuel, the gases heat up and expand rapidly. This creates \
            pressure that pushes the piston down, and that push is what produces power.
            """),
            .paragraph("""
            It's a bit like squeezing the air in a blocked syringe. Let go, and the pressure pushes the \
            plunger back out.
            """),
            .figure(.pressureVolume, caption: """
            Move the slider to see how pressure changes at each step. The shaded area is the energy your \
            engine gains each cycle: the bigger it is, the more power you get.
            """),
            .subheading("What happens when you press the gas pedal?"),
            .bullets([
                "Your engine generally takes in more air and adds more fuel.",
                "That creates a stronger push on the pistons.",
                "More power reaches your wheels.",
            ]),
            .diveDeeper("Reading the pressure curve", [
                .bullets([
                    "**Compression** — Pressure rises as the piston squeezes the mixture.",
                    "**After the spark** — Pressure shoots up as the mixture burns.",
                    "**Power** — Pressure drops as the expanding gases push the piston down.",
                ]),
                .paragraph("""
                Squeezing the mixture into a smaller space gets more from the same fuel. This is called \
                **high compression**, and it's one reason some engines need premium gas. Premium is less \
                likely to ignite too early, which causes a harmful rattle called **knock**.
                """),
            ]),

            .heading("Why engines have multiple cylinders"),
            .paragraph("""
            A single piston only creates power during one of the four steps. With several pistons working at \
            different times, the power arrives more often and more smoothly.
            """),
            .paragraph("""
            Imagine people taking turns pushing a merry-go-round. The more evenly they time their pushes, \
            the smoother it spins.
            """),
            .figure(.multiCylinder, caption: """
            Switch between one cylinder and all four to compare them. One gives a single big push, then a \
            long wait. Four take turns, so there's always a push on the way.
            """),
            .paragraph("Cars are often described by how many cylinders they have. These are the most common:"),
            .bullets([
                "**4-cylinder** — Common in everyday cars. Often balances fuel savings, cost and performance.",
                "**6-cylinder** — Typically smoother. Common in larger vehicles and performance cars.",
                "**8-cylinder** — Often found in trucks, larger SUVs and high-performance cars.",
            ]),
            .paragraph("""
            More cylinders don't always mean more power. Engine size, turbochargers and other design choices \
            also make a difference.
            """),
            .diveDeeper("Whose turn is it?", [
                .bullets([
                    """
                    **Firing order** — This engine fires 1, 3, 4, 2, which is common in four-cylinder cars. \
                    One cylinder fires every half turn of the crankshaft.
                    """,
                    """
                    **Flywheel** — A heavy spinning part that keeps the crankshaft turning between pushes. \
                    Most automatics use a lighter part called a flexplate instead.
                    """,
                ]),
            ]),

            .heading("Why this matters to you"),
            .paragraph("""
            Your engine's parts work together at high speeds and temperatures. A few basic maintenance \
            habits can help keep them running smoothly.
            """),
            .bullets([
                "**Engine oil** — Keeps moving parts slippery, which reduces friction and wear.",
                "**Engine air filter** — Keeps dirt and debris out of your engine.",
                "**Coolant** — Helps prevent your engine from overheating.",
                "**Spark plugs** — Create the spark that lights the air and fuel.",
                "**Timing belt or chain** — Keeps the pistons and valves moving in sync.",
            ]),
            .paragraph("""
            Follow the maintenance schedule in your owner's manual. It can help you avoid expensive repairs \
            and extend the life of your engine.
            """),
            .callout("""
            If your engine shakes and the check-engine light is flashing, a cylinder may be missing its turn. \
            This is called a misfire. Ease off the gas and get it checked right away, because it can damage \
            other parts.
            """),
        ]
    )

    static let oilChange = InteractiveLesson(
        id: "oil-change",
        title: "Why change your oil?",
        subtitle: "An oil change replaces worn-out oil so it can keep protecting your engine.",
        readTimeMinutes: 2,
        blocks: [
            // The figure explains each view itself.
            .figure(.oilChange, caption: ""),
            .carStatus(topicId: "oil"),

            .heading("At the shop"),
            .paragraph("Ask: **“What’s the total with parts, labor and fees?”**"),
            .questions([
                LessonQuestion(
                    question: "What am I paying for?",
                    answer: "Usually fresh oil, a new oil filter and the labor. Ask for a price breakdown before approving any extra work."
                ),
                LessonQuestion(
                    question: "Do I need a new air filter?",
                    answer: """
                    An oil change normally includes an oil filter. The engine and cabin air filters are separate. \
                    Ask to see their condition before paying for either.
                    """,
                    lastDoneTopicId: "cabin-filter"
                ),
                LessonQuestion(
                    question: "Do I need an engine flush?",
                    answer: """
                    A flush is an extra cleaning service, and most cars don’t need one. Check whether your owner’s \
                    manual calls for it, then ask what problem it would solve and what it costs.
                    """
                ),
            ]),

            .heading("Common questions"),
            .questions([
                LessonQuestion(
                    question: "Can I just add more oil?",
                    answer: "A top-off replaces missing oil. It leaves the used oil behind. Check the dipstick and only add oil if the level is low."
                ),
                LessonQuestion(
                    question: "Does low oil life mean I’m running low?",
                    answer: """
                    No. The oil life percentage on your dashboard tells you an oil change is coming up. Check the \
                    dipstick to see how much oil is in the engine.
                    """
                ),
                LessonQuestion(
                    question: "Do I need full synthetic oil?",
                    answer: """
                    It depends on your car. Your owner’s manual lists the thickness, such as 0W-20, and the \
                    specification the oil must meet. Ask for oil that matches both and compare the prices.
                    """
                ),
                LessonQuestion(
                    question: "How do I compare prices?",
                    answer: "Ask two shops for an itemized total for the same oil, filter, labor and fees. Have them list any extra work separately."
                ),
            ]),
        ],
        shortcutHeading: "At the shop"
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
            .figure(.brakeSystem, caption: "Press the pedal and watch the fluid darken as the pressure travels toward the wheel."),
            .paragraph("The harder you press the pedal, the more pressure builds throughout the system."),
            .heading("Why use fluid?"),
            .paragraph("""
            Brake fluid barely squashes. Push on it at one end and it pushes straight back out at the \
            other, almost instantly.
            """),
            .paragraph("""
            The clever part is size. Your pedal pushes a **narrow** piston. At the wheel, the same \
            fluid pushes a **wide** one, which gives it more surface to push on. That turns a light \
            press into a powerful squeeze.
            """),
            .figure(.hydraulicLeverage, caption: """
            The circles show each piston face-on, and every dot is one equal push from the fluid. The \
            wide piston has room for nine of them, so it pushes nine times harder.
            """),
            .heading("What actually slows the wheels?"),
            .paragraph("Look through the spokes of your wheels. That large, circular metal disc is called a rotor."),
            .figure(.caliperClamp, caption: """
            Released, there's a hair's gap between each pad and the disc. Pressed, fluid pushes the \
            piston out and both pads grip the disc from either side.
            """),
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

    static let suspension = InteractiveLesson(
        id: "suspension-basics",
        title: "How suspension works",
        subtitle: "Roads are never perfectly smooth, yet your car glides over bumps instead of jolting you. Here's why.",
        readTimeMinutes: 2,
        blocks: [
            .paragraph("""
            Between each wheel and the body of your car sits a **spring** and a **shock absorber**. \
            Together they let the wheel follow the road while the body stays calm.
            """),
            .bullets([
                "The **spring** soaks up the bump by squashing, then pushes back.",
                "On its own, a spring keeps bouncing long after the bump has passed.",
                "The **shock absorber** slows that bounce down, turning the movement into heat.",
                "The **control arm** connects the wheel to the car and guides it as it moves up and down.",
            ]),
            .heading("Take a closer look"),
            .figure(.suspensionAssembly3D, caption: """
            A front wheel's suspension, with the car's body cut away. Turn it with one finger and pinch \
            to zoom. Then hit a bump with healthy and worn shocks and watch how the car settles.
            """),
            .heading("See the difference"),
            .figure(.suspensionComparison, caption: """
            Both cars hit the same bump. With only springs, the car keeps bouncing. Add shock \
            absorbers and it settles almost straight away.
            """),
            .callout("""
            If your car keeps bouncing after a bump, nose-dives when you brake, or one corner sits \
            lower than the others, your shock absorbers or springs may be worn. Get them checked.
            """),
        ]
    )

    static let battery = InteractiveLesson(
        id: "battery-basics",
        title: "How your battery works",
        subtitle: "It starts your engine, then your engine fills it back up. Here's how, and why it wears out.",
        readTimeMinutes: 2,
        blocks: [
            .paragraph("""
            Your car's battery stores power. Its biggest job lasts only a second or two: giving the \
            **starter** a huge burst of power to get the engine turning.
            """),
            .bullets([
                "With the engine off, the **battery** runs things like the lights and radio.",
                "With the engine on, the **alternator** powers the car and refills the battery.",
                "The **fuse box** shares that power out and protects the wires.",
            ]),
            .heading("Take a closer look"),
            .figure(.battery3D, caption: """
            Turn it with one finger, pinch to zoom and tap a part to see what it does. Then switch to \
            Inside the battery to see the plates that make the power.
            """),
            .callout("""
            This shows a typical gas car. Yours may look different, and hybrids and electric cars work \
            differently. Never open a battery: the acid burns.
            """),
            .heading("Why it wears out"),
            .bullets([
                "**Heat** speeds up the wear inside, so batteries often don't last as long in hot places.",
                "**Short trips** use a big burst to start, then don't give the alternator time to put it back.",
                "**Sitting on low charge** lets a hard crust grow on the plates, so the battery holds less.",
                "**Shaking** knocks material off the plates. A battery that's held down firmly lasts longer.",
            ]),
            .heading("When to test it"),
            .paragraph("""
            Once your battery is **3 years old**, have it tested every year. Test it sooner if the engine \
            turns over slowly or the headlights look dim before you start the car.
            """),
        ],
        relatedSystemName: "Battery",
        relatedTitle: "Your car's battery",
        relatedSubtitle: "Warning signs, costs and care"
    )
}
