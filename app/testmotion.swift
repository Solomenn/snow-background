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
        for i in 1...8 { step(1.5, "t\(i)") {}; report("r\(i)") }
        step(1, "ontop") { self.toggleOnTop(NSMenuItem()) }
        for i in 9...12 { step(1.5, "t\(i)") {}; report("r\(i)") }
        step(1, "awake") { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "x"); self.toggleOnTop(NSMenuItem()) }
        for i in 13...16 { step(1.5, "t\(i)") {}; report("r\(i)") }
        step(4, "end") {}
    }
}

var testSteps = 0
var awake: NSObjectProtocol?
