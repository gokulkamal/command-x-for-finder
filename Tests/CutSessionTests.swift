import Foundation

@main
enum CutSessionTests {
    static func main() {
        var session = CutSession()
        precondition(!session.isTracking)
        precondition(session.paste(revision: 10) == .passThrough)

        session.begin(revision: 10, now: 100)
        precondition(session.isTracking)
        precondition(session.observe(revision: 10, now: 100.01, containsFiles: unexpectedRead()) == .waiting)
        precondition(session.paste(revision: 10) == .waitForCopy)
        precondition(session.observe(revision: 11, now: 100.02, containsFiles: true) == .captured)
        precondition(session.paste(revision: 11) == .move)
        precondition(session.paste(revision: 11) == .passThrough)

        session.begin(revision: 11, now: 200)
        precondition(session.observe(revision: 12, now: 200.01, containsFiles: true) == .captured)
        precondition(session.paste(revision: 13) == .passThrough)
        precondition(!session.isTracking)

        session.begin(revision: 13, now: 300)
        precondition(session.observe(revision: 14, now: 300.01, containsFiles: false) == .idle)
        precondition(session.paste(revision: 14) == .passThrough)

        session.begin(revision: 14, now: 400)
        precondition(session.observe(revision: 15, now: 400.81, containsFiles: unexpectedRead()) == .idle)
        precondition(session.paste(revision: 15) == .passThrough)

        session.begin(revision: 15, now: 500)
        session.cancel()
        precondition(session.observe(revision: 16, now: 500.01, containsFiles: unexpectedRead()) == .idle)
        precondition(session.paste(revision: 16) == .passThrough)

        session.begin(revision: 16, now: 600)
        precondition(session.observe(revision: 17, now: 600.01, containsFiles: true) == .captured)
        session.begin(revision: 17, now: 601)
        precondition(session.observe(revision: 18, now: 601.01, containsFiles: true) == .captured)
        precondition(session.paste(revision: 18) == .move)

        print("CutSession regression tests passed")
    }

    static func unexpectedRead() -> Bool {
        preconditionFailure("Clipboard formats should only be checked for a new revision after a cut.")
    }
}
