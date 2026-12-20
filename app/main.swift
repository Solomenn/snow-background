// 雪花 — 一个透明、鼠标可以点穿的全屏窗口，放在桌面壁纸上面、桌面图标和所有窗口后面，循环播放 snow.mp4 里的雪。
//
// snow.mp4 是黑底灰白雪的视频。每一帧这样变成"透明底的雪"：
//   视频里一个像素的亮度 v（0 到 1）→ 这个像素的不透明度 = v，颜色 = 白色。
//   黑色（v = 0）完全透明，雪越亮越不透明；叠到后面的背景上，效果是 v + 背景 × (1 − v)。
import AppKit
import AVFoundation
import CoreImage
import MetalKit

// 把一帧视频变成透明底的白色雪：颜色固定为白色，不透明度取视频的亮度（R 通道，视频是灰色，R = G = B）
func snowImage(from buffer: CVPixelBuffer) -> CIImage {
    let src = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    let m = CIFilter(name: "CIColorMatrix")!
    m.setValue(src, forKey: kCIInputImageKey)
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
    m.setValue(CIVector(x: 1, y: 0, z: 0, w: 0), forKey: "inputAVector")
    m.setValue(CIVector(x: 1, y: 1, z: 1, w: 0), forKey: "inputBiasVector")
    return m.outputImage!
}

// 把视频按"铺满屏幕、多出来的部分裁掉"的方式放大到 size 大小
func fill(_ image: CIImage, to size: CGSize) -> CIImage {
    let e = image.extent
    let s = max(size.width / e.width, size.height / e.height)
    let dx = (size.width - e.width * s) / 2, dy = (size.height - e.height * s) / 2
    return image.transformed(by: CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: dx, y: dy)))
}

// 有 Metal 显卡时用这个视图：每来一帧新视频，用显卡把雪画到窗口里
final class MetalSnowView: MTKView {
    var image: CIImage?
    let ci: CIContext
    let queue: MTLCommandQueue
    init(frame: NSRect, device: MTLDevice) {
        ci = CIContext(mtlDevice: device, options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        queue = device.makeCommandQueue()!
        super.init(frame: frame, device: device)
        framebufferOnly = false
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isPaused = true
        enableSetNeedsDisplay = true
        layer?.isOpaque = false
    }
    required init(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        guard let image = image, let drawable = currentDrawable,
              let cb = queue.makeCommandBuffer() else { return }
        let size = drawableSize
        ci.render(fill(image, to: size), to: drawable.texture, commandBuffer: cb,
                  bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpaceCreateDeviceRGB())
        cb.present(drawable)
        cb.commit()
    }
}

// 没有 Metal 显卡时的备用视图：把雪画成一张图片放进图层
final class ImageSnowView: NSView {
    let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    var image: CIImage? { didSet { redraw() } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.contentsGravity = .resize
    }
    required init?(coder: NSCoder) { fatalError() }
    func redraw() {
        guard let image = image else { return }
        let px = convertToBacking(bounds).size
        let filled = fill(image, to: px)
        layer?.contents = ci.createCGImage(filled, from: CGRect(origin: .zero, size: px),
                                           format: .BGRA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    var player: AVPlayer!
    var output: AVPlayerItemVideoOutput!
    var timer: Timer?
    var statusItem: NSStatusItem!
    let device = MTLCreateSystemDefaultDevice()

    func applicationDidFinishLaunching(_ note: Notification) {
        // 菜单栏上一个雪花图标，点开只有"退出"
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "雪花")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        // 打开 App 包里的 snow.mp4，静音，播完从头再播
        let url = Bundle.main.url(forResource: "snow", withExtension: "mp4")!
        let item = AVPlayerItem(url: url)
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(output)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.player.seek(to: .zero)
            self?.player.play()
        }

        makeWindows()
        // 接上或拔掉显示器、改分辨率时，按新的屏幕重新开窗口
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.makeWindows()
        }

        player.play()
        // 每秒 60 次检查：视频有新的一帧，就把它变成雪，交给每个窗口去画
        timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    // 每块屏幕开一个窗口：无边框、透明、鼠标点穿，层级 = 桌面壁纸那一层 + 1（在壁纸上面，在桌面图标和所有窗口下面），所有桌面空间都显示
    func makeWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            let frame = NSRect(origin: .zero, size: screen.frame.size)
            if let device = device {
                w.contentView = MetalSnowView(frame: frame, device: device)
            } else {
                w.contentView = ImageSnowView(frame: frame)
            }
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            return w
        }
    }

    func tick() {
        let t = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: t),
              let buffer = output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { return }
        let snow = snowImage(from: buffer)
        for w in windows {
            if let v = w.contentView as? MetalSnowView { v.image = snow; v.needsDisplay = true }
            if let v = w.contentView as? ImageSnowView { v.image = snow }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // 不在程序坞显示图标，只在菜单栏
app.run()
