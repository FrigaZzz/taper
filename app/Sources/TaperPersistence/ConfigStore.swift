import Foundation
import TaperDomain

/// Manages plain-text `~/.config/taper/config.json` with atomic writes and
/// self-write suppression so Taper's own saves never trigger reload loops.
public final class FileConfigStore: ConfigStorePort, @unchecked Sendable {
    public let configURL: URL
    public var configPath: String { configURL.path }

    private let lock = NSLock()
    private var fileMonitor: DispatchSourceFileSystemObject?
    private var monitoredFD: Int32 = -1
    private var lastSelfWriteDate: Date = .distantPast
    private var lastLoadFailed = false
    private var onExternalReload: (@Sendable (TaperConfig) -> Void)?

    public init(configURL: URL? = nil) {
        if let custom = configURL {
            self.configURL = custom
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.configURL = home
                .appendingPathComponent(".config", isDirectory: true)
                .appendingPathComponent("taper", isDirectory: true)
                .appendingPathComponent("config.json")
        }
    }

    deinit {
        stopWatching()
    }

    /// Loads the config. Creates it ONLY when no file exists: a file that fails to parse
    /// (e.g. half-edited in an editor) is left untouched and defaults are used in memory.
    public func loadOrCreateDefault() -> TaperConfig {
        guard let data = try? Data(contentsOf: configURL) else {
            let fresh = TaperConfig()
            save(fresh)
            return fresh
        }
        do {
            let cfg = try TaperConfig.decode(from: data)
            lock.withLock { lastLoadFailed = false }
            return cfg
        } catch {
            lock.withLock { lastLoadFailed = true }
            fputs("[TaperPersistence] \(configURL.path) is invalid, using defaults without overwriting it: \(error)\n", stderr)
            return TaperConfig()
        }
    }

    public func save(_ config: TaperConfig) {
        let dir = configURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return }

        lock.lock()
        lastSelfWriteDate = Date()
        let preserveBroken = lastLoadFailed
        lastLoadFailed = false
        lock.unlock()

        // The file on disk failed to parse at load: keep the user's text instead of clobbering it.
        if preserveBroken {
            let backup = configURL.appendingPathExtension("invalid.bak")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: configURL, to: backup)
            fputs("[TaperPersistence] Saved the unparseable config to \(backup.path)\n", stderr)
        }
        try? data.write(to: configURL, options: .atomic)
    }

    public func startWatching(onChange: @escaping @Sendable (TaperConfig) -> Void) {
        stopWatching()
        lock.lock()
        onExternalReload = onChange
        lock.unlock()

        if !FileManager.default.fileExists(atPath: configURL.path) {
            save(TaperConfig())
        }
        attachDescriptorWatcher()
    }

    public func stopWatching() {
        lock.lock()
        let monitor = fileMonitor
        fileMonitor = nil
        lock.unlock()
        monitor?.cancel()
    }

    private func attachDescriptorWatcher() {
        let fd = open(configURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        lock.lock()
        monitoredFD = fd
        lock.unlock()

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: DispatchQueue.global(qos: .utility)
        )

        source.setEventHandler { [weak self] in
            guard let self else { return }
            let flags = source.data

            self.lock.lock()
            let elapsed = Date().timeIntervalSince(self.lastSelfWriteDate)
            let callback = self.onExternalReload
            self.lock.unlock()

            // Re-attach watcher after atomic rename/replace (e.g. Vim/VS Code/atomic save)
            if flags.contains(.rename) || flags.contains(.delete) {
                source.cancel()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.attachDescriptorWatcher()
                }
            }

            // Suppress our own recent atomic write
            guard elapsed > 0.35 else { return }

            if let data = try? Data(contentsOf: self.configURL),
               let updated = try? TaperConfig.decode(from: data) {
                self.lock.withLock { self.lastLoadFailed = false } // user fixed the file
                callback?(updated)
            }
        }

        source.setCancelHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let curFD = self.monitoredFD
            self.monitoredFD = -1
            self.lock.unlock()
            if curFD >= 0 {
                close(curFD)
            }
        }

        lock.lock()
        fileMonitor = source
        lock.unlock()
        source.resume()
    }
}
