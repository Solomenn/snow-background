// "Bing 每日壁纸"窗口：像相册一样，每天一格，排 3 列
//   每格：缩略图（Bing 给的 400×240 小图）、日期 + 标题、两个图标按钮
//     向下箭头 = 下载：只把这一张的 4K 原图存进壁纸库（~/Pictures/雪花壁纸库）；存过的变成绿色勾
//     显示器   = 设为壁纸：下载（存过就不再下）→ 设成桌面壁纸并固定住（不再自动换）
//   现在桌面上的那张，格子外面一圈高亮边框
// 列表从 Bing 取：今天起 8 张 + 往前第 7 天起 8 张，去掉重复的日期，大约 15 天（Bing 公开的接口最多给这么多）
import AppKit

final class GalleryWindow: NSWindowController {
    let wall: Wallpaper
    var items: [Wallpaper.BingImage] = []
    let grid = FlippedView()
    let status = NSTextField(labelWithString: "正在从 Bing 取列表…")
    static let cols = 3, tileW: CGFloat = 260, imgH: CGFloat = 146, tileH: CGFloat = 146 + 56, gap: CGFloat = 16

    init(wall: Wallpaper) {
        self.wall = wall
        let width = CGFloat(GalleryWindow.cols) * GalleryWindow.tileW + CGFloat(GalleryWindow.cols + 1) * GalleryWindow.gap
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 640), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Bing 每日壁纸"
        w.minSize = NSSize(width: width, height: 300)
        w.maxSize = NSSize(width: width, height: 4000)
        w.isReleasedWhenClosed = false
        super.init(window: w)
        let scroll = NSScrollView(frame: w.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.documentView = grid
        w.contentView!.addSubview(scroll)
        status.frame = NSRect(x: GalleryWindow.gap, y: GalleryWindow.gap, width: width - 2 * GalleryWindow.gap, height: 20)
        status.textColor = .secondaryLabelColor
        grid.frame = NSRect(x: 0, y: 0, width: width, height: 60)
        grid.addSubview(status)
        w.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    // 打开窗口；每次打开都重新问一次 Bing（第二天打开就有新的一天）
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        load()
    }

    func load(done: (() -> Void)? = nil) {
        wall.bingList(idx: 0, n: 8) { [weak self] a in
            self?.wall.bingList(idx: 7, n: 8) { b in
                guard let self = self else { return }
                var seen = Set<String>(), all: [Wallpaper.BingImage] = []
                for i in a + b where !seen.contains(i.date) { seen.insert(i.date); all.append(i) }
                self.items = all
                if all.isEmpty { self.status.stringValue = "连不上 Bing，过一会儿再打开试试" } else { self.layoutTiles() }
                done?()
            }
        }
    }

    // 4K 原图存进壁纸库时的路径，例：~/Pictures/雪花壁纸库/Bing 2026-12-19 哈姆诺伊上空的北极光，挪威.jpg
    func libraryFile(_ i: Wallpaper.BingImage) -> URL {
        wall.library.appendingPathComponent(wall.safe("Bing \(i.date) \(i.title)") + ".jpg")
    }

    // 按 items 重新排所有格子（新的一天在最前面）
    func layoutTiles() {
        grid.subviews.forEach { $0.removeFromSuperview() }
        let g = GalleryWindow.gap, cols = GalleryWindow.cols
        let rows = (items.count + cols - 1) / cols
        let width = CGFloat(cols) * GalleryWindow.tileW + CGFloat(cols + 1) * g
        grid.frame = NSRect(x: 0, y: 0, width: width, height: CGFloat(rows) * (GalleryWindow.tileH + g) + g)
        for (n, item) in items.enumerated() {
            let x = g + CGFloat(n % cols) * (GalleryWindow.tileW + g)
            let y = g + CGFloat(n / cols) * (GalleryWindow.tileH + g)
            grid.addSubview(tile(item, n, NSRect(x: x, y: y, width: GalleryWindow.tileW, height: GalleryWindow.tileH)))
        }
    }

    // 一格：缩略图、日期 + 标题、下载按钮、设为壁纸按钮
    func tile(_ item: Wallpaper.BingImage, _ n: Int, _ frame: NSRect) -> NSView {
        let v = FlippedView(frame: frame)
        let file = libraryFile(item)
        let have = FileManager.default.fileExists(atPath: file.path)
        let img = NSImageView(frame: NSRect(x: 0, y: 0, width: frame.width, height: GalleryWindow.imgH))
        img.imageScaling = .scaleProportionallyUpOrDown
        img.wantsLayer = true
        img.layer?.cornerRadius = 8
        img.layer?.masksToBounds = true
        img.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        if wall.current == file.path {
            img.layer?.borderWidth = 3
            img.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        v.addSubview(img)
        loadThumb(item) { img.image = $0 }
        let label = NSTextField(wrappingLabelWithString: "\(item.date)  \(item.title)")
        label.frame = NSRect(x: 0, y: GalleryWindow.imgH + 6, width: frame.width - 64, height: 44)
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byWordWrapping
        label.cell?.truncatesLastVisibleLine = true   // 两行放不下时，第二行末尾用"…"收尾
        label.toolTip = item.credit
        v.addSubview(label)
        let dl = iconButton(have ? "checkmark.circle.fill" : "arrow.down.circle", have ? "已在壁纸库里" : "下载 4K 原图到壁纸库", n, #selector(download(_:)))
        dl.frame = NSRect(x: frame.width - 58, y: GalleryWindow.imgH + 8, width: 26, height: 26)
        if have { dl.contentTintColor = .systemGreen }
        v.addSubview(dl)
        let set = iconButton("desktopcomputer", "设为壁纸并固定", n, #selector(setWallpaper(_:)))
        set.frame = NSRect(x: frame.width - 28, y: GalleryWindow.imgH + 8, width: 26, height: 26)
        v.addSubview(set)
        return v
    }

    func iconButton(_ symbol: String, _ tip: String, _ tag: Int, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.isBordered = false
        b.toolTip = tip
        b.tag = tag
        b.imageScaling = .scaleProportionallyUpOrDown
        return b
    }

    // 缩略图：存在 ~/Library/Application Support/Snow/thumbs/日期.jpg，有了就不再下
    func loadThumb(_ item: Wallpaper.BingImage, _ done: @escaping (NSImage?) -> Void) {
        let dir = wall.dir.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("\(item.date).jpg")
        if let i = NSImage(contentsOf: f) { done(i); return }
        URLSession.shared.downloadTask(with: URL(string: "https://www.bing.com\(item.base)_400x240.jpg")!) { tmp, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let tmp = tmp { try? FileManager.default.moveItem(at: tmp, to: f) }
            DispatchQueue.main.async { done(NSImage(contentsOf: f)) }
        }.resume()
    }

    @objc func download(_ sender: NSButton) { download(index: sender.tag, thenSet: false) }
    @objc func setWallpaper(_ sender: NSButton) { download(index: sender.tag, thenSet: true) }

    // 下载第 index 张的 4K 原图到壁纸库；thenSet 为 true → 下完设成壁纸并固定；然后重排格子（打勾、高亮跟着变）
    func download(index: Int, thenSet: Bool, done: (() -> Void)? = nil) {
        guard index < items.count else { return }
        let item = items[index], file = libraryFile(item)
        window?.subtitle = "正在下载 \(item.date) 的 4K 原图…"
        wall.download(item.base, to: file) { [weak self] ok in
            guard let self = self else { return }
            if ok && thenSet { self.wall.pin(file.path) }
            print(ok ? "已下载到壁纸库：\(file.path)" : "下载失败：\(item.date)")
            self.window?.subtitle = ok ? "" : "\(item.date) 下载失败，过一会儿再试"
            self.layoutTiles()
            done?()
        }
    }
}

// 坐标从左上角往下算的视图（排格子方便）
final class FlippedView: NSView { override var isFlipped: Bool { true } }
