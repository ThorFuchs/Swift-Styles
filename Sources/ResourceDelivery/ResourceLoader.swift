// SPDX-License-Identifier: Apache-2.0
import Foundation
import Observation

/// Why a pack could not be loaded, in the terms a person can act on.
public enum ResourceLoadProblem: Error, Equatable, Sendable {
    /// The host set no download address.
    case noSource
    case offline
    /// The server doesn't have a file of the pack.
    case notOnServer
    case server(status: Int)
    /// A file had another size or digest than the index records, or came from another address.
    case mismatch
    case storageFull
    case other(String)

    public init(_ error: any Error) {
        switch error {
        case let problem as ResourceLoadProblem: self = problem
        case ResourceSourceError.unreachable: self = .offline
        case ResourceSourceError.notFound: self = .notOnServer
        case ResourceSourceError.status(let status, _): self = (300..<400).contains(status) ? .mismatch : .server(status: status)
        case ResourceSourceError.tooLarge, ResourceStore.Failure.sizeMismatch, ResourceStore.Failure.digestMismatch:
            self = .mismatch
        case let error as CocoaError where error.code == .fileWriteOutOfSpace: self = .storageFull
        default: self = .other(error.localizedDescription)
        }
    }

    public var message: String {
        switch self {
        case .noSource: "This app has no download address set up."
        case .offline: "The server can't be reached. Check the connection and try again."
        case .notOnServer: "The server doesn't offer these files yet."
        case .server(let status): "The server answered with error \(status). Try again later."
        case .mismatch: "The download wasn't what the catalog lists, so nothing was kept."
        case .storageFull: "There isn't enough free storage."
        case .other(let detail): "Loading failed: \(detail)"
        }
    }
}

/// The loading state of every pack in one index, for a window or several windows that share it.
///
/// Nothing is loaded until ``load(_:)`` is called, which a host does when a person asks for a pack.
@MainActor @Observable
public final class ResourceLoader {
    public enum State: Equatable, Sendable {
        case notInstalled
        case loading(ResourceProgress)
        case installed(InstalledPack)
        case failed(ResourceLoadProblem)
    }

    public let index: ResourceIndex
    public let store: ResourceStore
    /// Where files come from, or `nil` while the host has no address. Installed packs work without one.
    public let source: (any ResourceSource)?
    /// Every pack that isn't merely `notInstalled`.
    private var states: [String: State] = [:]
    @ObservationIgnored private var running: [String: (run: Int, task: Task<Bool, Never>)] = [:]
    @ObservationIgnored private var runs = 0

    public init(index: ResourceIndex, store: ResourceStore, source: (any ResourceSource)?) {
        self.index = index
        self.store = store
        self.source = source
        refresh()
    }

    /// The state of a pack, or `nil` if the index doesn't list it.
    public func state(of id: String) -> State? {
        states[id] ?? (index.pack(id) == nil ? nil : .notInstalled)
    }

    /// The folders of the installed packs by ID, in the versions the index lists.
    public var directories: [String: URL] {
        states.compactMapValues { if case .installed(let installed) = $0 { installed.directory } else { nil } }
    }

    /// Reads the store again, for example after another process changed it.
    public func refresh() {
        for pack in index.packs where running[pack.id] == nil {
            states[pack.id] = store.installed(pack, provider: index.provider).map(State.installed)
        }
    }

    /// Loads a pack and returns whether it is installed. An intact pack is kept without a request and
    /// a damaged one is replaced. A call for a pack that is already loading waits for that load.
    @discardableResult
    public func load(_ id: String) async -> Bool {
        if let current = running[id] { return await current.task.value }
        guard let pack = index.pack(id) else { return false }
        guard let source else {
            states[id] = .failed(.noSource)
            return false
        }
        runs += 1
        let run = runs
        states[id] = .loading(ResourceProgress(completedBytes: 0, totalBytes: pack.bytes))
        let task = Task { [store, provider = index.provider] in
            let result: State?
            do {
                result = .installed(try await store.install(pack, provider: provider, from: source) { step in
                    Task { @MainActor in self.advance(id, run: run, to: step) }
                })
            } catch {
                result = error is CancellationError || Task.isCancelled ? nil : .failed(ResourceLoadProblem(error))
            }
            // Cancelling leaves an earlier installation as it was.
            running[id] = nil
            states[id] = result ?? store.installed(pack, provider: provider).map(State.installed)
            return directories[id] != nil
        }
        running[id] = (run, task)
        return await task.value
    }

    /// Progress arrives in its own tasks, so an old or late step is dropped.
    private func advance(_ id: String, run: Int, to step: ResourceProgress) {
        guard running[id]?.run == run, case .loading(let current) = states[id],
              step.completedBytes > current.completedBytes else { return }
        states[id] = .loading(step)
    }

    /// Stops loading a pack. Nothing of it is kept.
    public func cancel(_ id: String) { running[id]?.task.cancel() }

    /// Deletes the installed files of a pack. Documents that use it keep their references.
    public func remove(_ id: String) async throws {
        guard running[id] == nil, case .installed(let installed) = states[id] else { return }
        try await store.remove(installed)
        if running[id] == nil { states[id] = nil }
    }
}
