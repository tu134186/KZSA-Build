import Foundation

/// 启动面包屑：每一步往文件追加一行，崩溃日志拿不到时靠它定位
func crumb(_ msg: String) {
    let ts: String = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: Date())
    }()
    let line = "[\(ts)] \(msg)\n"
    let data = line.data(using: .utf8)!

    var paths = ["/var/mobile/Library/KuaiDi/launch.log"]
    try? FileManager.default.createDirectory(atPath: "/var/mobile/Library/KuaiDi",
                                             withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o777])
    if let t = ProcessInfo.processInfo.environment["TMPDIR"] { paths.append(t + "/launch.log") }
    paths.append(NSTemporaryDirectory() + "launch.log")

    for p in paths {
        if FileManager.default.fileExists(atPath: p) {
            if let h = FileHandle(forWritingAtPath: p) {
                h.seekToEndOfFile()
                h.write(data)
                h.closeFile()
            }
        } else {
            try? data.write(to: URL(fileURLWithPath: p))
        }
    }
}