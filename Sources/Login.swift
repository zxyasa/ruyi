import AppKit
import CryptoKit
import Network

/// 一键登录 OpenRouter:浏览器里登录、点同意,key 自己回到如意,不用抄(官方 OAuth PKCE,2026-12-27 查的文档)。
/// 三道保险:只听本机 127.0.0.1;state 对不上的不理;换 key 要带只有这次登录才有的 verifier
enum Login {
    static let api = "https://openrouter.ai/api/v1", credits = URL(string: "https://openrouter.ai/credits")!
    static let model = "qwen/qwen4-35b-a3b"     // 如意就是照它调的,2026-12-27 每百万输入 0.02 美元
    static let cap = "5"                         // 登录页上预填的花费上限(美元),用户当场能改

    static func random() -> String { var b = [UInt8](repeating: 0, count: 32); _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b); return code(Data(b)) }
    static func code(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    static func challenge(_ verifier: String) -> String { code(Data(SHA256.hash(data: Data(verifier.utf8)))) }
    static func page(_ api: String, port: UInt16, state: String, verifier: String) -> URL {
        var u = URLComponents(string: api.replacingOccurrences(of: "/api/v1", with: "/auth"))!
        u.queryItems = [("callback_url", "http://localhost:\(port)/callback"), ("code_challenge", challenge(verifier)), ("code_challenge_method", "S256"), ("state", state), ("key_label", "Ruyi"), ("limit", cap)].map { URLQueryItem(name: $0.0, value: $0.1) }
        return u.url!
    }
    enum Knock: Equatable { case code(String), denied, stranger }
    /// 浏览器敲门时的第一行「GET /callback?code=…&state=… HTTP/1.1」
    static func read(_ line: String, state: String) -> Knock {
        let w = line.components(separatedBy: " "); guard w.count >= 2, w[0] == "GET", let u = URLComponents(string: w[1]), u.path == "/callback" else { return .stranger }
        func q(_ n: String) -> String { u.queryItems?.first { $0.name == n }?.value ?? "" }
        guard q("state") == state else { return .stranger }      // 别的网页也能敲这扇门:暗号对不上,连「不同意」也不听它的
        return !q("code").isEmpty ? .code(q("code")) : !q("error").isEmpty ? .denied : .stranger
    }

    /// 在本机开一个临时小门等浏览器回来,收到就关
    final class Door: @unchecked Sendable {
        private let q = DispatchQueue(label: "ruyi.login"), state: String, l: NWListener
        private var wait: CheckedContinuation<String, Error>?, over: Result<String, Error>?, told = false
        init(state: String) throws { self.state = state; let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); l = try NWListener(using: p) }
        func open() async throws -> UInt16 {
            l.newConnectionHandler = { [weak self] c in self?.greet(c) }
            return try await withCheckedThrowingContinuation { k in
                l.stateUpdateHandler = { [self] s in
                    guard !told else { return }
                    switch s { case .ready: told = true; k.resume(returning: l.port?.rawValue ?? 0); case .failed(let e): told = true; k.resume(throwing: e); case .cancelled: told = true; k.resume(throwing: CancellationError()); default: break }
                }
                l.start(queue: q)
            }
        }
        private func greet(_ c: NWConnection) {
            c.start(queue: q)
            c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] d, _, _, _ in
                guard let self else { c.cancel(); return }
                let line = d.flatMap { String(data: $0, encoding: .utf8) }?.components(separatedBy: "\r\n").first ?? "", k = Login.read(line, state: self.state)
                let say = k == .stranger ? "" : k == .denied ? L("没有登录。回到如意，想接的时候再点一次。", "Not signed in. Go back to Ruyi and try again when you like.") : L("登录好了。可以关掉这一页，回到如意。", "Signed in. You can close this page and go back to Ruyi.")
                let html = "<!doctype html><meta charset=utf-8><title>如意</title><body style='font:20px -apple-system;display:grid;place-items:center;height:90vh;color:#2a8c5c'><p>\(say)</p>"
                let head = k == .stranger ? "HTTP/1.1 404 Not Found\r\nContent-Length: 0" : "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nReferrer-Policy: no-referrer\r\nContent-Length: \(html.utf8.count)"
                c.send(content: Data((head + "\r\nConnection: close\r\n\r\n" + (k == .stranger ? "" : html)).utf8), completion: .contentProcessed { _ in c.cancel() })
                switch k { case .code(let s): self.end(.success(s)); case .denied: self.end(.failure(Failure(L("没有登录，什么都没改", "Not signed in. Nothing changed")))); case .stranger: break }
            }
        }
        func end(_ r: Result<String, Error>) { q.async { guard self.over == nil else { return }; self.over = r; self.wait?.resume(with: r); self.wait = nil; self.q.asyncAfter(deadline: .now() + 1) { self.l.cancel() } } }
        func code(within s: Double) async throws -> String {
            q.asyncAfter(deadline: .now() + s) { [weak self] in self?.end(.failure(Failure(L("等了 \(Int(s / 60)) 分钟没登录，先停了。再点一次就行", "No sign-in after \(Int(s / 60)) minutes, so I stopped. Click again to retry")))) }
            return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { k in q.async { if let o = self.over { k.resume(with: o) } else { self.wait = k } } } } onCancel: { self.end(.failure(CancellationError())) }
        }
    }

    /// 走一遍登录,返回 key
    static func key(_ api: String = Login.api, within s: Double = 900, open: (URL) -> Void) async throws -> String {
        let state = random(), verifier = random(), d = try Door(state: state), port = try await d.open()
        open(page(api, port: port, state: state, verifier: verifier))
        let c = try await d.code(within: s)
        var r = URLRequest(url: URL(string: api + "/auth/keys")!); r.httpMethod = "POST"; r.timeoutInterval = 30; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["code": c, "code_verifier": verifier, "code_challenge_method": "S256"])
        let (b, resp) = try await Brain.web.data(for: r), n = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard n == 200, let k = (try? JSONSerialization.jsonObject(with: b) as? [String: Any])?["key"] as? String, !k.isEmpty else { throw Failure(L("OpenRouter 没给 key(\(n))，再点一次试试", "OpenRouter didn’t return a key (\(n)). Try again")) }
        return k
    }
    /// 正在等的那一页。新用户注册完常被带去 OpenRouter 自己的首页,回不到「同意」(12/27 他真遇到),要能再打开
    @MainActor static var page: URL?
    /// 登录 → 存进钥匙串 → 选上它 → 用假界面考一下。考不过也留着登录,把原因说清楚
    @MainActor static func connect() async throws -> String {
        defer { page = nil }; let k = try await key { page = $0; NSWorkspace.shared.open($0) }; page = nil
        var all = Prefs.sources; guard let i = all.firstIndex(where: { $0.id == "openrouter" }) else { throw Failure(L("设置里没有 OpenRouter", "OpenRouter is missing from the settings")) }
        all[i].base = api; if all[i].model.isEmpty { all[i].model = model; all[i].pixel = false }
        try all[i].save(key: k); Prefs.sources = all; Prefs.current = all[i]; NSApp.activate()
        let (s, note) = try await Calibrate.run(all[i]); all[i] = s; Prefs.sources = all; return note
    }
    static func test() -> [String] {
        var bad: [String] = []; func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        want("PKCE 算法", challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")      // RFC 7636 附录 B
        want("收对的", read("GET /callback?code=abc&state=s1 HTTP/1.1", state: "s1") == .code("abc"))
        want("state 不对", read("GET /callback?code=abc&state=zz HTTP/1.1", state: "s1") == .stranger)
        want("没有 state", read("GET /callback?code=abc HTTP/1.1", state: "s1") == .stranger)
        want("别的网址", read("GET /favicon.ico HTTP/1.1", state: "s1") == .stranger && read("POST /callback?code=a&state=s1 HTTP/1.1", state: "s1") == .stranger)
        want("不同意", read("GET /callback?error=access_denied&state=s1 HTTP/1.1", state: "s1") == .denied); want("别人替你说不同意", read("GET /callback?error=access_denied HTTP/1.1", state: "s1") == .stranger)
        let u = page(api, port: 5123, state: "s", verifier: "v"); want("登录网址", u.host() == "openrouter.ai" && u.path() == "/auth" && u.absoluteString.contains("localhost:5123/callback") && u.absoluteString.contains("limit=5"))
        return bad
    }
}
