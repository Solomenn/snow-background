// 动画：换壁纸、换雪、"每日壁纸"窗口里用到的动画都写在这里
//   系统设置 → 辅助功能 → 显示 → "减弱动态效果"打开了 → 不放动画，直接变成最后的样子
import AppKit
import ImageIO

enum Motion {
    static var off: Bool { ProcessInfo.processInfo.environment["SNOW_TEST"] == nil && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    // 开头快、越到后面越慢，停下来的时候很轻
    static let out = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    // 开头慢、中间快、结尾慢，用在淡入淡出上
    static let soft = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.25, 1)

    // 把 windows 里每个窗口的画面（contentView）的不透明度在 seconds 秒内变成 alpha，变完后调用 done
    //   不改窗口自己的不透明度：窗口从全透明开始淡入时，青柠起始页的雪会一直不显示
    static func fade(_ windows: [NSWindow], to alpha: CGFloat, _ seconds: Double, done: @escaping () -> Void = {}) {
        let views = windows.compactMap { $0.contentView }
        if off || views.isEmpty { views.forEach { $0.alphaValue = alpha }; done(); return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = seconds
            c.timingFunction = soft
            views.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    // 图层的一个属性从 from 变到它现在的值：key 是属性名（例："opacity"），delay 是等几秒再开始（等的时候停在 from）
    static func enter(_ layer: CALayer?, _ key: String, from: Any, to: Any, _ seconds: Double, delay: Double = 0) {
        guard !off, let layer = layer else { return }
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = to
        a.duration = seconds
        a.timingFunction = out
        a.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        a.fillMode = .backwards
        layer.add(a, forKey: "enter-" + key)
    }

    // 以 view 的中心为准，放大或缩小到 s 倍的变形
    static func scaled(_ view: NSView, _ s: CGFloat) -> CATransform3D {
        let l = view.layer!
        let x = (0.5 - l.anchorPoint.x) * view.bounds.width, y = (0.5 - l.anchorPoint.y) * view.bounds.height
        return CATransform3DScale(CATransform3DMakeTranslation(x * (1 - s), y * (1 - s), 0), s, s, 1)
    }

    // 弹一下：view 从 from 倍大小弹到原来的大小
    static func pop(_ view: NSView, from: CGFloat) {
        guard !off, let layer = view.layer else { return }
        let a = CASpringAnimation(keyPath: "transform")
        a.fromValue = scaled(view, from)
        a.toValue = CATransform3DIdentity
        a.mass = 1
        a.stiffness = 320
        a.damping = 17
        a.duration = a.settlingDuration
        layer.add(a, forKey: "press")
    }
}

// 换壁纸时的融合：在一块屏幕的壁纸上面盖一个窗口，窗口里是旧壁纸；下面换好新壁纸后，这个窗口慢慢变透明，然后关掉
//   窗口在桌面壁纸那一层：在雪、桌面图标和所有窗口下面，鼠标点得穿
enum WallpaperFade {
    private static var covers: [(screen: CGRect, window: NSWindow)] = []

    // 给 screen 换壁纸之前调用：读出它现在的壁纸盖在上面；旧壁纸读不出来、和 new 是同一张、或者不是铺满屏幕的 → 不盖，直接换
    static func cover(_ screen: NSScreen, changingTo new: URL) {
        let ws = NSWorkspace.shared
        guard !Motion.off, let old = ws.desktopImageURL(for: screen), old.path != new.path else { return }
        let opt = ws.desktopImageOptions(for: screen) ?? [:]
        if let s = opt[.imageScaling] as? UInt, s != NSImageScaling.scaleProportionallyUpOrDown.rawValue { return }
        if let c = opt[.allowClipping] as? Bool, !c { return }
        // 一个文件里有好几张图（macOS 会按时间换的动态壁纸）→ 不知道现在显示的是哪一张，不盖
        let px = max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor
        guard let src = CGImageSourceCreateWithURL(old as CFURL, nil), CGImageSourceGetCount(src) == 1,
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: px * 1.25,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return }
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.animationBehavior = .none
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        w.collectionBehavior = [.stationary, .ignoresCycle]
        let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.wantsLayer = true
        v.layer?.contentsGravity = .resizeAspectFill
        v.layer?.masksToBounds = true
        v.layer?.contents = cg
        w.contentView = v
        w.setFrame(screen.frame, display: true)
        // 上一次的融合还没放完又换了一张 → 新盖的窗口放在上一个窗口下面，两层依次变透明
        if let last = covers.last(where: { $0.screen == screen.frame }) { w.order(.below, relativeTo: last.window.windowNumber) } else { w.orderFrontRegardless() }
        CATransaction.flush()
        covers.append((screen.frame, w))
        // macOS 换好新壁纸要一点时间，先盖住 0.6 秒，再用 1.2 秒变透明
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            Motion.fade([w], to: 0, 1.2) {
                w.orderOut(nil)
                covers.removeAll { $0.window === w }
            }
        }
    }
}

// "每日壁纸"窗口里的图标按钮：鼠标移上去 → 后面淡淡出现一个圆；按下 → 缩小一点；松开 → 弹回来
final class IconButton: NSButton {
    private let glow = CALayer()
    // 按钮放进窗口时调用：在按钮后面放好那个圆（先看不见），开始留意鼠标进出
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, glow.superlayer == nil, let layer = layer else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        glow.frame = bounds.insetBy(dx: -2, dy: -2)
        glow.cornerRadius = glow.bounds.height / 2
        glow.opacity = 0
        glow.zPosition = -1
        layer.masksToBounds = false
        layer.insertSublayer(glow, at: 0)
    }
    func hover(_ on: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance { glow.backgroundColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(Motion.off)
        CATransaction.setAnimationDuration(0.18)
        glow.opacity = on ? 1 : 0
        CATransaction.commit()
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    // super.mouseDown 会一直等到松开鼠标才返回
    override func mouseDown(with event: NSEvent) {
        if !Motion.off, let layer = layer {
            let a = CABasicAnimation(keyPath: "transform")
            a.toValue = Motion.scaled(self, 0.84)
            a.duration = 0.1
            a.timingFunction = Motion.out
            a.fillMode = .forwards
            a.isRemovedOnCompletion = false
            layer.add(a, forKey: "press")
        }
        super.mouseDown(with: event)
        layer?.removeAnimation(forKey: "press")
        Motion.pop(self, from: 0.84)
    }
    // 正在存原图：按钮一明一暗，直到这一格重新画
    func breathe() {
        guard !Motion.off else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1
        a.toValue = 0.3
        a.duration = 0.6
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(a, forKey: "breathe")
    }
}

// "每日壁纸"窗口里的缩略图：铺满圆角框；鼠标移上去 → 图片在框里慢慢放大一点，移开 → 慢慢缩回去
final class ThumbView: NSView {
    private let pic = CALayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        pic.frame = bounds
        pic.contentsGravity = .resizeAspectFill
        pic.masksToBounds = true
        layer?.addSublayer(pic)
    }
    required init?(coder: NSCoder) { fatalError() }
    // 缩略图放进窗口时调用：开始留意鼠标进出；鼠标本来就停在上面（例：点了下载，格子重画）→ 直接是放大的样子
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let w = window, trackingAreas.isEmpty else { return }
        let inside = w.isKeyWindow && visibleRect.contains(convert(w.mouseLocationOutsideOfEventStream, from: nil))
        var o: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect]
        if inside { o.insert(.assumeInside) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: o, owner: self))
        if inside && !Motion.off {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pic.transform = CATransform3DMakeScale(1.06, 1.06, 1)
            CATransaction.commit()
        }
    }
    // 放上图片；fade = true → 淡入
    func show(_ image: NSImage?, fade: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pic.contents = image
        CATransaction.commit()
        if fade { Motion.enter(pic, "opacity", from: 0, to: 1, 0.4) }
    }
    func hover(_ on: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(Motion.off)
        CATransaction.setAnimationDuration(on ? 0.7 : 0.5)
        CATransaction.setAnimationTimingFunction(Motion.out)
        pic.transform = on ? CATransform3DMakeScale(1.06, 1.06, 1) : CATransform3DIdentity
        CATransaction.commit()
    }
    override func mouseEntered(with event: NSEvent) { if !Motion.off { hover(true) } }
    override func mouseExited(with event: NSEvent) { hover(false) }
}
