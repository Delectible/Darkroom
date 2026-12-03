import SwiftUI

@main
struct LabApp: App {
  var body: some Scene {
    WindowGroup {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(labSymbols, id: \.self) { name in
          HStack(spacing: 14) {
            Image(name).font(.system(size: 17))
            Image(name).font(.system(size: 34, weight: .semibold))
            Image(name).imageScale(.large).font(.system(size: 34, weight: .black))
            Label(name, image: name)
          }
        }
        HStack { Image(systemName: "camera.aperture").font(.system(size: 34)); Text("system") }
      }
      .padding()
    }
  }
}
