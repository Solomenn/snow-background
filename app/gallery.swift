// "每日壁纸"窗口：顶上切换 Bing / Unsplash / 壁纸库 三页，下面像相册一样每张一格，排 3 列（Bing、Unsplash 新的在最前面）
//   Bing 页：Bing 公开的最近十几天，每天一张（今天起 8 张 + 往前第 7 天起 8 张，去掉重复的日期）；缩略图用 Bing 给的 400×240 小图
//   Unsplash 页：这个 App 按关键词从 Unsplash 取到过的每一张（每天自动取的、点"换一张"取的都算，记录见 wallpaper.swift 的 unsplashHistory）
//   壁纸库页：壁纸库（~/Pictures/雪花壁纸库）里的每张图，按文件名顺序（和雪花菜单 → 壁纸 → 壁纸库里的顺序一样）；缩略图从原图缩出来
//   每格：缩略图、两行字（Bing：日期 + 标题；Unsplash：日期 + 摄影师 · 关键词；壁纸库：文件名，不带扩展名）、图标
//     向下箭头 = 下载：只把这一张的原图存进壁纸库（~/Pictures/雪花壁纸库）；存过的换成一个绿色勾（只是标记，不能点）；壁纸库页里的图本来就在壁纸库里，不放向下箭头，也不放勾
//     显示器   = 设为壁纸：先存进壁纸库（存过就不再存）→ 设成桌面壁纸并固定住（不再自动换）
//   现在桌面上的那张（每天自动换上的、你固定的都算），格子外面一圈蓝色边框
//   固定着的那张（不会被每天的轮换换掉），缩略图右上角一个橙色图钉；点图钉 → 取消固定，桌面换回当天该轮到的那张（来源是"不自动换" → 换回你自己的壁纸）
//   右键一格：
//     在访达中显示 → 打开访达并选中这一天的图片文件（壁纸库里有就选壁纸库里的；没有就选 ~/Library/Application Support/Snow/ 里每天自动下载的那张）；
//                   电脑上还没有这张 → 这一项是灰的
//     删除这一天的壁纸 → 电脑上这一天的图片文件（壁纸库里的、每天自动下载的）都移到废纸篓；
//                   Bing 页格子留着（绿勾消失，以后还能再下）；Unsplash 页这一格连同记录一起去掉；
//                   壁纸库页这一项叫"删除这张壁纸"：只把壁纸库里这个文件移到废纸篓，这一格去掉；
//                   删掉的正好是固定着的那张 → 取消固定，桌面换回当天该轮到的那张（来源是"不自动换" → 换回你自己的壁纸）
import AppKit

final class GalleryWindow: NSWindowController {
    // 一格要用的东西：两行字、鼠标停留时的说明、存进壁纸库的路径、怎么取缩略图、怎么把原图放进壁纸库
    struct Tile {
        let text: String
        let tip: String
        let libraryFile: URL
        let loadThumb: (@escaping (NSImage?) -> Void) -> Void
        let fetch: (@escaping (Bool) -> Void) -> Void
        let localFiles: [URL]          // 电脑上可能有这一天图片的地方，先看壁纸库，再看每天自动下载的
        let onDelete: () -> Void       // 删除后还要做的事（Unsplash：从记录里去掉这一条）
        var existing: [URL] { localFiles.filter { FileManager.default.fileExists(atPath: $0.path) } }
    }

    let wall: Wallpaper
    var page = 0            // 0 = Bing，1 = Unsplash，2 = 壁纸库；默认 Bing
    var tiles: [Tile] = []
    var bingTiles: [Tile] = []          // Bing 页上次取到的格子；切回 Bing 页时先摆出来，不用等
    // 下面四个只管动画
    var entering = false                 // 默认 false；打开窗口、切换页 → true，格子下一次排出来时从下往上淡入，然后变回 false
    var saving: Set<String> = []         // 正在存原图的那几格（存进壁纸库的完整路径），它们的下载按钮一明一暗
    var justSaved: String?               // 刚存好的那一格，画出来时绿色勾弹一下；画完变回空
    var frames: [String: NSRect] = [:]   // 每一格上次排在哪里（按存进壁纸库的完整路径找）；位置变了就滑过去
    let grid = FlippedView()
    let tabs = NSSegmentedControl(labels: ["Bing", "Unsplash", "壁纸库"], trackingMode: .selectOne, target: nil, action: nil)
    static let cols = 3, tileW: CGFloat = 260, imgH: CGFloat = 146, tileH: CGFloat = 146 + 56, gap: CGFloat = 16, top: CGFloat = 44

    init(wall: Wallpaper) {
        self.wall = wall
        let width = CGFloat(GalleryWindow.cols) * GalleryWindow.tileW + CGFloat(GalleryWindow.cols + 1) * GalleryWindow.gap
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 680), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "每日壁纸"
        w.minSize = NSSize(width: width, height: 320)
        w.maxSize = NSSize(width: width, height: 4000)
        w.isReleasedWhenClosed = false
        super.init(window: w)
        let content = w.contentView!
        tabs.target = self
        tabs.action = #selector(switchPage)
        tabs.selectedSegment = 0
        tabs.sizeToFit()
        tabs.frame.origin = NSPoint(x: (width - tabs.frame.width) / 2, y: content.bounds.height - GalleryWindow.top + 10)
        tabs.autoresizingMask = [.minYMargin, .minXMargin, .maxXMargin]
        content.addSubview(tabs)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: content.bounds.height - GalleryWindow.top))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.documentView = grid
        content.addSubview(scroll)
        w.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    // 打开窗口；每次打开都重新取一次列表（第二天打开就有新的一天）
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        entering = true
        load()
    }

    @objc func switchPage() { page = tabs.selectedSegment; tiles = page == 0 ? bingTiles : []; entering = true; load() }
    func select(page p: Int) { tabs.selectedSegment = p; page = p }

    // 取当前这一页的格子，取到后重排
    func load(done: (() -> Void)? = nil) {
        if page == 2 {
            tiles = wall.libraryPictures.map(libraryTile)
            message(tiles.isEmpty ? "壁纸库里还没有图片：在 Bing、Unsplash 页点向下箭头" : nil)
            done?()
            return
        }
        if page == 1 {
            tiles = wall.unsplashHistory().map(unsplashTile)
            message(tiles.isEmpty ? (wall.unsplashKey.isEmpty
                ? "还没有 Unsplash 的图：在雪花菜单 → 壁纸里选\"每天一张 Unsplash 图片\"，填上 Access Key"
                : "还没有取到过 Unsplash 的图：来源选\"每天一张 Unsplash 图片\"后，每天会自动取一张") : nil)
            done?()
            return
        }
        message(tiles.isEmpty ? "正在从 Bing 取列表…" : nil)
        wall.bingList(idx: 0, n: 8) { [weak self] a in
            self?.wall.bingList(idx: 7, n: 8) { b in
                guard let self = self, self.page == 0 else { return }
                var seen = Set<String>(), all: [Wallpaper.BingImage] = []
                for i in a + b where !seen.contains(i.date) { seen.insert(i.date); all.append(i) }
                let new = all.map(self.bingTile)
                // 取到的和已经摆出来的是同样几天 → 不重画（重画会打断正在放的动画）
                if !new.isEmpty && new.map(\.text) == self.tiles.map(\.text) { done?(); return }
                // 这次没取到 → 上次取到的格子留着
                if !new.isEmpty { self.bingTiles = new }
                self.tiles = self.bingTiles
                self.message(all.isEmpty ? "连不上 Bing，过一会儿再打开试试" : nil)
                done?()
            }
        }
    }

    func bingTile(_ i: Wallpaper.BingImage) -> Tile {
        let file = wall.library.appendingPathComponent(wall.safe("Bing \(i.date) \(i.title)") + ".jpg")
        return Tile(text: "\(i.date)  \(i.title)", tip: i.credit, libraryFile: file,
            loadThumb: { [weak self] cb in self?.bingThumb(i, cb) },
            fetch: { [weak self] cb in self?.wall.download(i.base, to: file, done: cb) },
            localFiles: [file, wall.dir.appendingPathComponent("bing-\(i.date).jpg")],
            onDelete: {})
    }

    func unsplashTile(_ s: Wallpaper.UnsplashShot) -> Tile {
        let file = wall.libraryFile(for: s)
        let who = s.name.isEmpty ? "Unsplash" : s.name
        return Tile(text: "\(s.date)  \(who) · \(s.query.isEmpty ? "随便" : s.query)", tip: "摄影师：\(who) / Unsplash", libraryFile: file,
            loadThumb: { [weak self] cb in cb(self?.wall.bigThumb(s.file)) },
            fetch: { cb in
                if !FileManager.default.fileExists(atPath: file.path) { try? FileManager.default.copyItem(atPath: s.file, toPath: file.path) }
                cb(FileManager.default.fileExists(atPath: file.path))
            },
            localFiles: [file, URL(fileURLWithPath: s.file)],
            onDelete: { [weak self] in self?.wall.removeHistory(s.id) })
    }

    // 壁纸库页的一格：壁纸库里的一个文件；"设为壁纸"直接固定这个文件
    func libraryTile(_ path: String) -> Tile {
        let file = URL(fileURLWithPath: path)
        return Tile(text: file.deletingPathExtension().lastPathComponent, tip: path, libraryFile: file,
            loadThumb: { [weak self] cb in cb(self?.wall.bigThumb(path)) },
            fetch: { cb in cb(FileManager.default.fileExists(atPath: path)) },
            localFiles: [file],
            onDelete: {})
    }

    // 格子上面显示一行灰字（text 为 nil → 不显示），再按 tiles 重排所有格子
    func message(_ text: String?) {
        grid.subviews.forEach { $0.removeFromSuperview() }
        let g = GalleryWindow.gap, cols = GalleryWindow.cols
        let width = CGFloat(cols) * GalleryWindow.tileW + CGFloat(cols + 1) * g
        var y = g
        if let text = text {
            let l = NSTextField(wrappingLabelWithString: text)
            l.textColor = .secondaryLabelColor
            l.frame = NSRect(x: g, y: y, width: width - 2 * g, height: 36)
            grid.addSubview(l)
            y += 44
        }
        let rows = (tiles.count + cols - 1) / cols
        grid.frame = NSRect(x: 0, y: 0, width: width, height: y + CGFloat(rows) * (GalleryWindow.tileH + g))
        let onDesk = wall.managing ? wall.currentLibraryFile : nil   // 现在桌面上这张图，存进壁纸库时是哪个文件
        for (n, t) in tiles.enumerated() {
            let x = g + CGFloat(n % cols) * (GalleryWindow.tileW + g)
            let ty = y + CGFloat(n / cols) * (GalleryWindow.tileH + g)
            let v = tileView(t, n, onDesk: t.localFiles.contains { $0.path == wall.current } || t.libraryFile == onDesk, NSRect(x: x, y: ty, width: GalleryWindow.tileW, height: GalleryWindow.tileH))
            grid.addSubview(v)
            let key = t.libraryFile.path
            if entering {
                // 一格比前一格晚 0.03 秒，第 12 格以后不再更晚（窗口里最多看得到这么多）
                let delay = 0.03 * Double(min(n, 12))
                Motion.enter(v.layer, "opacity", from: 0, to: 1, 0.45, delay: delay)
                Motion.enter(v.layer, "transform.translation.y", from: 14, to: 0, 0.55, delay: delay)
            } else if let was = frames[key], was.origin != v.frame.origin {
                Motion.enter(v.layer, "transform.translation.x", from: was.minX - v.frame.minX, to: 0, 0.45)
                Motion.enter(v.layer, "transform.translation.y", from: was.minY - v.frame.minY, to: 0, 0.45)
            }
        }
        if !tiles.isEmpty { entering = false }
        justSaved = nil
        frames = [:]
        for (t, v) in zip(tiles, grid.subviews.suffix(tiles.count)) { frames[t.libraryFile.path] = v.frame }
    }

    // 一格：缩略图、两行字、下载按钮、设为壁纸按钮；onDesk = 桌面上现在就是这张 → 加蓝色边框
    func tileView(_ t: Tile, _ n: Int, onDesk: Bool, _ frame: NSRect) -> NSView {
        let v = FlippedView(frame: frame)
        v.wantsLayer = true
        let have = FileManager.default.fileExists(atPath: t.libraryFile.path)
        let img = ThumbView(frame: NSRect(x: 0, y: 0, width: frame.width, height: GalleryWindow.imgH))
        img.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        if onDesk {
            img.layer?.borderWidth = 3
            img.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        v.addSubview(img)
        // 缩略图马上就有（存在电脑上）→ 直接放上；要从网上取 → 取到后淡入
        var waiting = false
        t.loadThumb { img.show($0, fade: waiting) }
        waiting = true
        let label = NSTextField(wrappingLabelWithString: t.text)
        label.frame = NSRect(x: 0, y: GalleryWindow.imgH + 6, width: frame.width - 64, height: 44)
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byWordWrapping
        label.cell?.truncatesLastVisibleLine = true   // 两行放不下时，第二行末尾用"…"收尾
        label.toolTip = t.tip
        v.addSubview(label)
        let place = NSRect(x: frame.width - 58, y: GalleryWindow.imgH + 8, width: 26, height: 26)
        if have && page != 2 {
            let mark = NSImageView(frame: place)
            mark.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "已在壁纸库里")
            mark.contentTintColor = .systemGreen
            mark.imageScaling = .scaleProportionallyUpOrDown
            mark.toolTip = "已在壁纸库里"
            mark.wantsLayer = true
            v.addSubview(mark)
            if justSaved == t.libraryFile.path { Motion.pop(mark, from: 0.3) }
        } else if !have {
            let dl = iconButton("arrow.down.circle", "原图存进壁纸库", n, #selector(download(_:)))
            dl.frame = place
            v.addSubview(dl)
            if saving.contains(t.libraryFile.path) { dl.breathe() }
        }
        let set = iconButton("desktopcomputer", "设为壁纸并固定", n, #selector(setWallpaper(_:)))
        set.frame = NSRect(x: frame.width - 28, y: GalleryWindow.imgH + 8, width: 26, height: 26)
        v.addSubview(set)
        if t.localFiles.contains(where: { $0.path == wall.pinned }) {
            let pin = iconButton("pin.circle.fill", "已固定在桌面上，点一下取消固定", n, #selector(unpin(_:)))
            pin.frame = NSRect(x: frame.width - 34, y: 6, width: 28, height: 28)
            pin.contentTintColor = .systemOrange
            pin.wantsLayer = true
            pin.layer?.backgroundColor = NSColor.white.cgColor
            pin.layer?.cornerRadius = 14
            v.addSubview(pin)
            if justSaved == t.libraryFile.path { Motion.pop(pin, from: 0.3) }
        }
        let menu = contextMenu(n)
        v.menu = menu; img.menu = menu; label.menu = menu
        return v
    }

    // 右键菜单：在访达中显示、删除这一天的壁纸（电脑上还没有这张时两项都是灰的）
    func contextMenu(_ n: Int) -> NSMenu {
        let m = NSMenu()
        let has = !tiles[n].existing.isEmpty
        for (title, sel) in [("在访达中显示", #selector(reveal(_:))), (page == 2 ? "删除这张壁纸" : "删除这一天的壁纸", #selector(deleteDay(_:)))] {
            let it = NSMenuItem(title: title, action: has ? sel : nil, keyEquivalent: "")
            it.target = self
            it.tag = n
            m.addItem(it)
        }
        return m
    }

    @objc func unpin(_ sender: NSButton) { wall.unpin(); message(nil) }

    @objc func reveal(_ sender: NSMenuItem) {
        guard sender.tag < tiles.count, let f = tiles[sender.tag].existing.first else { return }
        NSWorkspace.shared.activateFileViewerSelecting([f])
    }

    @objc func deleteDay(_ sender: NSMenuItem) { deleteDay(index: sender.tag) }

    // 把第 index 格这一天在电脑上的图片文件都移到废纸篓
    func deleteDay(index: Int) {
        guard index < tiles.count else { return }
        let t = tiles[index]
        for f in t.existing {
            if wall.pinned == f.path { wall.unpin() }
            do { try FileManager.default.trashItem(at: f, resultingItemURL: nil); print("已移到废纸篓：\(f.path)") }
            catch { print("移到废纸篓失败：\(f.path)：\(error.localizedDescription)") }
        }
        t.onDelete()
        if page == 0 { message(nil) } else { load() }
    }

    func iconButton(_ symbol: String, _ tip: String, _ tag: Int, _ action: Selector) -> IconButton {
        let b = IconButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.wantsLayer = true
        b.isBordered = false
        b.toolTip = tip
        b.tag = tag
        b.imageScaling = .scaleProportionallyUpOrDown
        return b
    }

    // Bing 缩略图：存在 ~/Library/Application Support/Snow/thumbs/日期.jpg，有了就不再下
    func bingThumb(_ item: Wallpaper.BingImage, _ done: @escaping (NSImage?) -> Void) {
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

    // 把第 index 格的原图放进壁纸库；thenSet 为 true → 放好后设成壁纸并固定；然后重排格子（打勾、边框跟着变）
    func download(index: Int, thenSet: Bool, done: (() -> Void)? = nil) {
        guard index < tiles.count else { return }
        let t = tiles[index]
        window?.subtitle = "正在存原图…"
        let key = t.libraryFile.path
        if !FileManager.default.fileExists(atPath: key) { saving.insert(key); message(nil) }
        t.fetch { [weak self] ok in
            guard let self = self else { return }
            self.saving.remove(key)
            if ok && thenSet { self.wall.pin(t.libraryFile.path) }
            if ok { self.justSaved = key }
            print(ok ? "已存进壁纸库：\(t.libraryFile.path)" : "存原图失败：\(t.text)")
            self.window?.subtitle = ok ? "" : "存原图失败，过一会儿再试"
            self.message(nil)
            done?()
        }
    }
}

// 坐标从左上角往下算的视图（排格子方便）
final class FlippedView: NSView { override var isFlipped: Bool { true } }
