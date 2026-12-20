// 壁纸自动更换（照 Game Life 横幅"每天换一张"的做法）
//
// 设置都存在 UserDefaults（com.solomenn.snow）里：
//   wallSource：壁纸从哪里来，默认 "off"
//     "off"    → 不自动换，用你自己的壁纸
//     "bing"   → 每天一张 Bing 壁纸
//     "folder" → 每天从 wallFolder 这个文件夹按名字顺序换一张
//   wallFolder：选的文件夹的完整路径，默认空
//   wallShift：文件夹模式下点过几次"换一张"，默认 0；每点一次 +1，往后挪一张
//   bingDate / bingIdx：Bing 模式下今天点过几次"换一张"。bingDate 不是今天 → 当作 0（新的一天回到今天的图）
//   wallApplied：上次设好壁纸时的"来源|日期|挪了几张|文件夹"，和这次算出来的一样就不再设（同一天不重复取）
//   wallOriginal：第一次自动换之前你自己的壁纸路径；选回"不自动换"时换回它
//
// 例：选了"每天从文件夹换一张"，文件夹里有 a.jpg、b.jpg、c.jpg
//   今天是 1970-01-01 以来的第 20442 天 → 20442 除以 3 余 0 → 用 a.jpg；明天余 1 → b.jpg
//   今天点一次"换一张" → wallShift = 1 → (20442 + 1) 除以 3 余 1 → 马上换成 b.jpg
import AppKit

final class Wallpaper {
    let d = UserDefaults.standard
    var source: String { d.string(forKey: "wallSource") ?? "off" }
    var folder: String { d.string(forKey: "wallFolder") ?? "" }
    // Bing 今天这张图的说明（地点、摄影师），显示在菜单里；没取到时是空
    var credit: String = UserDefaults.standard.string(forKey: "bingCredit") ?? ""
    var onChange: (() -> Void)?
    private var busy = false

    // 存下载的 Bing 图：~/Library/Application Support/Snow/
    let dir: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Snow", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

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

    // 选来源：记住；第一次从"不自动换"改成别的时，先记下你自己现在的壁纸；改回"不自动换"时换回它
    func setSource(_ s: String) {
        if source == "off" && s != "off", let main = NSScreen.main, let cur = NSWorkspace.shared.desktopImageURL(for: main) {
            d.set(cur.path, forKey: "wallOriginal")
        }
        d.set(s, forKey: "wallSource")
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

    // "换一张"：文件夹 → 往后挪一张；Bing → 今天往前再取一天的图（Bing 最多给最近 8 天，第 8 次回到今天）
    func next() {
        if source == "folder" { d.set(d.integer(forKey: "wallShift") + 1, forKey: "wallShift") }
        if source == "bing" { d.set(today(), forKey: "bingDate"); d.set((bingIdx + 1) % 8, forKey: "bingIdx") }
        update(force: true)
    }

    // 启动时、每 10 分钟、电脑醒来时调用：算出今天该用哪张，和上次设的不一样才去设
    func update(force: Bool = false) {
        let key = [source, today(), String(d.integer(forKey: "wallShift")), String(bingIdx), folder].joined(separator: "|")
        if source == "off" || busy { return }
        if !force && d.string(forKey: "wallApplied") == key { return }
        if source == "folder" {
            let fm = FileManager.default
            let exts = ["jpg", "jpeg", "png", "heic", "webp", "tif", "tiff", "gif", "bmp"]
            let names = ((try? fm.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { exts.contains(($0 as NSString).pathExtension.lowercased()) }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            guard !names.isEmpty else { print("文件夹里没有图片：\(folder)"); return }
            let i = (dayNumber() + d.integer(forKey: "wallShift")) % names.count
            apply(URL(fileURLWithPath: folder).appendingPathComponent(names[i]))
            d.set(key, forKey: "wallApplied")
            return
        }
        // Bing：问今天（往前 bingIdx 天）是哪张图 → 下载 4K 版（没有就下 1920×1080）→ 设成壁纸
        busy = true
        let idx = bingIdx
        let api = URL(string: "https://www.bing.com/HPImageArchive.aspx?format=js&idx=\(idx)&n=1&mkt=zh-CN")!
        URLSession.shared.dataTask(with: api) { [weak self] data, _, err in
            guard let self = self else { return }
            guard let data = data,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let img = (j["images"] as? [[String: Any]])?.first,
                  let base = img["urlbase"] as? String else {
                print("取 Bing 壁纸失败：\(err?.localizedDescription ?? "看不懂返回的内容")")
                DispatchQueue.main.async { self.busy = false }
                return
            }
            let date = img["startdate"] as? String ?? self.today()
            let credit = img["copyright"] as? String ?? ""
            let file = self.dir.appendingPathComponent("bing-\(date).jpg")
            let finish = {
                DispatchQueue.main.async {
                    self.busy = false
                    guard FileManager.default.fileExists(atPath: file.path) else { return }
                    self.credit = credit
                    self.d.set(credit, forKey: "bingCredit")
                    self.apply(file)
                    self.d.set(key, forKey: "wallApplied")
                    self.onChange?()
                }
            }
            if FileManager.default.fileExists(atPath: file.path) { finish(); return }
            let get: (String, @escaping (Bool) -> Void) -> Void = { suffix, cb in
                URLSession.shared.downloadTask(with: URL(string: "https://www.bing.com\(base)\(suffix)")!) { tmp, resp, _ in
                    let ok = (resp as? HTTPURLResponse)?.statusCode == 200
                    if ok, let tmp = tmp { try? FileManager.default.moveItem(at: tmp, to: file) }
                    cb(ok && FileManager.default.fileExists(atPath: file.path))
                }.resume()
            }
            get("_UHD.jpg") { ok in if ok { finish() } else { get("_1920x1080.jpg") { _ in finish() } } }
        }.resume()
    }

    // 把 url 指向的图片设成每块屏幕的桌面壁纸（等比例放大铺满，多出来的裁掉）
    func apply(_ url: URL) {
        for screen in NSScreen.screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
            } catch { print("设壁纸失败：\(error.localizedDescription)") }
        }
        print("已设壁纸：\(url.path)")
    }
}
