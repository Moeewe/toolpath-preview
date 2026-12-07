import AppKit

/// --render in.file out.png [w h] [layer]
func renderToFile(_ args: [String]) -> Int32 {
    guard args.count >= 2 else { print("usage: --render in.file out.png [width height] [layer]"); return 2 }
    let w = args.count >= 4 ? Double(args[2]) ?? 1200 : 1200
    let h = args.count >= 4 ? Double(args[3]) ?? 800 : 800
    do {
        let start = Date()
        let p = try Toolpath.load(url: URL(fileURLWithPath: args[0]))
        let parse = Date().timeIntervalSince(start)
        let v = ViewerView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        v.appearance = NSAppearance(named: .aqua)
        v.program = p
        if args.count >= 5, let l = Int(args[4]) { v.canvas.upToLayer = l }
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return 1 }
        v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[1]))
        // thumbnail beside it
        let side = 256
        if let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            Renderer.drawThumbnail(p, in: ctx, size: CGSize(width: side, height: side))
            if let img = ctx.makeImage() {
                let r = NSBitmapImageRep(cgImage: img)
                try r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[1].replacingOccurrences(of: ".png", with: "-thumb.png")))
            }
        }
        print("\(p.name): \(p.format) \(p.machine) process \(p.process) step \(p.stepMode) unresolved \(p.unresolved) spindle \(p.spindle ?? 0) tools \(p.tools.sorted()) lines \(p.lines) moves \(p.moves) print \(p.printMoves) layers \(p.layerCount) header \(p.headerLayers.map(String.init) ?? "-") printLen \(Int(p.printLength)) travel \(Int(p.travelLength)) time \(Int(p.seconds)) file \(p.fileSeconds.map { String(Int($0)) } ?? "-") temps \(p.nozzleTemp ?? 0)/\(p.bedTemp ?? 0) fan \(p.fan ?? 0) bad \(p.badNumbers) below0 \(p.belowZero) tilted \(p.tilted) bbox \(p.minP) \(p.maxP) parse \(String(format: "%.2f", parse)) s")
        return 0
    } catch {
        print("error: \(error.localizedDescription)")
        return 1
    }
}

