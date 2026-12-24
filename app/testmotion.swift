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
        step(1, "bing") { self.wall.setSource("bing") }
        step(14, "next") { self.wall.next() }
        step(9, "lime") { style("lime") }
        step(7, "ontop") { self.toggleOnTop(NSMenuItem()) }
        step(3, "video") { style("video") }
        step(3, "gallery") { self.openGallery() }
        step(6, "hover") { (self.gallery!.grid.subviews[0].subviews[0] as! ThumbView).hover(true) }
        step(3, "save") { self.gallery!.download(index: 4, thenSet: true) }
        step(6, "fav") { self.gallery!.tabs.selectedSegment = 2; self.gallery!.switchPage() }
        step(3, "bingpage") { self.gallery!.tabs.selectedSegment = 0; self.gallery!.switchPage() }
        step(4, "end") {}
    }
}
