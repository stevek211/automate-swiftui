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
    /// A heading in `blocks` that gets a shortcut in the top bar.
    var shortcutHeading: String? = nil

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
    /// Questions that open to show their answers.
    case questions([LessonQuestion])
    /// Where the selected car stands with one service, by `LearnTopic` id. Shows nothing
    /// when there's no car or the service isn't on its schedule.
    case carStatus(topicId: String)
}

struct LessonQuestion {
    let question: String
    let answer: String
    /// Adds when the selected car last had this service, by `LearnTopic` id, if it's logged.
    var lastDoneTopicId: String? = nil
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
    case oilChange
}
