import Foundation
import FolioCore

public final class FileWatcher {

    private var fileDescriptor: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "com.folio.filewatcher", qos: .utility)

    public let fileURL: URL
    private var lastInternalSaveTimestamp: Date = .distantPast
    public var onFileDidChangeExternally: (() -> Void)?

    private var baselineFingerprint: FileContentFingerprint?
    private var debounceWorkItem: DispatchWorkItem?
    private var pendingEvents: DispatchSource.FileSystemEvent = []

    public init(fileURL: URL) {
        self.fileURL = fileURL
        self.baselineFingerprint = FileContentFingerprint.fromFile(at: fileURL)
        startWatching()
    }

    deinit {
        debounceWorkItem?.cancel()
        source?.cancel()
    }

    public func markInternalSave() {
        let now = Date()
        queue.async { [weak self] in
            self?.lastInternalSaveTimestamp = now
        }
    }

    public func syncBaselineFromDisk() {
        let now = Date()
        queue.async { [weak self] in
            guard let self = self else { return }
            self.lastInternalSaveTimestamp = now
            self.baselineFingerprint = FileContentFingerprint.fromFile(at: self.fileURL)
        }
    }

    public func startWatching() {
        queue.async { [weak self] in
            self?.startWatchingLocked()
        }
    }

    public func stopWatching() {
        queue.async { [weak self] in
            self?.stopWatchingLocked()
        }
    }

    private func startWatchingLocked() {
        stopWatchingLocked()

        let path = fileURL.path
        fileDescriptor = open(path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }

        let eventMask: DispatchSource.FileSystemEvent = [.write, .delete, .rename, .extend]
        let newSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: eventMask,
            queue: queue
        )

        let fdToClose = fileDescriptor
        newSource.setEventHandler { [weak self, weak newSource] in
            guard let self = self, let src = newSource else { return }
            let event = src.data
            self.pendingEvents.formUnion(event)

            self.debounceWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                let events = self.pendingEvents
                self.pendingEvents = []

                if events.contains(.delete) || events.contains(.rename) {
                    self.startWatchingLocked()
                }

                let now = Date()
                if now.timeIntervalSince(self.lastInternalSaveTimestamp) < 2.0 {
                    self.baselineFingerprint = FileContentFingerprint.fromFile(at: self.fileURL)
                    return
                }

                let currentFingerprint = FileContentFingerprint.fromFile(at: self.fileURL)
                if let current = currentFingerprint, current != self.baselineFingerprint {
                    self.baselineFingerprint = current
                    DispatchQueue.main.async {
                        self.onFileDidChangeExternally?()
                    }
                }
            }
            self.debounceWorkItem = item
            self.queue.asyncAfter(deadline: .now() + 0.25, execute: item)
        }

        newSource.setCancelHandler {
            if fdToClose >= 0 {
                close(fdToClose)
            }
        }

        self.source = newSource
        newSource.resume()
    }

    private func stopWatchingLocked() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        pendingEvents = []
        if let src = source {
            src.cancel()
            source = nil
        }
        self.fileDescriptor = -1
    }
}
