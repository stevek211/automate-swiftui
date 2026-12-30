import FoundationModels

enum ReceiptModelStatus {
    static var current: SystemLanguageModel.Availability { SystemLanguageModel.default.availability }
}
