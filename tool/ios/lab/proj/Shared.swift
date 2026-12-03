import AppIntents

struct OpenLabIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Lab"
  static let openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult { .result() }
}

let labSymbols = ["Rabbit-eyeless", "Rabbit-classic", "rabbit.draw", "rabbit.hier", "rabbit.three"]
