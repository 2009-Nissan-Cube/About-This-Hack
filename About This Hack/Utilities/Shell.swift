//
//  Shell.swift
//  About This Hack
//

import Foundation

struct ProcessResult: Sendable {
    let stdout: String
    let stderr: String
    let terminationStatus: Int32

    var succeeded: Bool {
        terminationStatus == 0
    }

    var combinedOutput: String {
        [stdout, stderr]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
    }
}

/// Lock-protected byte buffer so the stderr reader thread can hand data back safely.
private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func store(_ newValue: Data) {
        lock.lock()
        data = newValue
        lock.unlock()
    }

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

/// Runs a child process and blocks until it exits. Call from a background queue only.
///
/// - Parameter timeout: When set, the child is terminated if it is still running after this many seconds.
@discardableResult
func executeProcess(executableURL: URL, arguments: [String] = [], timeout: TimeInterval? = nil) -> ProcessResult {
    dispatchPrecondition(condition: .notOnQueue(.main))

    let task = Process()
    let stdoutPipe = Pipe()
    let stderrPipe = Pipe()
    task.executableURL = executableURL
    task.arguments = arguments
    // Never inherit a tty stdin, so a child that reads input gets EOF instead of hanging.
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = stdoutPipe
    task.standardError = stderrPipe

    do {
        try task.run()
    } catch {
        return ProcessResult(stdout: "", stderr: error.localizedDescription, terminationStatus: -1)
    }

    let timeoutWork = timeout.map { seconds -> DispatchWorkItem in
        let work = DispatchWorkItem {
            if task.isRunning { task.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: work)
        return work
    }

    // Drain stderr concurrently so a full pipe can never stall the child.
    let stderrBox = LockedData()
    let stderrDone = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .utility).async {
        stderrBox.store(stderrPipe.fileHandleForReading.readDataToEndOfFile())
        stderrDone.signal()
    }
    let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
    stderrDone.wait()
    task.waitUntilExit()
    timeoutWork?.cancel()

    return ProcessResult(
        stdout: String(decoding: stdoutData, as: UTF8.self),
        stderr: String(decoding: stderrBox.value, as: UTF8.self),
        terminationStatus: task.terminationStatus
    )
}
