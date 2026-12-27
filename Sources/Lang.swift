import Foundation

/// 界面语言:中文 / English / 跟随系统。只管如意自己写的字和固定口语;模型回答一直跟着用户说的语言走
enum Lang: String, CaseIterable {
    case auto, zh, en
    static var pick: Lang { get { Prefs.d.string(forKey: "language").flatMap(Lang.init) ?? .auto } set { Prefs.d.set(newValue.rawValue, forKey: "language") } }
    /// 系统首选语言是中文才用中文,其它语言的系统一律英文
    static var chinese: Bool { pick == .auto ? Lang.system : pick == .zh }
    static let system = (CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String])?.first?.hasPrefix("zh") ?? false
}
/// 两种说法并排写,漏翻一眼看得见
func L(_ zh: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String { Lang.chinese ? zh() : en() }
extension Notification.Name { static let language = Notification.Name("ruyi.language") }
