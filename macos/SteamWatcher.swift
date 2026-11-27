import AppKit
import Darwin
import Foundation

// Arguments also let the lifecycle test use a separate app, companion, and lock.
guard CommandLine.arguments.count == 4 else { exit(64) }
let bundleID = CommandLine.arguments[1]
let launcher = URL(fileURLWithPath: CommandLine.arguments[2])
let dataDir = URL(fileURLWithPath: CommandLine.arguments[3])
let lockPath = dataDir.appendingPathComponent("running.lock").path
let stopPath = dataDir.appendingPathComponent("stop.request").path

@Sendable func companionHasLock() -> Bool {
    let fd = open(lockPath, O_RDONLY)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    if flock(fd, LOCK_EX | LOCK_NB) == 0 {
        flock(fd, LOCK_UN)
        return false
    }
    return errno == EWOULDBLOCK
}

var child: Process?
var nextAttempt = Date.distantPast
var interruptSent = false
var previouslyPlaying = false
var finishingSession = false

func reconcile() {
    let playing = NSWorkspace.shared.runningApplications.contains {
        $0.bundleIdentifier == bundleID && !$0.isTerminated
    }
    if previouslyPlaying && !playing { finishingSession = true }
    previouslyPlaying = playing
    if !playing {
        guard finishingSession else { return }
        nextAttempt = .distantPast
        // Adopt a manually started companion too, using its existing graceful-stop protocol.
        if companionHasLock() && !FileManager.default.fileExists(atPath: stopPath) {
            FileManager.default.createFile(atPath: stopPath, contents: Data())
        }
        if let process = child, process.isRunning, !interruptSent {
            interruptSent = true
            process.interrupt()
        }
        if child == nil && !companionHasLock() { finishingSession = false }
        return
    }
    finishingSession = false

    guard child == nil, !companionHasLock(), Date() >= nextAttempt else { return }
    let process = Process()
    process.executableURL = launcher
    process.currentDirectoryURL = launcher.deletingLastPathComponent()
    process.standardInput = FileHandle.nullDevice
    process.terminationHandler = { finished in
        DispatchQueue.main.async {
            if child === finished {
                child = nil
                reconcile()
            }
        }
    }
    nextAttempt = Date().addingTimeInterval(12)
    do {
        try process.run()
        child = process
        interruptSent = false
    } catch {
        FileHandle.standardError.write(Data("Could not launch advisor: \(error)\n".utf8))
    }
}

let workspaceEvents = NSWorkspace.shared.notificationCenter
for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
    workspaceEvents.addObserver(forName: name, object: nil, queue: .main) { event in
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == bundleID else { return }
        DispatchQueue.main.async { reconcile() }
    }
}
// Also recover after sleep, missed notifications or a companion crash.
Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in reconcile() }.tolerance = 1
reconcile()
RunLoop.main.run()
