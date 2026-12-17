import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    // Wide enough to show the explorer beside the page, from the first launch.
    self.minSize = NSSize(width: 900, height: 540)
    windowFrame.size = NSSize(width: max(windowFrame.width, 900), height: max(windowFrame.height, 540))
    if let spec = ProcessInfo.processInfo.environment["KADRAN_SIZE"] {
      let p = spec.split(separator: "x").compactMap { Double($0) }
      if p.count == 2 { windowFrame = NSRect(x: 80, y: 80, width: p[0], height: p[1]) }
    }
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
    if let spec = ProcessInfo.processInfo.environment["KADRAN_SIZE"] {
      let p = spec.split(separator: "x").compactMap { Double($0) }
      if p.count == 2 {
        DispatchQueue.main.async { self.setContentSize(NSSize(width: p[0], height: p[1])); self.setFrameOrigin(NSPoint(x: 60, y: 60)) }
      }
    }
  }
}
