import AppKit
import SwiftUI

/// 国内用户的接法:阿里云百炼。它没有一键登录,只能抄一次 key,所以把路铺到最短:打开申请页 → 复制 → 回来点「粘贴」,自己存、自己考。
/// 模型和 OpenRouter 上用的是同一个(2026-12-27 实测:关掉思考 4/4 点准、每步约 2.5 秒;开着思考 1/4)
enum Bailian {
    static let api = "https://dashscope.aliyuncs.com/compatible-mode/v1", model = "qwen4-35b-a3b"
    /// 2026-12-27 都用如意的考题考过两遍,每遍 4/4;qwen3.6-flash 有一遍点偏,没列。只考了点得准不准,没比谁更会办事
    static var picks: [(name: String, model: String)] { [
        (L("推荐 · Qwen4 35B", "Recommended · Qwen4 35B"), model), (L("最便宜 · Qwen3.7 Flash", "Cheapest · Qwen3.7 Flash"), "qwen3.7-flash"),
        (L("Qwen3.8 Flash", "Qwen3.8 Flash"), "qwen3.8-flash"), (L("Qwen3.7 Plus（价钱约 5 倍）", "Qwen3.7 Plus (about 5× the price)"), "qwen3.7-plus"),
        (L("旗舰 · Qwen4 Max（价钱约 25 倍）", "Flagship · Qwen4 Max (about 25× the price)"), "qwen4-max")] }
    static let page = URL(string: "https://bailian.console.aliyun.com/cn-beijing/model/settings/api-key")!
    /// 剪贴板里的东西像不像能用的 key;不像就说清楚差在哪
    static func clean(_ s: String) throws -> String {
        let k = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.hasPrefix("sk-"), k.contains(where: { "*•…".contains($0) }) { throw Failure(L("复制到的是打了星号的 key。完整的只在新建时显示一次，请再建一把，当场复制", "That key is masked with asterisks. The full key is shown only once, so create a new one and copy it right away")) }
        if k.hasPrefix("sk-sp-") { throw Failure(L("这是套餐专用的 key，这里用不了。请在百炼的「API Key」页新建一把普通的", "That key only works with a subscription plan. Create a regular one on the API Key page")) }
        guard k.range(of: "^sk-[A-Za-z0-9._-]{16,300}$", options: .regularExpression) != nil else { throw Failure(L("复制到的不像 key。它以 sk- 开头，是一长串字母和数字", "That doesn’t look like a key. It starts with sk- followed by a long string of letters and numbers")) }
        return k
    }
    /// 存 → 考 → 选上。考不过就把原来的 key 放回去,也不改用哪个
    @MainActor static func connect(_ text: String) async throws -> String {
        let k = try clean(text); var all = Prefs.sources
        guard let i = all.firstIndex(where: { $0.id == "dashscope" }) else { throw Failure(L("设置里没有通义千问", "Qwen is missing from the settings")) }
        all[i].base = api; if !picks.contains(where: { $0.model == all[i].model }) { all[i].model = model }; all[i].pixel = false
        let old = all[i].key; try all[i].save(key: k)
        do { let (s, note) = try await Calibrate.run(all[i]); all[i] = s; Prefs.sources = all; Prefs.current = s; return note } catch { try? all[i].save(key: old ?? ""); throw error }
    }
    /// 百炼特有的几种报错,说人话并指路;不是这些就返回 nil
    static func explain(_ code: String, _ text: String) -> String? {
        let t = (code + " " + text).lowercased()
        if t.contains("arrearage") || t.contains("good standing") { return L("阿里云账户欠费或没有余额。到阿里云充值后再试", "Your Alibaba Cloud account is overdue or out of credit. Top it up and try again") }
        if t.contains("freetieronly") { return L("百炼的免费额度用完了。想继续用，到百炼控制台关掉「免费额度用完即停」，之后按用量收费", "Your free quota is used up. To continue, turn off “stop when free quota ends” in the Bailian console; usage is then billed") }
        if t.contains("not activated") || t.contains("unpurchased") { return L("百炼还没开通。到百炼控制台点「开通」再试", "Model Studio isn’t activated yet. Activate it in the Bailian console and try again") }
        if t.contains("model.accessdenied") || t.contains("model access denied") { return L("这把 key 没有用这个模型的权限。新建 key 时，业务空间选默认、权限选全部", "This key can’t use the model. Create one with the default workspace and full permissions") }
        if t.contains("data_inspection") || t.contains("datainspection") { return L("阿里云的内容审查拦下了这一步，换个说法或换个画面再试", "Alibaba Cloud’s content filter blocked this step. Try different wording or a different screen") }
        return nil
    }
    static func test() -> [String] {
        var bad: [String] = []; func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        let good = "sk-" + String(repeating: "a1", count: 16); want("收好的 key", (try? clean("  \(good)\n")) == good)
        for x in ["", "你好", "sk-012****cdef", "sk-sp-" + String(repeating: "a1", count: 12), "https://bailian.console.aliyun.com", "sk-short"] { want("不收「\(x)」", (try? clean(x)) == nil) }
        want("认得欠费", explain("Arrearage", "") != nil); want("认得免费用完", explain("AllocationQuota.FreeTierOnly", "") != nil); want("别的不乱认", explain("invalid_api_key", "Invalid API-key provided.") == nil)
        return bad
    }
}

/// 三步引导,欢迎页和设置共用
struct BailianGuide: View {
    @Binding var busy: Bool
    var done: (String) -> Void
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, L("登录阿里云，没有账户就注册一个，做好实名认证", "Sign in to Alibaba Cloud. New accounts need real-name verification")) { Button(L("打开百炼", "Open Bailian")) { NSWorkspace.shared.open(Bailian.page) } }
            step(2, L("点「创建 API Key」，都用默认的，点「确定」，再点复制。完整的 key 只显示这一次", "Click 创建 API Key, keep the defaults, click 确定, then copy it. The full key is shown only once")) { EmptyView() }
            step(3, L("回到这里粘贴，我来接好并试一下", "Come back and paste it. I’ll connect and test it")) {
                if busy { ProgressView().controlSize(.small) } else { PasteButton(payloadType: String.self) { l in Task { @MainActor in if let t = l.first { paste(t) } } } }
            }
            if !note.isEmpty { Text(note).font(.callout).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func step<V: View>(_ n: Int, _ t: String, @ViewBuilder _ v: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "\(n).circle.fill").foregroundStyle(Color.jade); Text(t).font(.callout).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 8); v() }
    }
    private func paste(_ t: String) {
        guard !busy else { return }; busy = true; note = L("在试…用一张假界面，不发你的屏幕", "Testing with a fake window. Your screen is not sent")
        Task { @MainActor in do { let n = try await Bailian.connect(t); note = n; done(n) } catch { note = "❌ \(error.localizedDescription)" }; busy = false }
    }
}
