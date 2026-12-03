import XCTest

final class LabUITests: XCTestCase {
  let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  var n = 0

  func shot(_ name: String) {
    n += 1
    let s = XCUIScreen.main.screenshot()
    let a = XCTAttachment(screenshot: s)
    a.name = String(format: "%02d-%@", n, name)
    a.lifetime = .keepAlways
    add(a)
    let dir = "/tmp/labshots"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(a.name!).png"))
  }

  func dump(_ name: String) {
    let text = sb.debugDescription
    try? text.write(toFile: "/tmp/labshots/\(name).txt", atomically: true, encoding: .utf8)
  }

  func openControlCenter() {
    let from = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.005))
    let to = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45))
    from.press(forDuration: 0.05, thenDragTo: to)
    sleep(2)
  }

  func testControls() {
    continueAfterFailure = true
    let app = XCUIApplication()
    app.launch()
    sleep(3)
    shot("app")
    XCUIDevice.shared.press(.home)
    sleep(2)
    openControlCenter()
    shot("cc")
    dump("cc")

    // Edit mode: the + at the top left, or a long press on empty space.
    let plus = sb.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'edit' OR label CONTAINS[c] 'add' OR identifier CONTAINS[c] 'edit' OR identifier CONTAINS[c] 'add'"))
    if plus.count > 0, plus.firstMatch.isHittable {
      plus.firstMatch.tap()
    } else {
      sb.coordinate(withNormalizedOffset: CGVector(dx: 0.11, dy: 0.065)).tap()
    }
    sleep(2)
    shot("edit")
    dump("edit")

    let add = sb.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add a Control' OR label CONTAINS[c] 'Add Control'"))
    if add.count > 0 {
      add.firstMatch.tap()
    } else {
      sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).tap()
    }
    sleep(3)
    shot("gallery")
    dump("gallery")

    let search = sb.searchFields.firstMatch
    if search.waitForExistence(timeout: 5) {
      search.tap()
      sleep(1)
      search.typeText("Lab")
      sleep(4)
      shot("search")
      dump("search")
      // Add each lab control that shows, reopening the gallery in between.
      for name in ["LabA now", "LabB image", "LabC system", "LabD draw", "LabE hier", "LabF three"] {
        let hit = sb.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch
        if hit.waitForExistence(timeout: 3), hit.isHittable {
          hit.tap()
          sleep(2)
          shot("added-\(name.prefix(4))")
          let again = sb.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add a Control' OR label CONTAINS[c] 'Add Control'"))
          if again.count > 0 { again.firstMatch.tap() } else { break }
          sleep(2)
          let s2 = sb.searchFields.firstMatch
          if s2.waitForExistence(timeout: 5) { s2.tap(); s2.typeText("Lab"); sleep(3) } else { break }
        }
      }
      shot("end")
      dump("end")
    }
  }
}
