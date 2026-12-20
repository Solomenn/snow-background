// 雪花 — 一个透明、鼠标可以点穿的全屏窗口，循环播放 snow.mp4 里的雪。
// 默认放在桌面壁纸上面、桌面图标和所有窗口后面；菜单栏雪花图标里可以改成"显示在所有窗口前面"，也可以调雪的亮度。
//
// snow.mp4 是黑底灰白雪的视频。每一帧这样变成"透明底的雪"：
//   视频里一个像素的亮度 v（0 到 1）→ 这个像素的不透明度 a = min(1, v × 亮度倍数)，颜色 = 白色。
//   黑色（v = 0）完全透明，雪越亮越不透明；叠到后面的背景上，效果是 a + 背景 × (1 − a)。
//   亮度倍数在菜单栏的滑块里调，范围 1 到 5，默认 2。
import AppKit
import AVFoundation
import CoreImage
import MetalKit

// 把一帧视频变成透明底的白色雪：颜色固定为白色，不透明度 = 视频的亮度（R 通道，视频是灰色，R = G = B）× gain，超过 1 的按 1 算
func snowImage(from buffer: CVPixelBuffer, gain: Double) -> CIImage {
    let src = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    let m = CIFilter(name: "CIColorMatrix")!
    m.setValue(src, forKey: kCIInputImageKey)
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
    m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
    m.setValue(CIVector(x: CGFloat(gain), y: 0, z: 0, w: 0), forKey: "inputAVector")
    m.setValue(CIVector(x: 1, y: 1, z: 1, w: 0), forKey: "inputBiasVector")
    let c = CIFilter(name: "CIColorClamp")!
    c.setValue(m.outputImage!, forKey: kCIInputImageKey)
    c.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
    c.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
    return c.outputImage!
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
        autoResizeDrawable = false
        layer?.isOpaque = false
    }
    // 画布按视频本身的大小算，不按屏幕的实际像素：
    //   画布刚好让 1920×1200 的视频"铺满、多出来的裁掉"时一个视频像素对一个画布像素，系统再把画布拉伸到整个窗口
    //   例：窗口 1512×982 点、Retina 每点 2 像素 → 屏幕上是 3024×1964 像素；
    //       视频铺满要放大 max(1512÷1920, 982÷1200) = 0.818 倍 → 画布 = 1512÷0.818 × 982÷0.818 ≈ 1848×1200，只有屏幕像素的 37%
    //   窗口比视频小时（例：1024×768 的屏幕）就按屏幕的实际像素画，不会更大
    override func layout() {
        super.layout()
        let b = bounds.size
        guard b.width > 0, b.height > 0 else { return }
        let toVideo = 1 / max(b.width / 1920, b.height / 1200)
        let s = min(toVideo, window?.backingScaleFactor ?? 2)
        drawableSize = CGSize(width: (b.width * s).rounded(), height: (b.height * s).rounded())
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

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var windows: [NSWindow] = []
    var player: AVPlayer!
    var output: AVPlayerItemVideoOutput!
    var timer: Timer?
    var statusItem: NSStatusItem!
    let device = MTLCreateSystemDefaultDevice()
    var lastBuffer: CVPixelBuffer?
    // 两个设置都存在 UserDefaults（com.solomenn.snow）里，下次打开 App 还是上次的值
    //   brightness：亮度倍数，没存过时 = 2
    //   onTop：是否显示在所有窗口前面，没存过时 = false（只在桌面背景上）
    var gain: Double = UserDefaults.standard.object(forKey: "brightness") as? Double ?? 2.0
    var onTop: Bool = UserDefaults.standard.bool(forKey: "onTop")
    var topItem: NSMenuItem!
    let wall = Wallpaper()
    var wallMenu = NSMenu()

    func applicationDidFinishLaunching(_ note: Notification) {
        // 菜单栏上一个雪花图标，点开是：亮度滑块（左边小太阳 = 淡，右边大太阳 = 亮）、"显示在所有窗口前面"开关、"壁纸"子菜单、"退出"
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "雪花")
        let menu = NSMenu()
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        let lo = NSImageView(frame: NSRect(x: 14, y: 7, width: 16, height: 16))
        lo.image = NSImage(systemSymbolName: "sun.min", accessibilityDescription: "淡")
        let hi = NSImageView(frame: NSRect(x: 210, y: 7, width: 16, height: 16))
        hi.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: "亮")
        let slider = NSSlider(value: gain, minValue: 1, maxValue: 5, target: self, action: #selector(brightnessChanged(_:)))
        slider.frame = NSRect(x: 36, y: 5, width: 168, height: 20)
        slider.isContinuous = true
        [lo, slider, hi].forEach { row.addSubview($0) }
        let sliderItem = NSMenuItem()
        sliderItem.view = row
        menu.addItem(sliderItem)
        menu.addItem(.separator())
        topItem = NSMenuItem(title: "显示在所有窗口前面", action: #selector(toggleOnTop(_:)), keyEquivalent: "")
        topItem.target = self
        topItem.state = onTop ? .on : .off
        menu.addItem(topItem)
        let wallItem = NSMenuItem(title: "壁纸", action: nil, keyEquivalent: "")
        wallItem.submenu = wallMenu
        menu.addItem(wallItem)
        menu.addItem(.separator())
        menu.delegate = self
        refreshWallMenu()
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        // 打开 App 包里的 snow.mp4，静音，播完从头再播
        let url = Bundle.main.url(forResource: "snow", withExtension: "mp4")!
        let item = AVPlayerItem(url: url)
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            // 要视频解码出来的原样格式（YUV 4:2:0），不让系统每帧再转成 BGRA；转亮度的事在 snowImage 里用显卡做
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(output)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.player.seek(to: .zero)
            if self?.playing == true { self?.player.play() }
        }

        makeWindows()
        // 壁纸：启动时按设置换一次；之后每 10 分钟、电脑醒来时再看一次（过了 0 点就换成新的一天那张）
        // 壁纸有变化（换了、固定了、取消固定了）→ 菜单重画；"每日壁纸"窗口开着的话，格子也重排（边框、图钉跟着变）
        wall.onChange = { [weak self] in
            self?.refreshWallMenu()
            if self?.gallery?.window?.isVisible == true { self?.gallery?.message(nil) }
        }
        wall.update()
        let wallTimer = Timer(timeInterval: 600, repeats: true) { [weak self] _ in self?.wall.update() }
        RunLoop.main.add(wallTimer, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.wall.update()
        }
        // 接上或拔掉显示器、改分辨率时，按新的屏幕重新开窗口
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.makeWindows()
        }

        player.play()
        // 雪窗口被别的窗口完全挡住（比如窗口铺满了屏幕）→ 暂停播放、停掉每秒 48 次的检查；露出来一点 → 接着播
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updatePlayback()
        }
        // 只在测试时用：环境变量 SNOW_OPEN_MENU=1 时，启动 2 秒后自动点开菜单栏的雪花菜单，方便截图
        let env = ProcessInfo.processInfo.environment
        if env["SNOW_OPEN_MENU"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.statusItem.button?.performClick(nil) }
        }
        // 只在测试时用：SNOW_OPEN_MENU=wall / lib → 在屏幕右上角直接弹出"壁纸"/"壁纸库"子菜单，方便截图
        if let which = env["SNOW_OPEN_MENU"], which == "wall" || which == "lib" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self = self, let s = NSScreen.main else { return }
                self.refreshWallMenu()
                let m = which == "wall" ? (self.wallMenu.copy() as! NSMenu) : self.libraryMenu()
                m.popUp(positioning: nil, at: NSPoint(x: s.frame.maxX - 420, y: s.frame.maxY - 40), in: nil)
            }
        }
        // 只在测试时用：SNOW_OPEN_GALLERY=1 → 启动时打开"每日壁纸"窗口（SNOW_GALLERY_PAGE=1 → 打开 Unsplash 页）；
        //   再加 SNOW_TEST=gallery → 列表取到后，下载第 2 张、把第 3 张设为壁纸
        if env["SNOW_OPEN_GALLERY"] == "1" {
            if gallery == nil { gallery = GalleryWindow(wall: wall) }
            if env["SNOW_GALLERY_PAGE"] == "1" { gallery?.select(page: 1) }
            openGallery()
            // SNOW_TEST=gallerydel → 列表取到后：存第 2 张进壁纸库 → 删除第 2 张这一天 → 弹出第 3 张的右键菜单（截图用）
            if env["SNOW_TEST"] == "gallerydel" {
                gallery?.load { [weak self] in
                    self?.gallery?.download(index: 1, thenSet: false) {
                        self?.gallery?.deleteDay(index: 1)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            guard let g = self?.gallery, let tile = g.grid.subviews.dropFirst(2).first, let m = tile.menu else { return }
                            m.popUp(positioning: nil, at: NSPoint(x: 100, y: 60), in: tile)
                        }
                    }
                }
            }
            if env["SNOW_TEST"] == "gallery" {
                gallery?.load { [weak self] in
                    self?.gallery?.download(index: 1, thenSet: false) { self?.gallery?.download(index: 2, thenSet: true) }
                }
            }
        }
        // 每秒 48 次检查（视频每秒 24 帧，每帧检查两次）：视频有新的一帧，就把它变成雪，交给每个窗口去画
        startTimer()
    }

    // 每次点开菜单前，按现在的设置重新画"壁纸"子菜单（打勾的来源、文件夹名、Bing 今天的图片说明）
    func menuWillOpen(_ menu: NSMenu) { refreshWallMenu() }

    // "壁纸"子菜单（从上到下）：
    //   四选一，选中的打勾：不自动换（用我自己的壁纸） / 每天一张 Bing 壁纸 / 每天从壁纸库换一张 / 每天从文件夹换一张
    //   固定这张（固定着就打勾）、换一张、选择文件夹…（后面写着现在选的文件夹名）
    //   每日壁纸…：打开一个窗口，分 Bing / Unsplash 两页，每张一格缩略图，可以单独存进壁纸库、设为壁纸（见 gallery.swift）
    //   壁纸库 ▸：上面是"收藏当前壁纸""在访达中显示"；
    //            下面库里每张图一行（缩略图 + 文件名，固定着的那张打勾），点一行 → 换成它并固定
    //   Bing 模式下最后一行灰字：今天这张图的说明
    func refreshWallMenu() {
        wallMenu.removeAllItems()
        for (key, title) in [("off", "不自动换（用我自己的壁纸）"), ("bing", "每天一张 Bing 壁纸"), ("unsplash", "每天一张 Unsplash 图片（按关键词）"), ("library", "每天从壁纸库换一张"), ("folder", "每天从文件夹换一张")] {
            let it = NSMenuItem(title: title, action: #selector(pickWallSource(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = key
            it.state = wall.source == key ? .on : .off
            wallMenu.addItem(it)
        }
        wallMenu.addItem(.separator())
        let pin = NSMenuItem(title: "固定这张", action: wall.current.isEmpty && wall.pinned.isEmpty ? nil : #selector(togglePin), keyEquivalent: "")
        pin.target = self
        pin.state = wall.pinned.isEmpty ? .off : .on
        wallMenu.addItem(pin)
        let next = NSMenuItem(title: "换一张", action: wall.source == "off" ? nil : #selector(nextWall), keyEquivalent: "")
        next.target = self
        wallMenu.addItem(next)
        if wall.source == "unsplash" {
            let q = NSMenuItem(title: "关键词…（\(wall.query.isEmpty ? "随便" : wall.query)）", action: #selector(askQuery), keyEquivalent: "")
            q.target = self
            wallMenu.addItem(q)
            let k = NSMenuItem(title: "Unsplash Access Key…（\(wall.unsplashKey.isEmpty ? "未填" : "已填")）", action: #selector(askKey), keyEquivalent: "")
            k.target = self
            wallMenu.addItem(k)
        }
        let name = wall.folder.isEmpty ? "" : "（\((wall.folder as NSString).lastPathComponent)）"
        let pick = NSMenuItem(title: "选择文件夹…" + name, action: #selector(chooseWallFolder), keyEquivalent: "")
        pick.target = self
        wallMenu.addItem(pick)
        wallMenu.addItem(.separator())
        let gal = NSMenuItem(title: "每日壁纸…", action: #selector(openGallery), keyEquivalent: "")
        gal.target = self
        wallMenu.addItem(gal)
        let libItem = NSMenuItem(title: "壁纸库", action: nil, keyEquivalent: "")
        libItem.submenu = libraryMenu()
        wallMenu.addItem(libItem)
        // 最后几行灰字：Bing → 今天这张图的说明；Unsplash → 摄影师（点它打开摄影师主页）；取图出错 → 为什么
        var notes: [NSMenuItem] = []
        if wall.pinned.isEmpty && wall.source == "bing" && !wall.credit.isEmpty {
            let c = NSMenuItem(title: wall.credit, action: nil, keyEquivalent: ""); c.isEnabled = false; notes.append(c)
        }
        if wall.pinned.isEmpty && wall.source == "unsplash" && !wall.unsplashCredit.isEmpty {
            let c = NSMenuItem(title: "摄影师：\(wall.unsplashCredit) / Unsplash", action: #selector(openPhotographer), keyEquivalent: "")
            c.target = self; notes.append(c)
        }
        if !wall.error.isEmpty && wall.source != "off" {
            let c = NSMenuItem(title: wall.error, action: nil, keyEquivalent: ""); c.isEnabled = false; notes.append(c)
        }
        if !notes.isEmpty { wallMenu.addItem(.separator()); notes.forEach { wallMenu.addItem($0) } }
    }

    // "壁纸库"子菜单：最上面两行是"收藏当前壁纸""在访达中显示"（图多时也一直看得到），
    // 下面库里每张图一行（缩略图 + 文件名，按名字顺序，固定着的那张打勾）
    func libraryMenu() -> NSMenu {
        let m = NSMenu()
        for (title, sel) in [("收藏当前壁纸", #selector(saveCurrentWall)), ("在访达中显示", #selector(revealLibrary))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            if sel == #selector(saveCurrentWall) && wall.current.isEmpty { it.action = nil }
            m.addItem(it)
        }
        m.addItem(.separator())
        let pics = wall.libraryPictures
        if pics.isEmpty {
            let empty = NSMenuItem(title: "壁纸库里还没有图片", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            m.addItem(empty)
        }
        for p in pics {
            let it = NSMenuItem(title: ((p as NSString).lastPathComponent as NSString).deletingPathExtension, action: #selector(pickLibraryPicture(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = p
            it.image = wall.thumb(p)
            it.state = wall.pinned == p ? .on : .off
            m.addItem(it)
        }
        return m
    }

    // 弹出一个输入框：title 标题，info 说明，value 原来的值；点"好"返回输入的字，点"取消"返回 nil
    func ask(_ title: String, _ info: String, _ value: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        f.stringValue = value
        a.accessoryView = f
        a.addButton(withTitle: "好")
        a.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        a.window.initialFirstResponder = f
        return a.runModal() == .alertFirstButtonReturn ? f.stringValue.trimmingCharacters(in: .whitespaces) : nil
    }
    @objc func askQuery() {
        if let v = ask("Unsplash 关键词", "用英文关键词效果最好，比如 landscape、mountain、ocean、forest、snow mountain；留空表示随便", wall.query) { wall.setQuery(v) }
        refreshWallMenu()
    }
    @objc func askKey() {
        if let v = ask("Unsplash Access Key", "在 unsplash.com/developers 里你的应用页面上的 Access Key；Secret key 用不上", wall.unsplashKey) { wall.setKey(v) }
        refreshWallMenu()
    }
    @objc func openPhotographer() {
        if let u = URL(string: wall.unsplashLink) { NSWorkspace.shared.open(u) }
    }

    @objc func togglePin() {
        if wall.pinned.isEmpty { wall.pin(wall.current) } else { wall.unpin() }
        refreshWallMenu()
    }
    @objc func pickLibraryPicture(_ sender: NSMenuItem) {
        if let p = sender.representedObject as? String { wall.pin(p) }
        refreshWallMenu()
    }
    @objc func saveCurrentWall() { wall.saveCurrent(); refreshWallMenu() }
    var gallery: GalleryWindow?
    @objc func openGallery() {
        if gallery == nil { gallery = GalleryWindow(wall: wall) }
        gallery?.show()
    }
    @objc func revealLibrary() { NSWorkspace.shared.activateFileViewerSelecting([wall.library]) }

    @objc func pickWallSource(_ sender: NSMenuItem) {
        let s = sender.representedObject as? String ?? "off"
        // 选"每天从文件夹换一张"但还没选过文件夹 → 先弹出选文件夹的窗口
        if s == "folder" && wall.folder.isEmpty { chooseWallFolder(); if wall.folder.isEmpty { return } }
        // 选 Unsplash 但还没填 Access Key → 先弹出填 Key 的框
        if s == "unsplash" && wall.unsplashKey.isEmpty { askKey(); if wall.unsplashKey.isEmpty { return } }
        wall.setSource(s)
        refreshWallMenu()
    }

    // 弹出选文件夹的窗口；选好 → 记下，来源也改成"每天从文件夹换一张"
    @objc func chooseWallFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "用这个文件夹"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        wall.setFolder(url.path)
        if wall.source != "folder" { wall.setSource("folder") }
        refreshWallMenu()
    }

    @objc func nextWall() { wall.next() }

    // 拖动亮度滑块时调用：记下新的亮度倍数，存起来，并马上用最近一帧重画
    @objc func brightnessChanged(_ sender: NSSlider) {
        gain = sender.doubleValue
        UserDefaults.standard.set(gain, forKey: "brightness")
        if let b = lastBuffer { show(snowImage(from: b, gain: gain)) }
    }

    // 点"显示在所有窗口前面"时调用：在"只在桌面背景上"和"所有窗口前面"之间切换，存起来，马上改所有窗口的层级
    @objc func toggleOnTop(_ sender: NSMenuItem) {
        onTop.toggle()
        UserDefaults.standard.set(onTop, forKey: "onTop")
        topItem.state = onTop ? .on : .off
        windows.forEach { applyLevel($0); $0.orderFrontRegardless() }
    }

    // 窗口放在哪一层：
    //   onTop = false → 桌面壁纸那一层 + 1：在壁纸上面，在桌面图标和所有窗口下面
    //   onTop = true  → 菜单栏那一层：在普通窗口和全屏 App 上面
    func applyLevel(_ w: NSWindow) {
        if onTop {
            w.level = .statusBar
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    // 每块屏幕开一个窗口：无边框、透明、鼠标点穿，层级按 onTop 决定，所有桌面空间都显示
    func makeWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            applyLevel(w)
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

    // playing：现在是不是在播，默认 true；有哪块屏幕上的雪窗口露出来 → true，全都被挡住 → false
    var playing = true
    func startTimer() {
        timer?.invalidate()
        timer = Timer(timeInterval: 1.0 / 48.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    // 看每个雪窗口有没有露出来（macOS 给的 occlusionState 里有 .visible 就是露出来了），决定播还是停
    func updatePlayback() {
        let visible = windows.contains { $0.occlusionState.contains(.visible) }
        if visible && !playing {
            playing = true
            player.play()
            startTimer()
            print("雪露出来了：接着播")
        } else if !visible && playing {
            playing = false
            player.pause()
            timer?.invalidate()
            timer = nil
            print("雪全被挡住了：暂停")
        }
    }

    func tick() {
        let t = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: t),
              let buffer = output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { return }
        lastBuffer = buffer
        show(snowImage(from: buffer, gain: gain))
    }

    // 把一帧雪交给每个窗口去画
    func show(_ snow: CIImage) {
        for w in windows {
            if let v = w.contentView as? MetalSnowView { v.image = snow; v.needsDisplay = true }
            if let v = w.contentView as? ImageSnowView { v.image = snow }
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)   // print 的每一行马上写出去（测试时输出写进文件，App 被结束也不丢）
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // 不在程序坞显示图标，只在菜单栏
app.run()
