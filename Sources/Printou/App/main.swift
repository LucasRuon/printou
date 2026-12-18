import AppKit

if let i = CommandLine.arguments.firstIndex(of: "--selftest") {
    let dir = CommandLine.arguments.count > i + 1
        ? URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
        : FileManager.default.temporaryDirectory.appendingPathComponent("printou-selftest", isDirectory: true)
    let code = MainActor.assumeIsolated { SelfTest.run(outputDir: dir) }
    exit(code)
}

MainActor.assumeIsolated {
    let app = PrintouApplication.shared // the UI tests use the same application
    if CommandLine.arguments.contains("--selftest-ui") { SelfTestUI.run(app) }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
