// Runs shell commands and AppleScript in the background.

import Foundation

struct ProcessResult: Sendable {
    var succeeded: Bool
    var output: String
    var errors: String
}

func runProcess(_ path: String, _ arguments: [String], mergeErrors: Bool = false,
                timeout: Double) async -> ProcessResult {
    await withCheckedContinuation { (done: CheckedContinuation<ProcessResult, Never>) in
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let out = Pipe()
            let err = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = out
            process.standardError = mergeErrors ? out : err

            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            environment["LC_ALL"] = "en_GB.UTF-8"
            process.environment = environment

            do {
                try process.run()
            } catch {
                done.resume(returning: ProcessResult(succeeded: false, output: "",
                                                     errors: error.localizedDescription))
                return
            }
            let stopper = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stopper)

            let outData = out.fileHandleForReading.readDataToEndOfFile()
            let errData = mergeErrors ? Data() : err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            stopper.cancel()

            let output = String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .newlines)
            let errors = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .newlines)
            done.resume(returning: ProcessResult(succeeded: process.terminationStatus == 0,
                                                 output: output, errors: errors))
        }
    }
}

func runShell(_ command: String) async -> ProcessResult {
    await runProcess("/bin/zsh", ["-c", command], mergeErrors: true, timeout: 20)
}

// The long timeout leaves time to answer the macOS permission question.
func runAppleScript(_ source: String) async -> ProcessResult {
    await runProcess("/usr/bin/osascript", ["-e", source], timeout: 120)
}
