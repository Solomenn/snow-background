// 壁纸自动更换（照 Game Life 横幅"每天换一张"的做法）+ 固定 + 壁纸库
//
// 设置都存在 UserDefaults（com.solomenn.snow）里：
//   wallSource：壁纸从哪里来，默认 "off"
//     "off"     → 不自动换，用你自己的壁纸
//     "bing"    → 每天一张 Bing 壁纸（4K 原图）
//     "unsplash" → 每天按关键词从 Unsplash 取一张（照 Game Life 横幅：要填自己的 Access Key），下载 3840 像素宽的版本
//     "library" → 每天从壁纸库（~/Pictures/雪花壁纸库）按名字顺序换一张
//     "folder"  → 每天从 wallFolder 这个文件夹按名字顺序换一张
//   wallFolder：选的文件夹的完整路径，默认空
//   wallShift：文件夹 / 壁纸库模式下点过几次"换一张"，默认 0；每点一次 +1，往后挪一张
//   bingDate / bingIdx：Bing 模式下今天点过几次"换一张"。bingDate 不是今天 → 当作 0（新的一天回到今天的图）
//   wallPinned：固定住的那张图片的完整路径，默认空（不固定）
//     不空 → 一直用这张，不管来源是什么都不自动换；清空（取消固定）→ 马上按来源算出今天该用哪张
//   wallCurrent：现在桌面上是哪张（这个 App 最后一次设的），"固定这张"固定的就是它
//   wallApplied：上次按来源设好壁纸时的"来源|日期|挪了几张|文件夹"，和这次算出来的一样就不再设（同一天不重复取）
//   wallAppliedPath：上次按来源设的是哪张；桌面上现在不是它（比如刚取消固定）→ 就算同一天也重新设
//   wallOriginal：第一次自动换之前你自己的壁纸路径；选回"不自动换"时换回它
//   unsplashKey：Unsplash 的 Access Key，默认空；unsplashQuery：关键词，默认 "landscape"，空 = 随便
//   unsplashNonce：今天点过几次"换一张"（Unsplash 模式下每点一次 +1，就再取一张新的）
//   unsplashCredit / unsplashLink：现在这张的摄影师名字和主页，菜单里显示
//   wallError：最近一次取图失败的原因，显示在菜单最下面；取图成功就清空
// Unsplash 取到过的每一张都记在 ~/Library/Application Support/Snow/unsplash-history.json（"每日壁纸"窗口的 Unsplash 页用），
//   每条：{ date 哪天取的, id 图片编号, file 存在哪, name 摄影师, link 摄影师主页, query 当时的关键词 }，新的在最前面，最多记 300 条
//
// 例：选了"每天一张 Bing 壁纸"，12 月 20 日是北极光那张
//   点"固定这张" → wallPinned = 北极光那张；21 日、22 日都还是北极光
//   22 日取消固定 → 马上换成 22 日的 Bing 壁纸，之后每天照常换
import AppKit
import ImageIO

final class Wallpaper {
    let d = UserDefaults.standard
    var source: String { d.string(forKey: "wallSource") ?? "off" }
    var folder: String { d.string(forKey: "wallFolder") ?? "" }
    var pinned: String { d.string(forKey: "wallPinned") ?? "" }
    var current: String { d.string(forKey: "wallCurrent") ?? "" }
    // Bing 今天这张图的说明（地点、摄影师），显示在菜单里；没取到时是空
    var credit: String { d.string(forKey: "bingCredit") ?? "" }
    var unsplashKey: String { d.string(forKey: "unsplashKey") ?? "" }
    var query: String { d.string(forKey: "unsplashQuery") ?? "landscape" }
    var unsplashCredit: String { d.string(forKey: "unsplashCredit") ?? "" }
    var unsplashLink: String { d.string(forKey: "unsplashLink") ?? "https://unsplash.com" }
    var error: String { d.string(forKey: "wallError") ?? "" }
    var onChange: (() -> Void)?
    private var busy = false

    // 下载的 Bing 每日壁纸放这里：~/Library/Application Support/Snow/
    let dir: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Snow", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    // 壁纸库：~/Pictures/雪花壁纸库（在访达里能直接看到，自己往里放图也行）
    let library: URL = {
        let u = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("雪花壁纸库", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let exts = ["jpg", "jpeg", "png", "heic", "webp", "tif", "tiff", "gif", "bmp"]

    func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }
    // 今天是本地时间 1970-01-01 以来的第几天
    func dayNumber() -> Int {
        let start = Calendar.current.startOfDay(for: Date())
        let off = TimeZone.current.secondsFromGMT(for: start)
        return Int(floor((start.timeIntervalSince1970 + Double(off)) / 86400))
    }
    var bingIdx: Int { d.string(forKey: "bingDate") == today() ? d.integer(forKey: "bingIdx") : 0 }

    // 一个文件夹里的图片，按名字顺序（"图 2" 排在 "图 10" 前面），返回完整路径
    func pictures(in path: String) -> [String] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
            .filter { Wallpaper.exts.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return names.map { (path as NSString).appendingPathComponent($0) }
    }
    var libraryPictures: [String] { pictures(in: library.path) }

    // 选来源：记住；第一次从"不自动换"改成别的时，先记下你自己现在的壁纸；改回"不自动换"时换回它
    func setSource(_ s: String) {
        if source == "off" && s != "off", let main = NSScreen.main, let cur = NSWorkspace.shared.desktopImageURL(for: main) {
            d.set(cur.path, forKey: "wallOriginal")
        }
        d.set(s, forKey: "wallSource")
        d.set(0, forKey: "wallShift")
        d.removeObject(forKey: "wallApplied")
        if s == "off", let p = d.string(forKey: "wallOriginal") { apply(URL(fileURLWithPath: p)) }
        update(force: true)
    }

    func setFolder(_ path: String) {
        d.set(path, forKey: "wallFolder")
        d.set(0, forKey: "wallShift")
        d.removeObject(forKey: "wallApplied")
        update(force: true)
    }

    // 固定 path 这张：马上设成壁纸，之后不再自动换
    func pin(_ path: String) {
        d.set(path, forKey: "wallPinned")
        apply(URL(fileURLWithPath: path))
        onChange?()
    }
    // 取消固定：马上按来源算出今天该用哪张
    func unpin() {
        d.removeObject(forKey: "wallPinned")
        d.removeObject(forKey: "wallApplied")
        update(force: true)
        onChange?()
    }

    func setQuery(_ q: String) { d.set(q, forKey: "unsplashQuery"); d.removeObject(forKey: "wallApplied"); update(force: true) }
    func setKey(_ k: String) { d.set(k, forKey: "unsplashKey"); d.removeObject(forKey: "wallApplied"); update(force: true) }

    // "换一张"：文件夹 / 壁纸库 → 往后挪一张；Unsplash → 马上按关键词再取一张；Bing → 今天往前再取一天的图（Bing 最多给最近 8 天，第 8 次回到今天）
    // 固定着的时候点"换一张" → 先取消固定，再换
    func next() {
        if !pinned.isEmpty { d.removeObject(forKey: "wallPinned") }
        if source == "folder" || source == "library" { d.set(d.integer(forKey: "wallShift") + 1, forKey: "wallShift") }
        if source == "bing" { d.set(today(), forKey: "bingDate"); d.set((bingIdx + 1) % 8, forKey: "bingIdx") }
        if source == "unsplash" { d.set(d.integer(forKey: "unsplashNonce") + 1, forKey: "unsplashNonce") }
        update(force: true)
    }

    // 启动时、每 10 分钟、电脑醒来时调用：算出今天该用哪张，和上次设的不一样才去设
    func update(force: Bool = false) {
        // 固定的那张文件已经不在了（被删了）→ 取消固定，照常轮换
        if !pinned.isEmpty && !FileManager.default.fileExists(atPath: pinned) { d.removeObject(forKey: "wallPinned") }
        // 固定着 → 只保证桌面上是固定的那张
        if !pinned.isEmpty {
            if force || current != pinned { apply(URL(fileURLWithPath: pinned)) }
            return
        }
        let key = [source, today(), String(d.integer(forKey: "wallShift")), String(bingIdx), folder, query, String(d.integer(forKey: "unsplashNonce"))].joined(separator: "|")
        if source == "off" || busy { return }
        let onDesk = current == (d.string(forKey: "wallAppliedPath") ?? "")
        if !force && onDesk && d.string(forKey: "wallApplied") == key { return }
        if source == "folder" || source == "library" {
            let pics = pictures(in: source == "library" ? library.path : folder)
            guard !pics.isEmpty else { print("文件夹里没有图片：\(source == "library" ? library.path : folder)"); return }
            let pick = pics[(dayNumber() + d.integer(forKey: "wallShift")) % pics.count]
            apply(URL(fileURLWithPath: pick))
            d.set(key, forKey: "wallApplied")
            d.set(pick, forKey: "wallAppliedPath")
            onChange?()
            return
        }
        if source == "unsplash" { fetchUnsplash(key); return }
        // Bing：问今天（往前 bingIdx 天）是哪张图 → 下载 4K 版 → 设成壁纸
        busy = true
        bingList(idx: bingIdx, n: 1) { [weak self] list in
            guard let self = self else { return }
            guard let img = list.first else { self.busy = false; return }
            let file = self.dir.appendingPathComponent("bing-\(img.date).jpg")
            self.download(img.base, to: file) { ok in
                self.busy = false
                guard ok else { return }
                self.d.set(img.credit, forKey: "bingCredit")
                self.d.removeObject(forKey: "wallError")
                self.apply(file)
                self.d.set(key, forKey: "wallApplied")
                self.d.set(file.path, forKey: "wallAppliedPath")
                self.onChange?()
            }
        }
    }

    // Unsplash：按关键词要一张随机的横图（和 Game Life 横幅同一个接口）→ 下载 3840 像素宽的 jpg → 设成壁纸
    // 按 Unsplash 的使用规定，用了这张图要告诉它一声（请求 download_location），菜单里写出摄影师
    // 出错时记下原因（和 Game Life 的说法一样）：401 Access Key 不对；403 这一小时问的次数用完了；404 没有这个关键词的图
    func fetchUnsplash(_ key: String) {
        guard !unsplashKey.isEmpty else { d.set("还没填 Unsplash Access Key", forKey: "wallError"); onChange?(); return }
        busy = true
        var url = "https://api.unsplash.com/photos/random?orientation=landscape&content_filter=high"
        if !query.isEmpty { url += "&query=" + (query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") }
        var req = URLRequest(url: URL(string: url)!)
        req.setValue("Client-ID \(unsplashKey)", forHTTPHeaderField: "Authorization")
        req.setValue("v1", forHTTPHeaderField: "Accept-Version")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let fail: (String) -> Void = { why in
                DispatchQueue.main.async { self.busy = false; self.d.set("取图失败：\(why)", forKey: "wallError"); self.onChange?() }
            }
            guard code == 200, let data = data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = j["id"] as? String, let urls = j["urls"] as? [String: Any], let raw = urls["raw"] as? String else {
                fail(code == 401 ? "Access Key 不对" : code == 403 ? "这一小时问 Unsplash 的次数用完了，过一会儿再试"
                     : code == 404 ? "Unsplash 上没有\"\(self.query)\"的图，换个关键词" : "连不上 Unsplash\(err.map { "（\($0.localizedDescription)）" } ?? "")")
                return
            }
            let user = j["user"] as? [String: Any]
            let name = user?["name"] as? String ?? ""
            let link = (user?["links"] as? [String: Any])?["html"] as? String ?? "https://unsplash.com"
            if let dl = (j["links"] as? [String: Any])?["download_location"] as? String, let du = URL(string: dl) {
                var r = URLRequest(url: du); r.setValue("Client-ID \(self.unsplashKey)", forHTTPHeaderField: "Authorization")
                URLSession.shared.dataTask(with: r).resume()
            }
            let file = self.dir.appendingPathComponent("unsplash-\(id).jpg")
            let src = raw + (raw.contains("?") ? "&" : "?") + "w=3840&q=85&fm=jpg"
            URLSession.shared.downloadTask(with: URL(string: src)!) { tmp, r2, _ in
                if (r2 as? HTTPURLResponse)?.statusCode == 200, let tmp = tmp {
                    try? FileManager.default.removeItem(at: file)
                    try? FileManager.default.moveItem(at: tmp, to: file)
                }
                DispatchQueue.main.async {
                    self.busy = false
                    guard FileManager.default.fileExists(atPath: file.path) else { self.d.set("取图失败：图片下载不下来", forKey: "wallError"); self.onChange?(); return }
                    self.addHistory(UnsplashShot(date: self.today(), id: id, file: file.path, name: name, link: link, query: self.query))
                    self.d.set(name, forKey: "unsplashCredit")
                    self.d.set(link, forKey: "unsplashLink")
                    self.d.removeObject(forKey: "wallError")
                    self.apply(file)
                    self.d.set(key, forKey: "wallApplied")
                    self.d.set(file.path, forKey: "wallAppliedPath")
                    self.onChange?()
                }
            }.resume()
        }.resume()
    }

    struct BingImage { let date: String; let base: String; let credit: String; let title: String }

    // 问 Bing：从今天往前第 idx 天开始，取 n 张图的信息（Bing 一次最多给 8 张）；回调在主线程
    func bingList(idx: Int, n: Int, done: @escaping ([BingImage]) -> Void) {
        let api = URL(string: "https://www.bing.com/HPImageArchive.aspx?format=js&idx=\(idx)&n=\(n)&mkt=zh-CN")!
        URLSession.shared.dataTask(with: api) { data, _, err in
            var out: [BingImage] = []
            if let data = data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let imgs = j["images"] as? [[String: Any]] {
                for i in imgs {
                    guard let base = i["urlbase"] as? String, let date = i["startdate"] as? String else { continue }
                    let credit = i["copyright"] as? String ?? ""
                    // 标题：说明里"(©"前面那一段，例："哈姆诺伊上空的北极光，挪威 (© Piotr Krzeslak/Shutterstock)" → "哈姆诺伊上空的北极光，挪威"
                    let title = credit.components(separatedBy: " (©").first?.trimmingCharacters(in: .whitespaces) ?? ""
                    let pretty = date.count == 8 ? "\(date.prefix(4))-\(date.dropFirst(4).prefix(2))-\(date.suffix(2))" : date
                    out.append(BingImage(date: pretty, base: base, credit: credit, title: title))
                }
            } else { print("取 Bing 壁纸失败：\(err?.localizedDescription ?? "看不懂返回的内容")") }
            DispatchQueue.main.async { done(out) }
        }.resume()
    }

    // 下载 Bing 的一张图到 file：先要 4K 原图（3840×2160），没有就要 1920×1080；文件已经有了就不再下；回调在主线程
    func download(_ base: String, to file: URL, done: @escaping (Bool) -> Void) {
        if FileManager.default.fileExists(atPath: file.path) { done(true); return }
        func get(_ suffix: String, _ cb: @escaping (Bool) -> Void) {
            URLSession.shared.downloadTask(with: URL(string: "https://www.bing.com\(base)\(suffix)")!) { tmp, resp, _ in
                let ok = (resp as? HTTPURLResponse)?.statusCode == 200
                if ok, let tmp = tmp { try? FileManager.default.moveItem(at: tmp, to: file) }
                DispatchQueue.main.async { cb(ok && FileManager.default.fileExists(atPath: file.path)) }
            }.resume()
        }
        get("_UHD.jpg") { ok in if ok { done(true) } else { get("_1920x1080.jpg", done) } }
    }

    // 文件名里不能有的字符换成空格
    func safe(_ s: String) -> String {
        s.replacingOccurrences(of: "[/:\\\\]", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    // 把现在的壁纸收藏进壁纸库
    //   Bing 的图 → 名字是"Bing 日期 标题.jpg"，例：Bing 2026-12-20 哈姆诺伊上空的北极光，挪威.jpg
    //   别的图 → 用原来的文件名；库里已经有同名的就不再存
    func saveCurrent() {
        guard !current.isEmpty, FileManager.default.fileExists(atPath: current) else { return }
        let src = URL(fileURLWithPath: current)
        var name = src.lastPathComponent
        if src.deletingLastPathComponent().path == dir.path, name.hasPrefix("unsplash-") {
            name = safe("Unsplash \(today()) \(unsplashCredit)") + ".jpg"
        }
        if src.deletingLastPathComponent().path == dir.path, name.hasPrefix("bing-") {
            let date = String(name.dropFirst(5).prefix(10))
            let title = credit.components(separatedBy: " (©").first ?? ""
            name = safe("Bing \(date) \(title)") + ".jpg"
        }
        let dst = library.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dst.path) { try? FileManager.default.copyItem(at: src, to: dst) }
        print("已收藏到壁纸库：\(dst.path)")
        onChange?()
    }

    struct UnsplashShot: Codable { let date: String; let id: String; let file: String; let name: String; let link: String; let query: String }
    var historyURL: URL { dir.appendingPathComponent("unsplash-history.json") }
    // Unsplash 取到过的图（新的在前），文件已经被删掉的不算
    func unsplashHistory() -> [UnsplashShot] {
        guard let data = try? Data(contentsOf: historyURL), let list = try? JSONDecoder().decode([UnsplashShot].self, from: data) else { return [] }
        return list.filter { FileManager.default.fileExists(atPath: $0.file) }
    }
    func removeHistory(_ id: String) {
        let list = unsplashHistory().filter { $0.id != id }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: historyURL) }
    }
    func addHistory(_ s: UnsplashShot) {
        var list = unsplashHistory().filter { $0.id != s.id }
        list.insert(s, at: 0)
        if let data = try? JSONEncoder().encode(Array(list.prefix(300))) { try? data.write(to: historyURL) }
    }

    // 一张本地图片的中等缩略图（"每日壁纸"窗口的格子用，长边 520 像素）
    private var bigThumbs: [String: NSImage] = [:]
    func bigThumb(_ path: String) -> NSImage? {
        if let t = bigThumbs[path] { return t }
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 520,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        bigThumbs[path] = img
        return img
    }

    // 一张图的小缩略图（菜单里用），用 ImageIO 只解码出小图，不把 4K 原图整张读进内存
    private var thumbs: [String: NSImage] = [:]
    func thumb(_ path: String) -> NSImage? {
        if let t = thumbs[path] { return t }
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 160,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: 64, height: 64 * CGFloat(cg.height) / CGFloat(cg.width)))
        thumbs[path] = img
        return img
    }

    // 检查每块屏幕现在的壁纸是不是"该显示的那张"（固定着 → 固定的那张；没固定 → 这个 App 最后设的那张）：
    //   这个 App 没在管壁纸（来源是"不自动换"并且没固定）→ 什么也不做，不动你自己设的壁纸
    //   某块屏幕不是那张（例：新插上的第二块屏幕还是 macOS 原来的壁纸；开了"显示器具有单独的空间"后切到另一个桌面空间）
    //     → 只给这块屏幕补设；返回 true
    //   都对 → 什么也不做，返回 false
    // 插拔显示器、切换桌面空间时调用，另外每 30 秒调用一次
    @discardableResult
    func syncScreens() -> Bool {
        guard source != "off" || !pinned.isEmpty else { return false }
        let want = pinned.isEmpty ? current : pinned
        guard !want.isEmpty, FileManager.default.fileExists(atPath: want) else { return false }
        var fixed = false
        for screen in NSScreen.screens where NSWorkspace.shared.desktopImageURL(for: screen)?.path != want {
            do {
                try NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: want), for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
                print("补设壁纸：屏幕「\(screen.localizedName)」→ \(want)")
                fixed = true
            } catch { print("补设壁纸失败：屏幕「\(screen.localizedName)」：\(error.localizedDescription)") }
        }
        return fixed
    }

    // 把 url 指向的图片设成每块屏幕的桌面壁纸（等比例放大铺满，多出来的裁掉），记下现在是哪张
    func apply(_ url: URL) {
        for screen in NSScreen.screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
            } catch { print("设壁纸失败：\(error.localizedDescription)") }
        }
        d.set(url.path, forKey: "wallCurrent")
        print("已设壁纸：\(url.path)")
    }
}
