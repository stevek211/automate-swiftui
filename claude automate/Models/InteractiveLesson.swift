import Foundation

/// A Learn lesson made of text interleaved with live, interactive figures.
struct InteractiveLesson: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let readTimeMinutes: Int
    let blocks: [LessonBlock]
    /// The `CarSystem` the closing link card opens, plus that card's text.
    var relatedSystemName: String? = nil
    var relatedTitle: String = ""
    var relatedSubtitle: String = ""

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum LessonBlock {
    case heading(String)
    case paragraph(String)
    case figure(LessonFigure, caption: String)
    case callout(String)
}

enum LessonFigure: String {
    case crankSlider
    case cylinderCutaway
    case valveTiming
    case pressureVolume
    case multiCylinder
    case brakeAssembly3D
}
