import AppIntents
import SwiftUI
import WidgetKit

struct ControlA: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.a") {
      ControlWidgetButton(action: OpenLabIntent()) {
        Label { Text("LabA now") } icon: { Image("Rabbit-eyeless") }
      }
    }.displayName("LabA now")
  }
}
struct ControlB: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.b") {
      ControlWidgetButton(action: OpenLabIntent()) { Label("LabB image", image: "Rabbit-classic") }
    }.displayName("LabB image")
  }
}
struct ControlC: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.c") {
      ControlWidgetButton(action: OpenLabIntent()) { Label("LabC system", systemImage: "camera.aperture") }
    }.displayName("LabC system")
  }
}
struct ControlD: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.d") {
      ControlWidgetButton(action: OpenLabIntent()) { Label("LabD draw", image: "rabbit.draw") }
    }.displayName("LabD draw")
  }
}
struct ControlE: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.e") {
      ControlWidgetButton(action: OpenLabIntent()) { Label("LabE hier", image: "rabbit.hier") }
    }.displayName("LabE hier")
  }
}
struct ControlF: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "lab.f") {
      ControlWidgetButton(action: OpenLabIntent()) { Label("LabF three", image: "rabbit.three") }
    }.displayName("LabF three")
  }
}

struct LabEntry: TimelineEntry { let date: Date }
struct LabProvider: TimelineProvider {
  func placeholder(in context: Context) -> LabEntry { LabEntry(date: .now) }
  func getSnapshot(in context: Context, completion: @escaping (LabEntry) -> Void) { completion(LabEntry(date: .now)) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<LabEntry>) -> Void) {
    completion(Timeline(entries: [LabEntry(date: .now)], policy: .never))
  }
}
struct LabWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "lab.widget", provider: LabProvider()) { _ in
      Image("Rabbit-eyeless").containerBackground(for: .widget) { Color.white }
    }.configurationDisplayName("Lab")
  }
}

@main
struct LabWidgets: WidgetBundle {
  var body: some Widget {
    LabWidget()
    ControlA()
    ControlB()
    ControlC()
    ControlD()
    ControlE()
    ControlF()
  }
}
