import Foundation

// MARK: - Learn search
//
// Searches the full text of every guide — lessons, car systems and articles —
// not just titles, so a part name like "piston" finds the engine guides.

struct LearnSearchResult: Identifiable {
    let route: LearnRoute
    let kind: String
    let title: String
    let iconName: String
    /// The passage that matched, or the guide's description when the title did.
    let snippet: String

    var id: LearnRoute { route }
}

struct LearnSearchIndex {
    private struct Passage {
        let text: String
        let words: [String]
        /// How much a match here counts: title > part name or heading > body.
        let weight: Int

        init(_ text: String, _ weight: Int) {
            self.text = text.replacingOccurrences(of: "**", with: "")
            self.words = LearnSearchIndex.words(in: self.text)
            self.weight = weight
        }

        func contains(_ term: String) -> Bool {
            // Very short terms ("ac") must be a whole word, or they match everything.
            words.contains { term.count <= 2 ? $0 == term : $0.hasPrefix(term) }
        }
    }

    private struct Document {
        let route: LearnRoute
        let kind: String
        let title: String
        let iconName: String
        let summary: String
        let passages: [Passage]
        /// Nudges fuller guides above short ones that match about as well.
        var bonus = 0
    }

    private let documents: [Document]

    init(lessons: [InteractiveLesson], systems: [CarSystem], articles: [LearningArticle]) {
        let lessonDocuments = lessons.map { lesson in
            Document(
                route: .lesson(lesson), kind: "Interactive lesson", title: lesson.title,
                iconName: "hand.draw", summary: lesson.subtitle,
                passages: [Passage(lesson.title, 10), Passage(lesson.subtitle, 2)]
                    + lesson.blocks.flatMap { Self.passages($0) },
                bonus: 20
            )
        }

        let systemDocuments = systems.map { system in
            var passages = [Passage(system.name, 10), Passage(system.description, 2), Passage(system.overview, 1)]
            passages += system.components.flatMap { [Passage($0.name, 5), Passage("\($0.name): \($0.description)", 3)] }
            passages += system.commonIssues.flatMap { issue in
                [Passage(issue.name, 4)]
                    + (issue.symptoms + issue.causes).map { Passage($0, 2) }
            }
            passages += (system.howItWorks + system.serviceSchedule).map { Passage($0, 1) }
            return Document(
                route: .system(system), kind: "System guide", title: system.name,
                iconName: system.iconName, summary: system.description, passages: passages
            )
        }

        let articleDocuments = articles.map { article in
            Document(
                route: .article(article), kind: "Article · \(article.readTimeMinutes) min",
                title: article.title, iconName: "doc.text", summary: article.description,
                passages: [Passage(article.title, 10), Passage(article.description, 2)]
                    + article.sections.flatMap { [Passage($0.heading, 4), Passage($0.body, 1)] }
            )
        }

        documents = lessonDocuments + systemDocuments + articleDocuments
    }

    /// Guides that mention every word of the query, best match first.
    func results(for query: String) -> [LearnSearchResult] {
        let terms = Self.terms(in: query)
        guard !terms.isEmpty else { return [] }

        let scored: [(score: Int, result: LearnSearchResult)] = documents.compactMap { document in
            var score = document.bonus
            for term in terms {
                let matches = document.passages.filter { $0.contains(term) }
                guard let best = matches.map(\.weight).max() else { return nil }
                // Guides that keep coming back to a word rank above passing mentions.
                score += best * 10 + min(matches.count * 3, 60)
            }

            let titleMatches = terms.allSatisfy(document.passages[0].contains)
            // The passage covering the most words, preferring full sentences over labels.
            let passage = document.passages.dropFirst().max { a, b in
                let hitsA = terms.filter(a.contains).count
                let hitsB = terms.filter(b.contains).count
                return (hitsA, min(a.words.count, 8), a.weight) < (hitsB, min(b.words.count, 8), b.weight)
            }
            let snippet = titleMatches ? document.summary : passage?.text ?? document.summary

            return (score, LearnSearchResult(
                route: document.route, kind: document.kind, title: document.title,
                iconName: document.iconName, snippet: snippet
            ))
        }

        return scored.enumerated()
            .sorted { ($0.element.score, $1.offset) > ($1.element.score, $0.offset) }
            .map(\.element.result)
    }

    // MARK: Text handling

    private static func passages(_ block: LessonBlock) -> [Passage] {
        switch block {
        case .heading(let text), .subheading(let text): return [Passage(text, 4)]
        case .paragraph(let text), .callout(let text): return [Passage(text, 1)]
        case .figure(_, let caption): return [Passage(caption, 1)]
        case .bullets(let items), .numbered(let items): return items.map { Passage($0, 1) }
        case .questions(let items): return items.flatMap { [Passage($0.question, 3), Passage($0.answer, 1)] }
        case .carStatus: return []
        case .diveDeeper(let title, let blocks): return [Passage(title, 3)] + blocks.flatMap { passages($0) }
        }
    }

    /// Filler in questions like "What does a timing belt do?".
    private static let fillerWords: Set<String> = [
        "a", "an", "and", "are", "can", "car", "do", "doe", "for", "how", "i", "in", "is", "it",
        "my", "of", "on", "should", "the", "to", "what", "when", "why", "with", "work", "your",
    ]

    private static func terms(in query: String) -> [String] {
        let all = words(in: query)
        let meaningful = all.filter { !fillerWords.contains($0) }
        return meaningful.isEmpty ? all : meaningful
    }

    /// Lowercased, accent-free words with plurals trimmed, so "batteries" finds "battery".
    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map { word in
                if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
                if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { return String(word.dropLast()) }
                return String(word)
            }
    }
}
