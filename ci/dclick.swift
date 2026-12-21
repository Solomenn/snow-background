// 测试用：在屏幕左下角附近（离左边 60、离底边 200，左上角为原点换算）双击鼠标左键，模拟用户双击桌面空白处
// 用法：dclick；打印双击的位置
import Cocoa

let h = NSScreen.screens.first!.frame.height
let p = CGPoint(x: 60, y: h - 200)
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
usleep(200_000)
for n in 1...2 {
    for t in [CGEventType.leftMouseDown, .leftMouseUp] {
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
        e?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}
print("double-clicked at \(p)")
