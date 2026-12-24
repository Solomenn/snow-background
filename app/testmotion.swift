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
        for k in 0...5 {
            step(3, "go\(k)") {
                trick = k
                if k == 0 {   // 原来的做法：没有淡入淡出
                    self.style = "lime"; self.makeWindows(); self.player.pause(); self.startTimer()
                } else { style("lime") }
            }
            step(2.5, "fix\(k)") {
                let w = self.windows.first!
                for _ in 0..<220 { (w.contentView as? LimeSnowView)?.step() }
                if k == 1 { w.orderFrontRegardless() }
                if k == 4 { w.contentView!.alphaValue = 0.99; w.contentView!.alphaValue = 1 }
                if k == 5 { self.applyLevel(w); w.orderFrontRegardless() }
            }
            step(5, "see\(k)") { print("数 做法 \(k)：屏幕里 \((self.windows.first!.contentView as! LimeSnowView).flakes.filter { $0.y > 0 && $0.y < 1080 }.count) 片，层级 \(self.windows.first!.level.rawValue)") }
            step(3, "off\(k)") { style("video") }
        }
        step(3, "bing") { self.wall.setSource("bing") }
        step(14, "next") { self.wall.next() }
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
            let t = Timer(timeInterval: 8, repeats: false) { _ in key("v", 9) }
            RunLoop.main.add(t, forMode: .common)
            let t2 = Timer(timeInterval: 11, repeats: false) { _ in NSApp.stopModal(withCode: .alertFirstButtonReturn) }
            RunLoop.main.add(t2, forMode: .common)
            print("数 ⌘V 粘贴进输入框得到：\(self.ask("Unsplash Access Key", "测试", "") ?? "nil")")
        }
        step(4, "end") {}
    }
}

var testSteps = 0
var trick = 0
var awake: NSObjectProtocol?
