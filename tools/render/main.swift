import AppKit
// Command line renderer for tests (no sandbox): toolpath-render in.file out.png [w h] [layer]
_ = NSApplication.shared
exit(renderToFile(Array(CommandLine.arguments.dropFirst())))
