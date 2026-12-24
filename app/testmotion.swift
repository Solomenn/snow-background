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
        func slow(_ k: Float) { self.gallery!.window!.contentView!.layer!.speed = k }
        step(2, "lime") { style("lime") }
        step(8, "video") { style("video") }
        step(3, "gallery") { self.openGallery() }
        step(6, "fav") { slow(0.2); self.gallery!.tabs.selectedSegment = 2; self.gallery!.switchPage() }
        step(4, "bingpage") { self.gallery!.tabs.selectedSegment = 0; self.gallery!.switchPage() }
        step(6, "hover") { (self.gallery!.grid.subviews[0].subviews[0] as! ThumbView).hover(true) }
        step(5, "save") { self.gallery!.download(index: 4, thenSet: true) }
        step(3, "saved") {}
        step(3, "glow") { (self.gallery!.grid.subviews[2].subviews[3] as! IconButton).hover(true) }
        step(4, "end") {}
    }
}
