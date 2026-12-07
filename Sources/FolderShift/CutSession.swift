import Foundation

/// A move is valid only for the clipboard revision produced by the cut shortcut.
struct CutSession {
    enum Observation: Equatable {
        case idle
        case waiting
        case captured
    }

    enum PasteAction: Equatable {
        case passThrough
        case waitForCopy
        case move
    }

    private enum State {
        case idle
        case awaitingCopy(previousRevision: Int, expiresAt: TimeInterval)
        case ready(revision: Int)
    }

    private var state: State = .idle

    var isTracking: Bool {
        if case .idle = state { return false }
        return true
    }

    mutating func begin(revision: Int, now: TimeInterval) {
        state = .awaitingCopy(previousRevision: revision, expiresAt: now + 0.8)
    }

    mutating func cancel() {
        state = .idle
    }

    mutating func observe(
        revision: Int,
        now: TimeInterval,
        containsFiles: @autoclosure () -> Bool
    ) -> Observation {
        switch state {
        case .idle:
            return .idle
        case let .awaitingCopy(previousRevision, expiresAt):
            guard now < expiresAt else {
                cancel()
                return .idle
            }
            guard revision != previousRevision else {
                return .waiting
            }
            guard containsFiles() else {
                cancel()
                return .idle
            }
            state = .ready(revision: revision)
            return .captured
        case let .ready(cutRevision):
            if revision != cutRevision {
                cancel()
            }
            return .idle
        }
    }

    mutating func paste(revision: Int) -> PasteAction {
        switch state {
        case .idle:
            return .passThrough
        case .awaitingCopy:
            return .waitForCopy
        case let .ready(cutRevision):
            cancel()
            return revision == cutRevision ? .move : .passThrough
        }
    }
}
