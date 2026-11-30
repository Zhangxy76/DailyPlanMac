import Foundation
import AppKit

/// `DailyPlan --mcp`：MCP 接口（stdio，一行一个 JSON-RPC 消息）。
/// 自己不碰数据：把 AI 的指令转给正在运行的 DailyPlan App（本机入口），App 没开就先把它打开。
/// stdout 只能写协议消息，日志写到 stderr。
enum MCPServer {
    static let serverVersion = "1.0"

    static func run() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let data = trimmed.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
                continue
            }
            handle(msg)
        }
        exit(0)
    }

    private static func handle(_ msg: [String: Any]) {
        let id = msg["id"]                       // 没有 id 的是通知，不用回
        let method = msg["method"] as? String ?? ""
        let params = msg["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let version = params["protocolVersion"] as? String ?? "2025-06-18"
            reply(id, ["protocolVersion": version,
                       "capabilities": ["tools": [:] as [String: Any]],
                       "serverInfo": ["name": "dailyplan", "version": serverVersion],
                       "instructions": "DailyPlan（每日计划）App 的接口：查书架、查今天要做什么、打勾、加任务、写备注、导入新书、计时。不能删除任何东西。"])
        case "ping":
            reply(id, [:])
        case "tools/list":
            reply(id, ["tools": AppTools.schemas])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            let (text, isError) = forward(name, args)
            reply(id, ["content": [["type": "text", "text": text]], "isError": isError])
        default:
            if id != nil {
                send(["jsonrpc": "2.0", "id": id!, "error": ["code": -32601, "message": "Method not found: \(method)"]])
            }
        }
    }

    private static func reply(_ id: Any?, _ result: [String: Any]) {
        guard let id else { return }
        send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func send(_ obj: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else { return }
        print(s)
        fflush(stdout)
    }

    private static func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

    // MARK: - 转发给 App

    private static func forward(_ tool: String, _ args: [String: Any]) -> (String, Bool) {
        if let r = post(tool, args) { return r }
        // 连不上：多半是 App 没开，打开它再试
        launchApp()
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.25)
            if let r = post(tool, args) { return r }
        }
        return ("连不上 DailyPlan App。请先打开“每日计划”，再试一次。", true)
    }

    /// 返回 nil = 连不上（要重试）；否则是 (文字, 是否出错)
    private static func post(_ tool: String, _ args: [String: Any]) -> (String, Bool)? {
        guard let d = try? Data(contentsOf: LocalAPI.infoURL),
              let info = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let port = info["port"] as? Int, let token = info["token"] as? String,
              let url = URL(string: "http://127.0.0.1:\(port)/call") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue(token, forHTTPHeaderField: "X-Token")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["tool": tool, "args": args])

        let sem = DispatchSemaphore(value: 0)
        var out: (String, Bool)?
        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            guard err == nil, let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if let e = obj["error"] as? String { out = (e, true) }
            else { out = ((obj["result"] as? String) ?? "", false) }
        }.resume()
        _ = sem.wait(timeout: .now() + 15)
        return out
    }

    private static func launchApp() {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else { log("不是在 App 包里运行，没法自动打开 App"); return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = false
        #if DEBUG
        if let dir = UserDefaults.standard.string(forKey: "dataDir") {
            cfg.arguments = ["-dataDir", dir, "-loginItemUserDisabled", "YES", "-openBookWindows", "()"]
            cfg.createsNewApplicationInstance = true    // 测试用：正式 App 开着时也另起一个测试实例
        }
        #endif
        let sem = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, err in
            if let err { log("打开 App 失败：\(err)") }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10)
    }
}
