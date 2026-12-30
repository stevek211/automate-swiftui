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
    /// A small bold label, e.g. the name of a part above its bullet points.
    case subheading(String)
    /// Bullet points. Paragraphs, lists and subheadings accept **bold** markdown.
    case bullets([String])
    case numbered([String])
    /// Optional extra detail, folded away under a "Dive deeper" row until it's tapped.
    /// Holds paragraphs and bullets.
    case diveDeeper(String, [LessonBlock])
}

enum LessonFigure: String {
    case crankSlider
    case cylinderCutaway
    case valveTiming
    case pressureVolume
    case multiCylinder
    case brakeAssembly3D
    case brakeSystem
    case hydraulicLeverage
    case caliperClamp
    case suspensionComparison
    case suspensionAssembly3D
    case battery3D
}
