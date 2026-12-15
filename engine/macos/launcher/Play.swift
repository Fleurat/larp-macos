// Play.app: a thin window over config/ and engine/macos/ (setup.sh, run.sh, src/status.sh).
// It sets up (each missing piece has its own button in Status; "Set up", in Play's place, runs setup.sh),
// plays (run.sh) and stops
// (SIGTERM to the game, never a forced kill), and edits config/macos.ini and config/options.ini line by line.
// It never touches engine/larp/ and never edits the F10 settings (user/data). Built by build.sh beside it.

import AppKit
import Darwin
import SwiftUI

// MARK: - Where things are

struct Paths {
    let root: URL
    var macos: URL { root.appendingPathComponent("engine/macos") }
    var config: URL { root.appendingPathComponent("config") }
    var user: URL { root.appendingPathComponent("user") }
    var macosIni: URL { config.appendingPathComponent("macos.ini") }
    var optionsIni: URL { config.appendingPathComponent("options.ini") }
    var runSh: URL { macos.appendingPathComponent("run.sh") }
    var setupSh: URL { macos.appendingPathComponent("setup.sh") }
    var statusSh: URL { macos.appendingPathComponent("src/status.sh") }
    var logs: URL { user.appendingPathComponent("logs") }
    var playLog: URL { logs.appendingPathComponent("play.log") }
    var launcherLog: URL { logs.appendingPathComponent("launcher.log") }
    var taskLog: URL { logs.appendingPathComponent("setup.log") }

    /// The larp-macos folder Play.app sits in. A downloaded (quarantined) app is run by macOS from a random
    /// read-only copy (App Translocation): its real place is asked of the Security framework.
    static func find() -> (Paths?, translocated: URL?) {
        var app = Bundle.main.bundleURL
        var moved: URL? = nil
        if app.path.contains("/AppTranslocation/"), let original = originalURL(of: app) {
            moved = original
            app = original
        }
        let root = app.deletingLastPathComponent()
        let ok = FileManager.default.fileExists(atPath: root.appendingPathComponent("engine/macos/run.sh").path)
        return (ok ? Paths(root: root) : nil, moved)
    }

    private static func originalURL(of url: URL) -> URL? {
        guard let lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(lib, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let f = unsafeBitCast(sym, to: Original.self)
        return f(url as CFURL, nil)?.takeRetainedValue() as URL?
    }
}

// MARK: - ini files, line by line

/// key = value files as run.sh reads them: a line that starts with ; or # is a comment, and so is what
/// follows " ;" on a line. Every line not changed is written back as it was.
enum Ini {
    static func lines(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    static func save(_ lines: [String], _ url: URL) {
        try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// (key, value, inline comment) of a line that is not commented out. game_dir's and crossover_app's
    /// values are paths, taken as they are to the end of the line.
    static func parse(_ line: String) -> (String, String, String)? {
        let raw = line.replacingOccurrences(of: "\r", with: "")
        var t = raw
        var comment = ""
        if let r = t.range(of: #"\s;.*$"#, options: .regularExpression) { comment = String(t[r]); t.removeSubrange(r) }
        t = t.trimmingCharacters(in: .whitespaces)
        guard !t.hasPrefix(";"), !t.hasPrefix("#"), let eq = t.firstIndex(of: "=") else { return nil }
        let key = t[..<eq].trimmingCharacters(in: .whitespaces)
        if key == "game_dir" || key == "crossover_app", let e = raw.firstIndex(of: "=") {
            return (key, raw[raw.index(after: e)...].trimmingCharacters(in: .whitespaces), "")
        }
        let value = t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        return (key, value, comment.trimmingCharacters(in: .whitespaces))
    }

    static func value(_ lines: [String], _ key: String) -> String? {
        for l in lines { if let (k, v, _) = parse(l), k == key { return v } }
        return nil
    }

    /// A plain key (game_dir, console, resolution...): its line becomes "key = value" in place.
    static func set(_ lines: [String], _ key: String, _ value: String) -> [String] {
        var out = lines
        let line = value.isEmpty ? "\(key) =" : "\(key) = \(value)"
        if let i = out.firstIndex(where: { parse($0)?.0 == key }) { out[i] = line } else { out.append(line) }
        return out
    }

    /// A switch of macos.ini (an environment variable): set, its line is taken out of comment with the
    /// value; nil, it is commented out again with its default. The line's own comment stays.
    static func setSwitch(_ lines: [String], _ key: String, _ value: String?, default def: String) -> [String] {
        var out = lines
        let pattern = "^\\s*;?\\s*\(NSRegularExpression.escapedPattern(for: key))\\s*="
        let i = out.firstIndex { $0.range(of: pattern, options: .regularExpression) != nil }
        var comment = ""
        if let i, let r = out[i].range(of: #"\s;.*$"#, options: .regularExpression) {
            comment = out[i][r].trimmingCharacters(in: .whitespaces)
        }
        func pad(_ s: String, _ n: Int) -> String { s.count >= n ? s + " " : s + String(repeating: " ", count: n - s.count) }
        let body: String
        if let value { body = pad(key, 25) + "= " + (comment.isEmpty ? value : pad(value, 11) + comment) }
        else { body = ";" + pad(key, 24) + "= " + (comment.isEmpty ? def : pad(def, 11) + comment) }
        if let i { out[i] = body } else { out.append(body) }
        return out
    }
}

// MARK: - The launcher's state

@MainActor
final class Launcher: ObservableObject {
    let paths: Paths?
    @Published var status: [String: String] = [:]
    @Published var loaded = false

    // config/macos.ini
    @Published var gameDir = ""
    @Published var console = "series-s"
    @Published var frameRate = ""          // "" (the in-game menu's), 30, 40, 60: LARP_FRAME_RATE
    @Published var scaling = "aspect"      // LARP_SCALING
    @Published var gameMode = false        // LARP_GAME_MODE
    @Published var speedUp = true          // LARP_TRAP_FREE (patch 0025, with 0033); on unless set to 0
    @Published var showAdvanced = false
    // config/options.ini
    @Published var resolution = "default"
    @Published var ultimate = true
    @Published var vcp = true
    @Published var streamBudget = "default"

    @Published var running = false         // the game's process is there (started here or from Terminal)
    @Published var starting = false        // run.sh started here and still running
    @Published var task: String? = nil      // a setup task in progress, by name
    @Published var output = ""              // the last lines of run.sh's or the task's output

    private var runProcess: Process?
    private var taskProcess: Process?
    private var timer: Timer?

    init() {
        let (paths, translocated) = Paths.find()
        self.paths = paths
        if let paths, let translocated {
            // Opened where it was unzipped: run from the real folder from now on. The user has just allowed it,
            // so the folder's quarantine flag is taken off and the app opened again from there.
            let x = Process()
            x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            x.arguments = ["-dr", "com.apple.quarantine", paths.root.path]
            try? x.run(); x.waitUntilExit()
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", translocated.path]
            try? open.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
            return
        }
        guard paths != nil else { return }
        load()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: reading

    func load() {
        guard let paths else { return }
        loaded = false
        let m = Ini.lines(paths.macosIni)
        gameDir = Ini.value(m, "game_dir") ?? ""
        console = (Ini.value(m, "console") ?? "").lowercased() == "series-x" ? "series-x" : "series-s"
        frameRate = Ini.value(m, "LARP_FRAME_RATE") ?? ""
        scaling = Ini.value(m, "LARP_SCALING") == "stretch" ? "stretch" : "aspect"
        gameMode = Ini.value(m, "LARP_GAME_MODE") == "1"
        speedUp = Ini.value(m, "LARP_TRAP_FREE") != "0"
        // 1.7's experimental switch set LARP_WIDE_COPY with LARP_TRAP_FREE. Since 1.8 the wide copies are a
        // switch of their own, off (with them the speed-up loaded textures late): the pair is taken back once.
        if Ini.value(m, "LARP_TRAP_FREE") == "1", Ini.value(m, "LARP_WIDE_COPY") == "1" {
            Ini.save(Ini.setSwitch(m, "LARP_WIDE_COPY", nil, default: "0"), paths.macosIni)
        }
        let o = Ini.lines(paths.optionsIni)
        resolution = (Ini.value(o, "resolution") ?? "default").lowercased()
        let budget = (Ini.value(o, "stream_budget") ?? "default").lowercased()
        streamBudget = budget == "default" ? "" : budget    // empty field: the game's own
        let lic = (Ini.value(o, "licenses") ?? "all").lowercased()
        ultimate = lic == "all" || lic.contains("ultimate")
        vcp = lic == "all" || lic.contains("vcp")
        DispatchQueue.main.async { self.loaded = true }
    }

    func refresh() {
        guard let paths else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [paths.statusSh.path]
        p.currentDirectoryURL = paths.root
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { _ in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            var s: [String: String] = [:]
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                if let eq = line.firstIndex(of: "=") { s[String(line[..<eq])] = String(line[line.index(after: eq)...]) }
            }
            Task { @MainActor in self.status = s; self.running = s["running"] == "1" || self.running }
        }
        try? p.run()
    }

    private func tick() {
        running = !gamePids().isEmpty || starting
        if let url = starting ? paths?.launcherLog : (task != nil ? paths?.taskLog : nil) {
            output = Self.tail(url, 12)
        }
    }

    static func tail(_ url: URL, _ n: Int) -> String {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s.split(separator: "\n", omittingEmptySubsequences: false).suffix(n + 1).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The game's Wine processes, by their own name as Wine shows it (Y:\...\larp-mac.exe).
    func gamePids() -> [pid_t] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Ao", "pid=,comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasSuffix("\\larp-mac.exe"), let sp = t.firstIndex(of: " ") else { return nil }
            return pid_t(t[..<sp])
        }
    }

    // MARK: writing the settings

    func saveMacos() {
        guard loaded, let paths else { return }
        var m = Ini.lines(paths.macosIni)
        m = Ini.set(m, "game_dir", gameDir)
        m = Ini.set(m, "console", console)
        m = Ini.setSwitch(m, "LARP_FRAME_RATE", frameRate.isEmpty ? nil : frameRate, default: "")
        m = Ini.setSwitch(m, "LARP_SCALING", scaling == "stretch" ? "stretch" : nil, default: "aspect")
        m = Ini.setSwitch(m, "LARP_GAME_MODE", gameMode ? "1" : nil, default: "0")
        m = Ini.setSwitch(m, "LARP_TRAP_FREE", speedUp ? nil : "0", default: "1")
        Ini.save(m, paths.macosIni)
    }

    func saveOptions() {
        guard loaded, let paths else { return }
        var o = Ini.lines(paths.optionsIni)
        o = Ini.set(o, "resolution", resolution)
        o = Ini.set(o, "licenses", ultimate && vcp ? "all" : ultimate ? "ultimate" : vcp ? "vcp" : "none")
        let budget = streamBudget.trimmingCharacters(in: .whitespaces)
        o = Ini.set(o, "stream_budget", (Int(budget) ?? 0) > 0 ? budget : "default")
        Ini.save(o, paths.optionsIni)
    }

    func chooseGameFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "The game's folder: the one with game_scarlett_master.exe"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        gameDir = url.path
        saveMacos()
        refresh()
    }

    func chooseCrossOver() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "CrossOver Preview with D3DMetal 4"
        guard panel.runModal() == .OK, let url = panel.url, let paths else { return }
        let value = url.path == "/Applications/CrossOver Preview.app" ? "" : url.path
        Ini.save(Ini.set(Ini.lines(paths.macosIni), "crossover_app", value), paths.macosIni)
        refresh()
    }

    // MARK: setup

    /// LARP_SKIP_CHECKS=1 (config/macos.ini or the environment): a Mac, CrossOver or game version that fails its
    /// check is let through, as run.sh and setup.sh let it, untested. What cannot work at all still stops it.
    var skipped: Bool { status["checks_skipped"] == "1" }
    private var macUsable: Bool { status["mac_ok"] == "1" || skipped }
    private var crossoverUsable: Bool {
        let c = status["crossover_state"] ?? ""
        return ["tested", "newer-untested", "older-untested"].contains(c) || (skipped && c == "too-old")
    }
    private var gameUsable: Bool { status["game_state"] == "ok" || (skipped && status["game_state"] == "unsupported") }

    var canFinishSetup: Bool {
        macUsable && status["rosetta"] == "1" && status["python"] == "1" && crossoverUsable && gameUsable
    }

    var ready: Bool { canFinishSetup && status["bottle_ok"] == "1" && status["programs_ok"] == "1" }

    /// Runs a command for setup, its output in user/logs/setup.log (shown while it runs).
    func runTask(_ name: String, _ executable: String, _ args: [String]) {
        guard let paths, task == nil else { return }
        try? FileManager.default.createDirectory(at: paths.logs, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: paths.taskLog.path, contents: nil)
        guard let log = try? FileHandle(forWritingTo: paths.taskLog) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        p.currentDirectoryURL = paths.root
        p.standardOutput = log
        p.standardError = log
        p.standardInput = FileHandle.nullDevice
        p.terminationHandler = { proc in
            Task { @MainActor in
                self.output = Self.tail(paths.taskLog, 12) + "\n\(name): " + (proc.terminationStatus == 0 ? "done" : "ended with code \(proc.terminationStatus)")
                self.task = nil
                self.taskProcess = nil
                self.load()
                self.refresh()
            }
        }
        task = name
        output = ""
        taskProcess = p
        try? p.run()
    }

    func finishSetup() {
        guard let paths else { return }
        runTask("Setup", "/bin/bash", [paths.setupSh.path, "--yes"])
    }

    func installRosetta() { runTask("Rosetta 2", "/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"]) }

    func installCommandLineTools() { runTask("Command Line Tools", "/usr/bin/xcode-select", ["--install"]) }

    func rebuild() {
        guard let paths else { return }
        let a = NSAlert()
        a.messageText = "Rebuild the programs?"
        a.informativeText = "setup.sh --build rebuilds larp-mac.exe, maskfix and the replacement shaders from engine/larp and the patches: several minutes. It needs Homebrew; missing build tools (mingw-w64, llvm, lld, rustup) are installed with it."
        a.addButton(withTitle: "Rebuild")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        runTask("Rebuild", "/bin/bash", [paths.setupSh.path, "--build", "--yes"])
    }

    func clearShaderCache() {
        guard let paths else { return }
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = "Clear the shader cache?"
        a.informativeText = "The next launch compiles every shader again: 15+ minutes at the title screen. user/cache/shaders, pipelines and d3dmetal go to the Trash, and so does D3DMetal's own cache of larp-mac.exe, which another larp-macos folder on this Mac uses too. Saves and settings are kept."
        a.addButton(withTitle: "Move to Trash")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var targets = ["shaders", "pipelines", "d3dmetal"].map { paths.user.appendingPathComponent("cache/\($0)") }
        let live = (ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0).deletingLastPathComponent() })
        if let live { targets.append(live.appendingPathComponent("C/d3dm/larp-mac.exe")) }
        for t in targets where FileManager.default.fileExists(atPath: t.path) {
            try? FileManager.default.trashItem(at: t, resultingItemURL: nil)
        }
        refresh()
    }

    // MARK: play and stop

    func play() {
        guard let paths, !running, task == nil else { return }
        try? FileManager.default.createDirectory(at: paths.logs, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: paths.launcherLog.path, contents: nil)
        // run.sh writes to a file, not to a pipe of this app: if the app quits, the game and run.sh's cache
        // copy after it go on.
        guard let log = try? FileHandle(forWritingTo: paths.launcherLog) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [paths.runSh.path]
        p.currentDirectoryURL = paths.root
        p.standardOutput = log
        p.standardError = log
        p.standardInput = FileHandle.nullDevice
        p.terminationHandler = { _ in
            Task { @MainActor in
                self.starting = false
                self.runProcess = nil
                self.output = Self.tail(paths.launcherLog, 12)
                self.refresh()
            }
        }
        starting = true
        running = true
        output = ""
        runProcess = p
        try? p.run()
    }

    /// SIGTERM to the game (never a forced kill); before the game has started, to run.sh.
    func stop() {
        let pids = gamePids()
        if pids.isEmpty, let p = runProcess, p.isRunning { kill(p.processIdentifier, SIGTERM); return }
        for pid in pids { kill(pid, SIGTERM) }
    }

    // MARK: folders, log, reports

    func open(_ url: URL) { NSWorkspace.shared.open(url) }

    func openLog() {
        guard let paths else { return }
        open(FileManager.default.fileExists(atPath: paths.playLog.path) ? paths.playLog : paths.logs)
    }

    func openSaves() {
        guard let paths else { return }
        let saves = paths.user.appendingPathComponent("data")
        try? FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true)
        open(saves)
    }

    func editMacosIni() {
        guard let paths else { return }
        NSWorkspace.shared.open([paths.macosIni], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// Text for a report, with this Mac's user name taken out of every path.
    func masked(_ s: String) -> String {
        let home = NSHomeDirectory(), user = NSUserName()
        return s.replacingOccurrences(of: home, with: "~")
            .replacingOccurrences(of: "\\Users\\\(user)", with: "\\Users\\~")
            .replacingOccurrences(of: "/Users/\(user)", with: "~")
    }

    var versions: String {
        let s = status
        return """
        Mac: \(s["mac_chip"] ?? "?"), \(s["mac_memory_gb"] ?? "?") GB, macOS \(s["macos"] ?? "?")
        CrossOver: \(s["crossover_version"] ?? "?"), D3DMetal \(s["d3dmetal_version"] ?? "?") (\(s["crossover_state"] ?? "?"))
        Game: \(s["game_version"] ?? s["game_state"] ?? "?"), \(s["console"] ?? "?")
        Shaders: \(s["shaders"] ?? "?") (larp \(s["shader_cache_mb"] ?? "?") MB, D3DMetal \(s["d3dmetal_cache_mb"] ?? "?") MB)
        """
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(masked(text), forType: .string)
    }

    func copyReport() {
        guard let paths else { return }
        let log = (try? String(contentsOf: paths.playLog, encoding: .utf8)) ?? ""
        // The switches set in config/macos.ini (an upper-case key not commented out): what a report needs to know
        // of this install besides the versions.
        let switches = Ini.lines(paths.macosIni).compactMap { Ini.parse($0) }
            .filter { $0.0.first?.isUppercase == true && !$0.1.isEmpty }.map { "\($0.0)=\($0.1)" }
        copy(Report.make(log: log, header: "larp-macos crash report\n\(versions)\nLast run: \(status["last_run"] ?? "?")",
                         switches: switches))
    }

    func copyDiagnostics() {
        guard let paths else { return }
        let settings = (Ini.lines(paths.macosIni) + Ini.lines(paths.optionsIni)).compactMap { Ini.parse($0) }
            .map { "\($0.0) = \($0.1)" }.joined(separator: "\n")
        copy("larp-macos diagnostics\n\(versions)\n\n--- settings (config/macos.ini, options.ini)\n\(settings)\n\n--- launcher\n\(Self.tail(paths.launcherLog, 20))\n\n--- play.log, last lines\n\(Self.tail(paths.playLog, 60))")
    }
}

// MARK: - The crash report

/// What Copy report puts together from play.log: what ended the run (a stall, a crash or a panic) and what explains
/// it, small enough to paste into an issue. The settings larp read and the switches in use come first; a stall's
/// dump of every thread is cut to the threads that were not waiting in a system call (the one that hangs is among
/// them) and the game's main thread; then the lines just before it all.
enum Report {
    static func make(log: String, header: String, switches: [String]) -> String {
        let ansi = try! NSRegularExpression(pattern: "\u{1b}\\[[0-9;]*m")
        let lines = log.components(separatedBy: "\n").map { line -> String in
            ansi.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
        }
        var out = [header, "Switches in config/macos.ini: " + (switches.isEmpty ? "none" : switches.joined(separator: " "))]

        // What larp read at the start: the F10 settings in use (and any changed during the run), the speed patches.
        let read = lines.filter {
            $0.hasPrefix("settings ") || $0.hasPrefix("console instructions:") || $0.contains("copied in 16-byte moves")
        }.map { line -> String in
            // the settings file's place says nothing a report needs, and names the player's folders
            guard line.hasPrefix("settings "), let r = line.range(of: "settings.ini: ") else { return line }
            return "settings       settings.ini: " + line[r.upperBound...]
        }
        if !read.isEmpty { out += ["", "--- settings"] + read.prefix(24) }

        // Patch 0028's lines: whether it was on, then its warnings (a skip is one: a handle the game would have
        // searched for forever, with the table's count then), then its latest counts.
        let handles = lines.filter { $0.contains("larp::handle_table:") }
        if !handles.isEmpty {
            let started = handles.filter { $0.contains("handle table (patch 0028)") }.prefix(1)
            let warned = handles.filter { $0.contains(" WARN ") && !$0.contains("handle table (patch 0028)") }.prefix(12)
            let counted = handles.filter { $0.contains("counts since the last report") }.suffix(3)
            let shown = Array(started) + Array(warned) + Array(counted)
            out += ["", "--- handle table (patch 0028)"] + shown
            if handles.count > shown.count { out.append("(\(handles.count - shown.count) more)") }
        }

        // Patch 0035's lines: whether it was on, then each queue it found stopped and replaced (or work it saw
        // lost), and the swap chain made again on a new queue.
        let queued = lines.filter { $0.contains("host queues") || $0.contains("swap chain: made again") }
        if !queued.isEmpty {
            let started = queued.filter { $0.contains(" INFO ") }.prefix(1)
            let warned = queued.filter { !$0.contains(" INFO ") }.prefix(16)
            let shown = Array(started) + Array(warned)
            out += ["", "--- GPU queues (patch 0035)"] + shown
            if queued.count > shown.count { out.append("(\(queued.count - shown.count) more)") }
        }

        // The first thing that ended the run normally: a stall line (with its waits), a crash (with its registers
        // and frames), or a panic.
        var end: Int? = nil
        var what: [String] = []
        for (i, line) in lines.enumerated() {
            if line.contains("larp_gpu::stall: stall:") {
                end = end ?? i
                what.append(line)
                var j = i + 1
                // its waits and the host queues' state, each a line of its own ("  stall: ...")
                while j < lines.count, lines[j].contains("larp_gpu::stall:   stall: ")
                        || (lines[j].hasPrefix("  thread ") && !lines[j].contains(" start ")) { what.append(lines[j]); j += 1 }
            } else if line.range(of: #"^larp: .* 0x[0-9a-f]{8} at "#, options: .regularExpression) != nil {
                end = end ?? i
                what.append(line)
                var j = i + 1
                while j < lines.count, j < i + 60, lines[j].hasPrefix("  ") { what.append(lines[j]); j += 1 }
            } else if line.contains("panicked at") {
                end = end ?? i
                what += lines[i..<min(i + 4, lines.count)]
            }
        }
        if !what.isEmpty { out += ["", "--- what ended it"] + what }

        // A stall's dump: the threads not in a system call's wait, and title-main. The dump that follows what ended
        // the run (a log can hold other dumps, asked for by a diagnosis), else the last one.
        let dumps = lines.indices.filter { lines[$0].hasPrefix("larp: stacks of") }
        if let start = end.flatMap({ e in dumps.first { $0 > e } }) ?? dumps.last {
            var threads: [(header: String, frames: [String])] = []
            for line in lines[(start + 1)...] {
                if line.hasPrefix("  thread ") { threads.append((line, [])) }
                else if line.hasPrefix("    #"), !threads.isEmpty { threads[threads.count - 1].frames.append(line) }
                else if !line.hasPrefix("    ") { break }
            }
            let waiting = ["ntdll.dll+", "win32u.dll+", "kernelbase.dll+"]
            let kept = threads.filter { t in
                let first = t.frames.first?.split(separator: " ", omittingEmptySubsequences: true).dropFirst().first.map(String.init) ?? ""
                return t.header.contains("\"title-main\"") || !waiting.contains { first.hasPrefix($0) }
            }
            out += ["", "--- \(lines[start]): the \(kept.count) not waiting in a system call, and title-main"]
            for t in kept { out += [t.header] + t.frames }
        }

        // The lines before the end, past the frame-time reports' noise.
        let before = lines[..<(end ?? lines.count)].filter { !$0.isEmpty && !$0.hasPrefix("[fsr4]") }
        out += ["", "--- play.log before it"] + before.suffix(12)

        var text = out.joined(separator: "\n")
        if text.count > 60_000 { text = String(text.prefix(60_000)) + "\n(cut at 60,000 characters)" }
        return text
    }
}

// MARK: - The window

struct Row: View {
    let title: String
    let value: String
    var ok: Bool? = nil
    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                if let ok { Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(ok ? .green : .orange) }
                Text(value).textSelection(.enabled).multilineTextAlignment(.trailing)
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var l = Launcher()

    var body: some View {
        if l.paths == nil {
            VStack(spacing: 12) {
                Text("Play.app must stay in its larp-macos folder").font(.headline)
                Text("It looks for engine/, config/ and user/ beside itself.").foregroundStyle(.secondary)
            }.padding(40).frame(width: 520)
        } else {
            Form {
                statusSection
                // Setup and play share one layout: what is missing shows in Status with its button, and the
                // main button sets up until everything is there, then plays. A Mac that cannot run it shows
                // the reason alone.
                if s["mac_ok"] == "0" && !l.skipped { unsupportedSection } else { playSection; settingsSection; advancedSection }
                if !l.output.isEmpty {
                    Section(l.task ?? (l.starting ? "Starting" : "Last output")) {
                        ScrollView { Text(l.masked(l.output)).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            .frame(height: 140)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 560)
            .frame(minHeight: 500)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                if l.task == nil { l.load(); l.refresh() }
            }
        }
    }

    var s: [String: String] { l.status }

    var crossoverText: String {
        let v = "\(s["crossover_version"] ?? "?"), D3DMetal \(s["d3dmetal_version"] ?? "?")"
        switch s["crossover_state"] {
        case "tested": return v + ": tested"
        case "newer-untested": return v + ": newer, untested"
        case "older-untested": return v + ": older, untested"
        case "too-old": return v + ": too old"
        case "missing": return "not found"
        default: return "…"
        }
    }

    var gameText: String {
        switch s["game_state"] {
        case "ok": return "version \(s["game_version"] ?? "?")"
        case "unset": return s["mac_ok"] == "0" && !l.skipped ? "no folder chosen" : "no folder chosen (Settings)"
        case "missing": return "no game_scarlett_master.exe in the folder"
        case "unsupported": return s["game_problem"] ?? "not supported"
        default: return "…"
        }
    }

    var crossoverOK: Bool { ["tested", "newer-untested", "older-untested"].contains(s["crossover_state"] ?? "") }

    @ViewBuilder var statusSection: some View {
        Section("Status") {
            Row(title: "Mac", value: "\(s["mac_chip"] ?? "…"), \(s["mac_memory_gb"] ?? "?") GB, macOS \(s["macos"] ?? "?")", ok: s["mac_ok"].map { $0 == "1" })
            if l.skipped {
                LabeledContent {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("skipped: unsupported, untested")
                    }
                } label: {
                    Text("Checks")
                    Text("LARP_SKIP_CHECKS=1" + (s["mac_problem"].flatMap { $0.isEmpty ? nil : "; \($0)" } ?? "")).font(.caption)
                }
            }
            if s["mac_ok"] != "0" || l.skipped {
                if s["rosetta"] == "0" || s["python"] == "0" {
                    LabeledContent {
                        HStack {
                            if s["rosetta"] == "0" { Button("Install Rosetta 2") { l.installRosetta() } }
                            if s["python"] == "0" { Button("Install the tools…") { l.installCommandLineTools() } }
                        }
                    } label: {
                        Text("Rosetta 2, Command Line Tools")
                        Text([s["rosetta"] == "0" ? "Rosetta 2 runs the game's Intel code (installing it accepts Apple's licence)" : nil,
                              s["python"] == "0" ? "the tools' python3 is needed at the first launch" : nil]
                            .compactMap { $0 }.joined(separator: "; ")).font(.caption)
                    }
                } else {
                    Row(title: "Rosetta 2, Command Line Tools", value: s["rosetta"] == nil ? "…" : "installed", ok: s["rosetta"] == nil ? nil : true)
                }
            }
            if crossoverOK || s["crossover_state"] == nil || (s["mac_ok"] == "0" && !l.skipped) {
                Row(title: "CrossOver", value: crossoverText, ok: s["crossover_state"].map { _ in crossoverOK })
            } else {
                LabeledContent {
                    VStack(alignment: .trailing) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(crossoverText)
                        }
                        HStack {
                            Button("Get it…") { l.open(URL(string: "https://www.codeweavers.com/crossover")!) }
                            Button("Choose…") { l.chooseCrossOver() }
                        }
                    }
                } label: {
                    Text("CrossOver")
                    Text("CrossOver Preview \(s["crossover_tested"].map { "(tested: \($0))" } ?? "")").font(.caption)
                }
            }
            Row(title: "Game", value: gameText, ok: s["game_state"].map { $0 == "ok" })
            if s["mac_ok"] != "0" || l.skipped {
                Row(title: "Shaders", value: s["shaders"] == nil ? "…" : s["shaders"] == "compiled" ? "compiled" : "not compiled yet: the first launch takes 15+ minutes",
                    ok: s["shaders"].map { $0 == "compiled" })
            }
            if let crash = s["last_crash"], !crash.isEmpty, !l.running {
                LabeledContent("Last run (\(s["last_run"] ?? "?"))") {
                    VStack(alignment: .trailing) {
                        Text(l.masked(crash)).font(.caption).foregroundStyle(.red).textSelection(.enabled).lineLimit(3)
                        Button("Copy report") { l.copyReport() }
                    }
                }
            } else if let skip = s["last_skip"], !skip.isEmpty, !l.running {
                // Patch 0028 skipped a handle the game would have searched for forever: the game kept running.
                LabeledContent("Last run (\(s["last_run"] ?? "?"))") {
                    VStack(alignment: .trailing) {
                        Text("A freeze was avoided (patch 0028)").font(.caption).foregroundStyle(.orange)
                        Button("Copy report") { l.copyReport() }
                    }
                }
            } else if let back = s["last_recovered"], !back.isEmpty, !l.running {
                // Patch 0035 replaced a queue macOS had stopped running: the picture came back.
                LabeledContent("Last run (\(s["last_run"] ?? "?"))") {
                    VStack(alignment: .trailing) {
                        Text("The picture came back after a GPU stop (patch 0035)").font(.caption).foregroundStyle(.orange)
                        Button("Copy report") { l.copyReport() }
                    }
                }
            }
        }
    }

    @ViewBuilder var unsupportedSection: some View {
        Section {
            // Nothing to set up on a Mac that cannot run it.
            VStack(alignment: .leading, spacing: 4) {
                Text("This Mac is not supported").font(.headline).foregroundStyle(.red)
                if let why = s["mac_problem"], !why.isEmpty { Text(why).foregroundStyle(.red) }
                Text("larp-macos needs an Apple M3 or newer and macOS 27 or newer.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The main button: Set up until everything is there (setup.sh: the bottle, the programs), then Play,
    /// Stop while the game runs.
    var mainTitle: String {
        if l.task != nil { return l.task == "Setup" ? "Setting up…" : "Working…" }
        if l.running { return "Stop" }
        return l.ready ? "Play" : "Set up"
    }

    @ViewBuilder var playSection: some View {
        Section {
            HStack {
                Button("Open log") { l.openLog() }
                Button("Saves folder") { l.openSaves() }
                Button("Copy diagnostics") { l.copyDiagnostics() }
                Spacer()
                Button { l.running ? l.stop() : l.ready ? l.play() : l.finishSetup() } label: { Text(mainTitle).frame(minWidth: 52) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(l.task != nil || (!l.running && !l.ready && !l.canFinishSetup))
            }
        }
    }

    /// A group's heading under the settings' title.
    func groupHeader(_ title: String) -> some View {
        Text(title).font(.callout).fontWeight(.regular).foregroundStyle(.secondary)
    }

    @ViewBuilder var settingsSection: some View {
        Section {
            LabeledContent("Game folder") {
                HStack { Text(l.gameDir.isEmpty ? "none" : l.gameDir).lineLimit(1).truncationMode(.middle); Button("Choose…") { l.chooseGameFolder() } }
            }
            Picker("Console", selection: $l.console) {
                Text("Xbox Series S").tag("series-s")
                Text("Xbox Series X").tag("series-x")
            }.onChange(of: l.console) { l.saveMacos() }
            Toggle(isOn: $l.ultimate) {
                Text("Ultimate Edition Upgrade"); Text("Add-ons you own").font(.caption)
            }.onChange(of: l.ultimate) { l.saveOptions() }
            Toggle("Vice City Pack", isOn: $l.vcp).onChange(of: l.vcp) { l.saveOptions() }
        } header: {
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings (from the next launch)").font(.title3).fontWeight(.semibold).foregroundStyle(.primary)
                groupHeader("Game")
            }
        }
        .disabled(l.running || l.task != nil)
        Section {
            Picker("Output size", selection: $l.resolution) {
                Text("Title").tag("default")
                ForEach(["3840x2160", "2560x1440", "1920x1080", "1664x936", "1280x720"], id: \.self) { Text($0.replacingOccurrences(of: "x", with: " × ") + " (override)").tag($0) }
            }.onChange(of: l.resolution) { l.saveOptions() }
            Picker("Picture", selection: $l.scaling) {
                Text("Black bars (keeps its shape)").tag("aspect")
                Text("Stretch to fill").tag("stretch")
            }.onChange(of: l.scaling) { l.saveMacos() }
            // larp's own cap is its F10 menu's; a launcher may fix it (LARP_FRAME_RATE), as larp's Windows launcher
            // does from options.ini, and the menu then shows it locked.
            Picker(selection: $l.frameRate) {
                Text("Title (F10 in-game)").tag("")
                ForEach(["30", "40", "60"], id: \.self) { Text("\($0) (override)").tag($0) }
            } label: {
                Text("Frame-rate cap"); Text("An override locks the cap in the F10 menu").font(.caption)
            }.onChange(of: l.frameRate) { l.saveMacos() }
        } header: {
            groupHeader("Display")
        }
        .disabled(l.running || l.task != nil)
        Section {
            Toggle(isOn: $l.gameMode) {
                Text("Game Mode"); Text(s["game_mode_tool"] == "1" ? "Forced on while the game runs" : "Needs Xcode").font(.caption)
            }.disabled(s["game_mode_tool"] != "1").onChange(of: l.gameMode) { l.saveMacos() }
        } header: {
            groupHeader("Mac")
        }
        .disabled(l.running || l.task != nil)
    }

    @ViewBuilder var advancedSection: some View {
        Section(isExpanded: $l.showAdvanced) {
            // Patch 0025 (LARP_TRAP_FREE, with 0033); on unless turned off.
            Toggle(isOn: $l.speedUp) {
                Text("Rosetta speed-up")
                Text("Up to 30% higher frame rate. Turn it off if the game misbehaves on your Mac.").font(.caption)
            }.onChange(of: l.speedUp) { l.saveMacos() }
            LabeledContent {
                HStack(spacing: 4) {
                    TextField("", text: $l.streamBudget, prompt: Text("default"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 72).multilineTextAlignment(.center)
                        .onChange(of: l.streamBudget) {
                            let v = l.streamBudget.trimmingCharacters(in: .whitespaces)
                            if v.isEmpty || Int(v) != nil { l.saveOptions() }
                        }
                    Text("MB").foregroundStyle(.secondary)
                }
            } label: {
                Text("Stream budget")
                Text("Lower than the game's own (Series S 3977, Series X 6236) when graphics memory fills; empty: the game's own").font(.caption)
            }
            LabeledContent {
                Button("Rebuild…") { l.rebuild() }
            } label: {
                Text("Programs"); Text("larp-mac.exe, maskfix and replacement shaders, from source").font(.caption)
            }
            LabeledContent {
                Button("Clear…") { l.clearShaderCache() }
            } label: {
                Text("Shader cache"); Text("The next launch compiles every shader again").font(.caption)
            }
            LabeledContent {
                Button("Open") { l.editMacosIni() }
            } label: {
                Text("config/macos.ini"); Text("Every launcher switch, with its default").font(.caption)
            }
        } header: {
            Text("Advanced").font(.body).fontWeight(.regular).foregroundStyle(.secondary)
        }
        .disabled(l.running || l.task != nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct PlayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup("larp-macos") { ContentView() }
            .windowResizability(.contentSize)
    }
}
