import AppKit
extension AppDelegate {
    func testMotion() {
        var at: Double = 0
        func step(_ wait: Double, _ name: String, _ f: @escaping () -> Void) {
            at += wait
            DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                let a = Date().timeIntervalSince1970
                f()
                print("MARK \(Int(a * 1000)) \(name) 用时毫秒 \(Int((Date().timeIntervalSince1970 - a) * 1000))")
            }
        }
        func style(_ s: String) { let i = NSMenuItem(); i.representedObject = s; pickStyle(i) }
        print("减弱动态效果 \(Motion.off)")
        func report(_ name: String) {
            step(0.5, name) {
                let v = self.windows.first!.contentView as? LimeSnowView
                let on = v?.flakes.filter { $0.y > 0 && $0.y < v!.bounds.height }.count ?? -1
                print("数 \(name) 共走 \(testSteps) 步 屏幕里 \(on) 片 透明度 \(self.windows.first!.alphaValue) 露出来 \(self.windows.first!.occlusionState.contains(.visible)) 图层 \(v?.layer?.sublayers?.count ?? -1) 大小 \(v?.bounds.size ?? .zero) 旧窗口 \(self.leaving.count)")
            }
        }
        step(2, "lime") { style("lime") }
        for i in 1...6 { step(1.5, "t\(i)") {}; report("r\(i)") }
        step(1, "ontop") { self.toggleOnTop(NSMenuItem()) }
        for i in 7...8 { step(1.5, "t\(i)") {}; report("r\(i)") }
        step(1, "back") { self.toggleOnTop(NSMenuItem()) }
        step(2, "video") { style("video") }
        step(4, "bing") { self.wall.setSource("bing") }
        step(9, "next") { self.wall.next() }
        step(5, "gallery") { self.openGallery() }
        step(6, "border") { print("数 存之前：\(self.libraryMenu().items[0].title)"); self.saveCurrentWall(); print("数 存之后：\(self.libraryMenu().items[0].title)") }
        step(3, "library") { self.gallery!.tabs.selectedSegment = 2; self.gallery!.switchPage() }
        func key(_ c: String, _ code: UInt16) {
            let w = NSApp.keyWindow
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w?.windowNumber ?? 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!
            NSApp.sendEvent(e)
        }
        step(3, "close") { key("w", 13); print("数 按 ⌘W 后窗口还开着吗：\(self.gallery!.window!.isVisible)") }
        step(2, "paste") {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("test-key-123", forType: .string)
            let t = Timer(timeInterval: 1.5, repeats: false) { _ in key("v", 9) }
            RunLoop.main.add(t, forMode: .common)
            let t2 = Timer(timeInterval: 2.5, repeats: false) { _ in NSApp.stopModal(withCode: .alertFirstButtonReturn) }
            RunLoop.main.add(t2, forMode: .common)
            print("数 ⌘V 粘贴进输入框得到：\(self.ask("Unsplash Access Key", "测试", "") ?? "nil")")
        }
        step(4, "end") {}
    }
}

var testSteps = 0
var awake: NSObjectProtocol?
