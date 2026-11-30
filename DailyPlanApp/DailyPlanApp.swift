import SwiftUI

/// 入口：带 --mcp 启动时是 MCP 接口（给 AI 用，不开窗口），否则就是正常的 App
@main
enum Launcher {
    static func main() {
        if CommandLine.arguments.contains("--mcp") {
            MCPServer.run()
        } else {
            DailyPlanApp.main()
        }
    }
}

struct DailyPlanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // 只有一个常驻浮动窗口（在 AppDelegate 里建），这里不需要别的窗口
        Settings { EmptyView() }
    }
}
