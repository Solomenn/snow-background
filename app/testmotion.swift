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
        step(5, "fast") { for _ in 0..<220 { (self.windows.first!.contentView as? LimeSnowView)?.step() } }
        step(4, "see") {}
        step(2, "paste") {
            func later(_ s: Double, _ f: @escaping () -> Void) { RunLoop.main.add(Timer(timeInterval: s, repeats: false) { _ in f() }, forMode: .common) }
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("test-key-123", forType: .string)
            later(0.2) { let a = Date(); let v = self.ask("Unsplash Access Key", "测试", ""); print("数 ⌘V 粘贴进输入框得到：\(v ?? "nil") 用时 \(Date().timeIntervalSince(a))") }
            func state(_ n: String) {
                let w = NSApp.modalWindow
                print("数 \(n)：App 在最前 \(NSApp.isActive)，输入框窗口开着 \(w?.isVisible ?? false)，是键盘窗口 \(w?.isKeyWindow ?? false)，光标在 \(w?.firstResponder.map { String(describing: type(of: $0)) } ?? "无")，字 \((w?.firstResponder as? NSText)?.string ?? "-")")
            }
            func cmd(_ c: String, _ code: UInt16) {
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: NSApp.modalWindow?.windowNumber ?? 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code)!
                NSApp.sendEvent(e)
            }
            var ready = 0
            let t = Timer(timeInterval: 0.5, repeats: true) { t in
                guard let w = NSApp.modalWindow, w.isVisible else { return }
                ready += 1
                if ready == 6 { state("打开 3 秒后"); if !w.isKeyWindow { NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) } }
                if ready == 10 { state("按 ⌘V 之前"); cmd("v", 9); state("按 ⌘V 之后") }
                if ready == 14 { let m = NSApp.mainMenu; NSApp.mainMenu = nil; cmd("v", 9); state("去掉菜单后再按一次 ⌘V"); NSApp.mainMenu = m }
                if ready == 18 { t.invalidate(); NSApp.stopModal(withCode: .alertFirstButtonReturn) }
            }
            RunLoop.main.add(t, forMode: .common)
        }
        step(30, "pasted") {}
        step(4, "end") {}
    }
}

var testSteps = 0
var awake: NSObjectProtocol?
