import Foundation

/// Reads a receipt with OpenAI when it may, and with the phone when it may not or can't.
nonisolated enum ReceiptService {

    /// Reads a visit's pages. nil when it can't right now.
    typealias OpenAI = @Sendable (_ pages: [Data]) async throws -> ReceiptAnswer?

    /// Pass no `openAI` to keep everything on the phone. Gives nil if nothing could be read.
    static func read(
        _ source: ReceiptReader.Source, car: ReceiptCar, openAI: OpenAI?, patience: Duration = .seconds(20)
    ) async -> ReceiptReader.Result? {
        // Both start at once, so there's no second wait when OpenAI can't be reached.
        let draft = Task { try await ReceiptReader.draft(of: source) }
        let phone = Task { try await ReceiptReader.finish(draft.value) }
        return await withTaskCancellationHandler {
            if let openAI, let answer = await ask(openAI, about: source, patience: patience) {
                phone.cancel()
                var result = answer.result(checkedAgainst: try? await draft.value.result)
                result.doubts = ReceiptCheck.doubts(in: result, answer: answer, car: car)
                return result
            }
            guard var result = try? await phone.value else { return nil }
            result.doubts = ReceiptCheck.doubts(in: result, answer: nil, car: car)
            if openAI != nil { result.doubts.reader = "OpenAI wasn’t available, so your iPhone read this. Check everything before saving." }
            return result
        } onCancel: {
            draft.cancel()
            phone.cancel()
        }
    }

    private static func ask(_ openAI: @escaping OpenAI, about source: ReceiptReader.Source, patience: Duration) async -> ReceiptAnswer? {
        await withTaskGroup(of: ReceiptAnswer?.self) { group in
            group.addTask {
                let pages = await ReceiptPage.jpegs(of: source)
                return pages.isEmpty ? nil : try? await openAI(pages)
            }
            group.addTask {
                try? await Task.sleep(for: patience)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
