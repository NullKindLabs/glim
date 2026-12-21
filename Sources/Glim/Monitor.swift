import AppKit

struct Monitor: Identifiable, Hashable {
    let id: String
    let name: String
    let vendor: UInt32
    let model: UInt32

    init(id: String, name: String, vendor: UInt32 = 0, model: UInt32 = 0) {
        self.id = id
        self.name = name
        self.vendor = vendor
        self.model = model
    }

    static func externalInfo(_ screen: NSScreen) -> Self? {
        guard let n = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32,
              CGDisplayIsBuiltin(n) == 0,
              let uuid = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return nil }
        return Self(
            id: CFUUIDCreateString(nil, uuid) as String,
            name: screen.localizedName,
            vendor: CGDisplayVendorNumber(n),
            model: CGDisplayModelNumber(n)
        )
    }

    static func externalID(_ screen: NSScreen) -> String? {
        externalInfo(screen)?.id
    }

    static func connected() -> [Self] {
        NSScreen.screens.compactMap(externalInfo)
    }

    static func builtInCount() -> Int {
        NSScreen.screens.filter { screen in
            guard let n = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32 else { return false }
            return CGDisplayIsBuiltin(n) != 0
        }.count
    }
}

struct Level: Equatable {
    let raw: Int
    let maximum: Int
    init?(_ raw: Int, _ maximum: Int) {
        guard (1...65535).contains(maximum), (0...maximum).contains(raw) else { return nil }
        self.raw = raw
        self.maximum = maximum
    }
    var percent: Int { (raw * 100 + maximum / 2) / maximum }
    func target(_ percent: Int) -> Int { (min(100, max(0, percent)) * maximum + 50) / 100 }
}

struct DDC {
    var run: ([String]) -> String? = { args in
        retryRead(args, execute: execute)
    }

    static func retryRead(_ args: [String], execute: ([String]) -> String?) -> String? {
        let first = execute(args)
        if args.contains("set") { return first?.hasPrefix("DDC communication failure") == true ? nil : first }
        guard first == nil || first?.hasPrefix("DDC communication failure") == true else { return first }
        guard args.count >= 4, ["get","max","pair"].contains(args[2]) else { return nil }
        Thread.sleep(forTimeInterval: 0.15)
        return execute(["--read-wait","80"] + args)
    }

    private static func execute(_ args: [String]) -> String? {
        let task = Process(), pipe = Pipe()
        task.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("m1ddc")
        task.arguments = args
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + (args.last == "caps" ? 7 : 3), execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        timeout.cancel()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if task.terminationStatus == 0 { return text }
        if text.hasPrefix("Unsupported VCP code") || text.hasPrefix("DDC communication failure") { return text }
        return nil
    }

    func read(_ id: String, _ key: String) -> Level? {
        guard let max = Int(run(["display",id,"max",key]) ?? ""),
              let value = Int(run(["display",id,"get",key]) ?? "") else { return nil }
        return Level(value, max)
    }

    func apply(_ id: String, brightness: Int?, contrast: Int?) -> Bool {
        var ok = true
        for (key, value) in [("luminance", brightness), ("contrast", contrast)] {
            guard let value else { continue }
            guard let current = read(id, key) else { ok = false; continue }
            let target = current.target(value)
            if current.raw == target { continue }
            guard run(["display",id,"set",key,String(target)]) != nil else { ok = false; continue }
            Thread.sleep(forTimeInterval: 0.12)
            if Int(run(["display",id,"get",key]) ?? "") != target { ok = false }
        }
        return ok
    }
}
