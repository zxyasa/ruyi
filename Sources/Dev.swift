import Foundation

/// 启动参数和环境变量只从这里读。如意有录屏、控制电脑、听声音的权限,别的程序不该能用一个启动参数借走。
/// 正式版只认下面三个:不看屏幕、不动手、不读文件。其余只在 `./build.sh test` 编出来的测试版里有用。
enum Dev {
    #if RUYI_TEST
    static let on = true
    #else
    static let on = false
    #endif
    static let harmless: Set = ["--selftest", "--check", "--spec"]
    static let args = allowed(CommandLine.arguments, on)
    static func allowed(_ a: [String], _ on: Bool) -> [String] { on ? a : Array(a.prefix(1)) + a.dropFirst().filter(harmless.contains) }
    static func env(_ name: String) -> String? { on ? ProcessInfo.processInfo.environment[name] : nil }
}
