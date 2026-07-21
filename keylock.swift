#!/usr/bin/env swift

import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import IOKit.hid

private struct Config {
    var duration: TimeInterval
}

private enum Mode {
    case lock(Config)
    case setDefault(TimeInterval?)
    case restoreCursor(after: TimeInterval)
}

private enum CLIError: Error, CustomStringConvertible {
    case missingValue(String)
    case invalidDuration(String)
    case duplicateDuration(String)
    case unexpectedArgument(String)
    case unknownArgument(String)
    case emptyDefaultDuration
    case unableToSaveDefault(String)

    var description: String {
        switch self {
        case .missingValue(let flag):
            return "Missing value for \(flag)."
        case .invalidDuration(let value):
            return "Invalid duration: \(value). Use a positive number of seconds."
        case .duplicateDuration(let value):
            return "Unexpected extra duration: \(value). Provide only one number of seconds."
        case .unexpectedArgument(let arg):
            return "Unexpected argument: \(arg)."
        case .unknownArgument(let arg):
            return "Unknown argument: \(arg)."
        case .emptyDefaultDuration:
            return "No default duration was provided."
        case .unableToSaveDefault(let reason):
            return "Unable to save default duration: \(reason)"
        }
    }

    var showsUsage: Bool {
        switch self {
        case .emptyDefaultDuration, .unableToSaveDefault:
            return false
        default:
            return true
        }
    }
}

private func usage() -> String {
    """
    Usage:
      keylock [seconds]
      keylock --default [seconds]
      keylock -d [seconds]
      ./keylock.swift [seconds]

    Defaults to the saved default duration when seconds is not provided.
    If no default was saved yet, KeyLock uses 30 seconds.
    """
}

private func restoreCursorAssociation() {
    _ = CGAssociateMouseAndMouseCursorPosition(cgBool(true))
}

private func runCursorAssociationRestorer(after delay: TimeInterval) -> Never {
    Thread.sleep(forTimeInterval: delay)
    restoreCursorAssociation()
    exit(0)
}

private func parseDuration(_ rawValue: String) throws -> TimeInterval {
    guard let duration = TimeInterval(rawValue), duration.isFinite, duration > 0 else {
        throw CLIError.invalidDuration(rawValue)
    }
    return duration
}

private let builtInDefaultDuration: TimeInterval = 30

private func defaultDurationFileURL() -> URL {
    let directory: URL
    if let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
        directory = applicationSupportURL.appendingPathComponent("KeyLock", isDirectory: true)
    } else {
        directory = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".keylock", isDirectory: true)
    }

    return directory.appendingPathComponent("default-seconds")
}

private func durationText(_ duration: TimeInterval) -> String {
    if duration.rounded(.towardZero) == duration, duration <= TimeInterval(Int.max) {
        return String(Int(duration))
    }

    return String(duration)
}

private func savedDefaultDuration() -> TimeInterval? {
    guard let rawValue = try? String(contentsOf: defaultDurationFileURL(), encoding: .utf8) else {
        return nil
    }

    let trimmedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedValue.isEmpty else {
        return nil
    }

    return try? parseDuration(trimmedValue)
}

private func effectiveDefaultDuration() -> TimeInterval {
    savedDefaultDuration() ?? builtInDefaultDuration
}

private func saveDefaultDuration(_ duration: TimeInterval) throws {
    let fileURL = defaultDurationFileURL()
    do {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try (durationText(duration) + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    } catch {
        throw CLIError.unableToSaveDefault(error.localizedDescription)
    }
}

private func promptForDefaultDuration() throws -> TimeInterval {
    while true {
        fputs("Default lock duration in seconds: ", stdout)
        guard let rawValue = readLine() else {
            throw CLIError.emptyDefaultDuration
        }

        let trimmedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else {
            fputs("Please enter a positive number of seconds.\n", stderr)
            continue
        }

        do {
            return try parseDuration(trimmedValue)
        } catch let error as CLIError {
            fputs("\(error.description)\n", stderr)
        }
    }
}

private func parseArguments(_ arguments: [String]) throws -> Mode {
    var config = Config(duration: effectiveDefaultDuration())
    var index = 0
    var hasDurationArgument = false

    while index < arguments.count {
        let argument = arguments[index]

        switch argument {
        case "-h", "--help":
            print(usage())
            exit(0)
        case "--restore-cursor-after":
            let valueIndex = index + 1
            guard valueIndex < arguments.count else {
                throw CLIError.missingValue(argument)
            }
            return .restoreCursor(after: try parseDuration(arguments[valueIndex]))
        case "-d", "--default":
            let valueIndex = index + 1
            if valueIndex < arguments.count, !arguments[valueIndex].hasPrefix("-") {
                index = valueIndex + 1
                guard index == arguments.count else {
                    throw CLIError.unexpectedArgument(arguments[index])
                }
                return .setDefault(try parseDuration(arguments[valueIndex]))
            }

            index += 1
            guard index == arguments.count else {
                throw CLIError.unexpectedArgument(arguments[index])
            }
            return .setDefault(nil)
        default:
            if argument.hasPrefix("--restore-cursor-after=") {
                let value = String(argument.dropFirst("--restore-cursor-after=".count))
                return .restoreCursor(after: try parseDuration(value))
            } else if argument.hasPrefix("--default=") {
                let value = String(argument.dropFirst("--default=".count))
                index += 1
                guard index == arguments.count else {
                    throw CLIError.unexpectedArgument(arguments[index])
                }

                let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return .setDefault(trimmedValue.isEmpty ? nil : try parseDuration(trimmedValue))
            } else if argument.hasPrefix("-") {
                throw CLIError.unknownArgument(argument)
            } else if hasDurationArgument {
                throw CLIError.duplicateDuration(argument)
            } else {
                config.duration = try parseDuration(argument)
                hasDurationArgument = true
                index += 1
            }
        }
    }

    return .lock(config)
}

private func eventMask(for eventTypes: [CGEventType]) -> CGEventMask {
    eventTypes.reduce(CGEventMask(0)) { mask, eventType in
        mask | (CGEventMask(1) << CGEventMask(eventType.rawValue))
    }
}

private enum ANSI {
    static let clearLine = "\u{001B}[2K"
    static let cursorUpThreeLines = "\u{001B}[3A"
    static let cursorDownOneLine = "\u{001B}[1B"
    static let green = "\u{001B}[0;32m"
    static let boldGreen = "\u{001B}[1;32m"
    static let red = "\u{001B}[0;31m"
    static let boldRed = "\u{001B}[1;31m"
    static let reset = "\u{001B}[0m"
    static let white = "\u{001B}[0;37m"
    static let boldWhite = "\u{001B}[1;37m"
    static let brightCyanBold = "\u{001B}[1;96m"

    static func cursorUp(_ lines: Int) -> String {
        guard lines > 0 else {
            return ""
        }

        return "\u{001B}[\(lines)A"
    }

    static func cursorDown(_ lines: Int) -> String {
        guard lines > 0 else {
            return ""
        }

        return "\u{001B}[\(lines)B"
    }
}

private func writeRaw(_ text: String) {
    if let data = text.data(using: .utf8) {
        FileHandle.standardOutput.write(data)
    }
}

private func highlightedSeconds(_ seconds: Int) -> String {
    "\(ANSI.brightCyanBold)\(seconds)\(ANSI.reset)"
}

private func whiteText(_ text: String) -> String {
    "\(ANSI.white)\(text)\(ANSI.reset)"
}

private struct TerminalSize: Equatable {
    let columns: Int
    let rows: Int
}

private func currentTerminalSize() -> TerminalSize? {
    guard isatty(STDOUT_FILENO) == 1 else {
        return nil
    }

    var size = winsize()
    guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0 else {
        return nil
    }

    let columns = Int(size.ws_col)
    let rows = Int(size.ws_row)
    guard columns > 0, rows > 0 else {
        return nil
    }

    return TerminalSize(columns: columns, rows: rows)
}

private func terminalColumnCount() -> Int {
    guard
        let value = ProcessInfo.processInfo.environment["COLUMNS"],
        let columns = Int(value),
        columns > 0
    else {
        return 80
    }

    return columns
}

private func progressBarWidth(totalSeconds: Int) -> Int {
    let preferredWidth = 40
    let totalSecondsWidth = String(totalSeconds).count
    let labelWidth = 3 + totalSecondsWidth
    let availableWidth = max(1, terminalColumnCount() - labelWidth)

    return min(preferredWidth, availableWidth)
}

private func coloredBar(totalSeconds: Int, remainingSeconds: Int, width: Int, remainingColor: String = ANSI.green) -> String {
    let elapsedSeconds = max(0, min(totalSeconds, totalSeconds - remainingSeconds))
    let progress = Double(elapsedSeconds) / Double(max(totalSeconds, 1))
    let whiteSegmentCount = elapsedSeconds == 0 ? 0 : Int(ceil(progress * Double(width)))
    let greenSegmentCount = max(0, width - whiteSegmentCount)
    let segment = "█"
    let remainingSegments = String(repeating: segment, count: greenSegmentCount)
    let whiteSegments = String(repeating: segment, count: whiteSegmentCount)

    return "\(remainingColor)\(remainingSegments)\(ANSI.white)\(whiteSegments)\(ANSI.reset)"
}

private func progressBarLine(
    totalSeconds: Int,
    remainingSeconds: Int,
    width: Int,
    remainingColor: String = ANSI.green
) -> String {
    "\(whiteText("0")) \(coloredBar(totalSeconds: totalSeconds, remainingSeconds: remainingSeconds, width: width, remainingColor: remainingColor)) \(whiteText("\(totalSeconds)"))"
}

private func centeredLine(prefix: String = "", visibleText: String, styledText: String, lineWidth: Int) -> String {
    let leftPadding = max(0, (lineWidth - visibleText.count) / 2)
    return prefix + String(repeating: " ", count: leftPadding) + styledText
}

private func centeredStyledLine(visibleWidth: Int, styledText: String, lineWidth: Int) -> String {
    let leftPadding = max(0, (lineWidth - visibleWidth) / 2)
    return String(repeating: " ", count: leftPadding) + styledText
}

private func fittingCenteredLine(
    candidates: [(visibleText: String, styledText: String)],
    lineWidth: Int
) -> String {
    let selected = candidates.first { $0.visibleText.count <= lineWidth } ?? candidates.last ?? ("", "")
    if selected.visibleText.count > lineWidth {
        return whiteText(String(selected.visibleText.prefix(max(0, lineWidth))))
    }

    return centeredLine(
        visibleText: selected.visibleText,
        styledText: selected.styledText,
        lineWidth: lineWidth
    )
}

private func lockTitleLine(lineWidth: Int) -> String {
    let text = "INPUT LOCKED:"
    let styledText = whiteText("INPUT ") +
        "\(ANSI.boldRed)LOCKED\(ANSI.reset)" +
        whiteText(":")

    return centeredLine(visibleText: text, styledText: styledText, lineWidth: lineWidth)
}

private func secondUnit(for seconds: Int) -> String {
    seconds == 1 ? "SECOND" : "SECONDS"
}

private func wasLockedTitleLine(totalSeconds: Int, lineWidth: Int) -> String {
    let text = "INPUT WAS LOCKED FOR \(totalSeconds) \(secondUnit(for: totalSeconds))."
    return centeredLine(visibleText: text, styledText: whiteText(text), lineWidth: lineWidth)
}

private func stopInstructionLine(lineWidth: Int) -> String {
    let prefixText = "Press "
    let shortcutText = "Command ⌘ + Shift ⇧ + U"
    let suffixText = " to stop."
    let visibleText = "\(prefixText)\(shortcutText)\(suffixText)"
    let styledText = whiteText(prefixText) +
        "\(ANSI.boldWhite)\(shortcutText)\(ANSI.reset)" +
        whiteText(suffixText)

    return centeredLine(visibleText: visibleText, styledText: styledText, lineWidth: lineWidth)
}

private func secondsLine(remainingSeconds: Int, lineWidth: Int) -> String {
    let visibleText = "\(remainingSeconds) seconds"
    let styledText = highlightedSeconds(remainingSeconds) + whiteText(" seconds")

    return centeredLine(visibleText: visibleText, styledText: styledText, lineWidth: lineWidth)
}

private func adaptiveLockTitleLine(lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "INPUT LOCKED:",
                whiteText("INPUT ") + "\(ANSI.boldRed)LOCKED\(ANSI.reset)" + whiteText(":")
            ),
            ("LOCKED:", "\(ANSI.boldRed)LOCKED\(ANSI.reset)" + whiteText(":")),
            ("LOCKED", "\(ANSI.boldRed)LOCKED\(ANSI.reset)"),
            ("LOCK", "\(ANSI.boldRed)LOCK\(ANSI.reset)"),
        ],
        lineWidth: lineWidth
    )
}

private func adaptiveStopInstructionLine(lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "Press Command + Shift + U to stop.",
                whiteText("Press ") + "\(ANSI.boldWhite)Command + Shift + U\(ANSI.reset)" + whiteText(" to stop.")
            ),
            (
                "Cmd+Shift+U stops",
                "\(ANSI.boldWhite)Cmd+Shift+U\(ANSI.reset)" + whiteText(" stops")
            ),
            ("Cmd+Shift+U", "\(ANSI.boldWhite)Cmd+Shift+U\(ANSI.reset)"),
            ("Stop: U", whiteText("Stop: ") + "\(ANSI.boldWhite)U\(ANSI.reset)"),
        ],
        lineWidth: lineWidth
    )
}

private func adaptiveSecondsLine(remainingSeconds: Int, lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "\(remainingSeconds) seconds left",
                highlightedSeconds(remainingSeconds) + whiteText(" seconds left")
            ),
            (
                "\(remainingSeconds) seconds",
                highlightedSeconds(remainingSeconds) + whiteText(" seconds")
            ),
            (
                "\(remainingSeconds)s left",
                highlightedSeconds(remainingSeconds) + whiteText("s left")
            ),
            ("\(remainingSeconds)s", highlightedSeconds(remainingSeconds) + whiteText("s")),
            ("\(remainingSeconds)", highlightedSeconds(remainingSeconds)),
        ],
        lineWidth: lineWidth
    )
}

private func adaptiveWasLockedTitleLine(totalSeconds: Int, lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "INPUT WAS LOCKED FOR \(totalSeconds) \(secondUnit(for: totalSeconds)).",
                whiteText("INPUT WAS LOCKED FOR \(totalSeconds) \(secondUnit(for: totalSeconds)).")
            ),
            (
                "LOCKED FOR \(totalSeconds) \(secondUnit(for: totalSeconds)).",
                whiteText("LOCKED FOR \(totalSeconds) \(secondUnit(for: totalSeconds)).")
            ),
            ("LOCKED \(totalSeconds)s", whiteText("LOCKED \(totalSeconds)s")),
            ("DONE", whiteText("DONE")),
        ],
        lineWidth: lineWidth
    )
}

private func adaptiveUnlockedLine(lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "INPUT UNLOCKED!",
                whiteText("INPUT ") + "\(ANSI.boldGreen)UNLOCKED\(ANSI.reset)" + whiteText("!")
            ),
            ("UNLOCKED!", "\(ANSI.boldGreen)UNLOCKED\(ANSI.reset)" + whiteText("!")),
            ("DONE", "\(ANSI.boldGreen)DONE\(ANSI.reset)"),
        ],
        lineWidth: lineWidth
    )
}

private func adaptiveStoppedScriptLine(lineWidth: Int) -> String {
    fittingCenteredLine(
        candidates: [
            (
                "SCRIPT STOPPED.",
                whiteText("SCRIPT ") + "\(ANSI.boldRed)STOPPED\(ANSI.reset)" + whiteText(".")
            ),
            ("STOPPED.", "\(ANSI.boldRed)STOPPED\(ANSI.reset)" + whiteText(".")),
            ("STOP", "\(ANSI.boldRed)STOP\(ANSI.reset)"),
        ],
        lineWidth: lineWidth
    )
}

private func unlockedLine(lineWidth: Int) -> String {
    let text = "INPUT UNLOCKED!"
    let styledText = whiteText("INPUT ") +
        "\(ANSI.boldGreen)UNLOCKED\(ANSI.reset)" +
        whiteText("!")

    return centeredLine(visibleText: text, styledText: styledText, lineWidth: lineWidth)
}

private func unlockedNowLine(lineWidth: Int) -> String {
    let text = "INPUT UNLOCKED!"
    let styledText = whiteText("INPUT ") +
        "\(ANSI.boldGreen)UNLOCKED\(ANSI.reset)" +
        whiteText("!")

    return centeredLine(visibleText: text, styledText: styledText, lineWidth: lineWidth)
}

private func stoppedScriptLine(lineWidth: Int) -> String {
    let text = "SCRIPT STOPPED."
    let styledText = whiteText("SCRIPT ") +
        "\(ANSI.boldRed)STOPPED\(ANSI.reset)" +
        whiteText(".")

    return centeredLine(visibleText: text, styledText: styledText, lineWidth: lineWidth)
}

private func stoppedUnlockedLine(lineWidth: Int) -> String {
    let text = "INPUT UNLOCKED."
    let styledText = whiteText("INPUT ") +
        "\(ANSI.boldGreen)UNLOCKED\(ANSI.reset)" +
        whiteText(".")

    return centeredLine(visibleText: text, styledText: styledText, lineWidth: lineWidth)
}

private func renderLockDisplay(totalSeconds: Int, remainingSeconds: Int, redraw: Bool) {
    let width = progressBarWidth(totalSeconds: totalSeconds)
    let lineWidth = 3 + String(totalSeconds).count + width
    let linePrefix = redraw ? "\(ANSI.cursorUpThreeLines)" : ""
    let barLine = progressBarLine(totalSeconds: totalSeconds, remainingSeconds: remainingSeconds, width: width)
    let timeLine = secondsLine(remainingSeconds: remainingSeconds, lineWidth: lineWidth)

    writeRaw("\(linePrefix)\r\(ANSI.clearLine)\(barLine)\n\r\(ANSI.clearLine)\(timeLine)\n\r\(ANSI.clearLine)\n")
}

private func renderStoppedDisplay(totalSeconds: Int, remainingSeconds: Int, lineWidth: Int) {
    let width = progressBarWidth(totalSeconds: totalSeconds)
    let barLine = progressBarLine(
        totalSeconds: totalSeconds,
        remainingSeconds: remainingSeconds,
        width: width,
        remainingColor: ANSI.red
    )

    writeRaw(
        "\(ANSI.cursorUpThreeLines)\r\(ANSI.clearLine)\(barLine)\n" +
            "\(ANSI.cursorDownOneLine)" +
            "\r\(ANSI.clearLine)\n" +
            "\r\(ANSI.clearLine)\(stoppedScriptLine(lineWidth: lineWidth))\n" +
            "\r\(ANSI.clearLine)\(stoppedUnlockedLine(lineWidth: lineWidth))\n\n"
    )
}

private func renderWasLockedTitle(totalSeconds: Int, lineWidth: Int) {
    writeRaw(
        "\(ANSI.cursorUp(5))\r\(ANSI.clearLine)\(wasLockedTitleLine(totalSeconds: totalSeconds, lineWidth: lineWidth))\n" +
            "\(ANSI.cursorDown(3))\n"
    )
}

private enum DisplayPhase {
    case locked(remainingSeconds: Int)
    case stopped(remainingSeconds: Int)
    case finished
}

private final class LockDisplayRenderer {
    private let totalSeconds: Int
    private let usesAdaptiveLayout: Bool
    private let legacyLineWidth: Int
    private var hasRenderedAdaptiveDisplay = false
    private var adaptiveLineCount = 0
    private var lastTerminalSize: TerminalSize?

    var isAdaptive: Bool {
        usesAdaptiveLayout
    }

    init(totalSeconds: Int) {
        self.totalSeconds = totalSeconds
        self.usesAdaptiveLayout = currentTerminalSize() != nil
        self.legacyLineWidth = 3 + String(totalSeconds).count + progressBarWidth(totalSeconds: totalSeconds)
    }

    func terminalSizeChanged() -> Bool {
        guard usesAdaptiveLayout, let size = currentTerminalSize() else {
            return false
        }

        return size != lastTerminalSize
    }

    func renderLocked(remainingSeconds: Int) {
        if usesAdaptiveLayout {
            if !hasRenderedAdaptiveDisplay {
                writeRaw("\n")
            }
            renderAdaptiveDisplay(phase: .locked(remainingSeconds: remainingSeconds))
            return
        }

        if hasRenderedAdaptiveDisplay {
            renderLockDisplay(totalSeconds: totalSeconds, remainingSeconds: remainingSeconds, redraw: true)
        } else {
            writeRaw("\n\(stopInstructionLine(lineWidth: legacyLineWidth))\n\n\(lockTitleLine(lineWidth: legacyLineWidth))\n\n")
            renderLockDisplay(totalSeconds: totalSeconds, remainingSeconds: remainingSeconds, redraw: false)
            hasRenderedAdaptiveDisplay = true
        }
    }

    func renderStopped(remainingSeconds: Int) {
        if usesAdaptiveLayout {
            renderAdaptiveDisplay(phase: .stopped(remainingSeconds: remainingSeconds))
        } else {
            renderStoppedDisplay(
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                lineWidth: legacyLineWidth
            )
        }
    }

    func renderFinished(lastDisplayedSecond: Int) {
        if usesAdaptiveLayout {
            renderAdaptiveDisplay(phase: .finished)
            return
        }

        if lastDisplayedSecond != 0 {
            renderLockDisplay(totalSeconds: totalSeconds, remainingSeconds: 0, redraw: true)
        }
        renderWasLockedTitle(totalSeconds: totalSeconds, lineWidth: legacyLineWidth)
        writeRaw("\(unlockedNowLine(lineWidth: legacyLineWidth))\n\n")
    }

    private func renderAdaptiveDisplay(phase: DisplayPhase) {
        guard let size = currentTerminalSize() ?? lastTerminalSize else {
            return
        }

        lastTerminalSize = size
        renderAdaptiveLines(lines(for: phase, size: size))
    }

    private func renderAdaptiveLines(_ lines: [String]) {
        if hasRenderedAdaptiveDisplay {
            writeRaw(ANSI.cursorUp(adaptiveLineCount))
            for _ in 0..<adaptiveLineCount {
                writeRaw("\r\(ANSI.clearLine)\n")
            }
            writeRaw(ANSI.cursorUp(adaptiveLineCount))
        }

        for line in lines {
            writeRaw("\r\(ANSI.clearLine)\(line)\n")
        }

        hasRenderedAdaptiveDisplay = true
        adaptiveLineCount = lines.count
    }

    private func lines(for phase: DisplayPhase, size: TerminalSize) -> [String] {
        let columns = max(1, size.columns)
        let rows = max(1, size.rows)

        switch phase {
        case .locked(let remainingSeconds):
            return adaptiveLockedLines(columns: columns, rows: rows, remainingSeconds: remainingSeconds)
        case .stopped(let remainingSeconds):
            return adaptiveStoppedLines(columns: columns, rows: rows, remainingSeconds: remainingSeconds)
        case .finished:
            return adaptiveFinishedLines(columns: columns, rows: rows)
        }
    }

    private func adaptiveLockedLines(columns: Int, rows: Int, remainingSeconds: Int) -> [String] {
        let barLine = adaptiveProgressBarLine(
            columns: columns,
            remainingSeconds: remainingSeconds,
            remainingColor: ANSI.green
        )
        let timeLine = adaptiveSecondsLine(remainingSeconds: remainingSeconds, lineWidth: columns)

        if rows == 1 {
            return [adaptiveCompactStatusLine(columns: columns, remainingSeconds: remainingSeconds, remainingColor: ANSI.green)]
        }
        if rows == 2 {
            return [barLine, timeLine]
        }
        if rows == 3 {
            return [
                adaptiveLockTitleLine(lineWidth: columns),
                barLine,
                timeLine,
            ]
        }
        if rows == 4 {
            return [
                adaptiveStopInstructionLine(lineWidth: columns),
                adaptiveLockTitleLine(lineWidth: columns),
                barLine,
                timeLine,
            ]
        }

        return [
            adaptiveStopInstructionLine(lineWidth: columns),
            "",
            adaptiveLockTitleLine(lineWidth: columns),
            "",
            barLine,
            timeLine,
            "",
        ]
    }

    private func adaptiveStoppedLines(columns: Int, rows: Int, remainingSeconds: Int) -> [String] {
        let barLine = adaptiveProgressBarLine(
            columns: columns,
            remainingSeconds: remainingSeconds,
            remainingColor: ANSI.red
        )
        let timeLine = adaptiveSecondsLine(remainingSeconds: remainingSeconds, lineWidth: columns)

        if rows == 1 {
            return [adaptiveCompactStatusLine(columns: columns, remainingSeconds: remainingSeconds, remainingColor: ANSI.red)]
        }
        if rows == 2 {
            return [barLine, adaptiveStoppedScriptLine(lineWidth: columns)]
        }
        if rows == 3 {
            return [adaptiveStoppedScriptLine(lineWidth: columns), barLine, adaptiveUnlockedLine(lineWidth: columns)]
        }
        if rows == 4 {
            return [
                adaptiveStoppedScriptLine(lineWidth: columns),
                barLine,
                timeLine,
                adaptiveUnlockedLine(lineWidth: columns),
            ]
        }

        return [
            adaptiveStoppedScriptLine(lineWidth: columns),
            "",
            barLine,
            timeLine,
            "",
            adaptiveUnlockedLine(lineWidth: columns),
            "",
        ]
    }

    private func adaptiveFinishedLines(columns: Int, rows: Int) -> [String] {
        let barLine = adaptiveProgressBarLine(
            columns: columns,
            remainingSeconds: 0,
            remainingColor: ANSI.green
        )
        let timeLine = adaptiveSecondsLine(remainingSeconds: 0, lineWidth: columns)

        if rows == 1 {
            return [adaptiveCompactStatusLine(columns: columns, remainingSeconds: 0, remainingColor: ANSI.green)]
        }
        if rows == 2 {
            return [barLine, adaptiveUnlockedLine(lineWidth: columns)]
        }
        if rows == 3 {
            return [adaptiveWasLockedTitleLine(totalSeconds: totalSeconds, lineWidth: columns), barLine, adaptiveUnlockedLine(lineWidth: columns)]
        }
        if rows == 4 {
            return [
                adaptiveWasLockedTitleLine(totalSeconds: totalSeconds, lineWidth: columns),
                barLine,
                timeLine,
                adaptiveUnlockedLine(lineWidth: columns),
            ]
        }

        return [
            adaptiveWasLockedTitleLine(totalSeconds: totalSeconds, lineWidth: columns),
            "",
            barLine,
            timeLine,
            "",
            adaptiveUnlockedLine(lineWidth: columns),
            "",
        ]
    }

    private func adaptiveProgressBarLine(
        columns: Int,
        remainingSeconds: Int,
        remainingColor: String
    ) -> String {
        let totalSecondsWidth = String(totalSeconds).count
        let labelWidth = 3 + totalSecondsWidth
        guard columns > labelWidth else {
            let width = max(1, columns)
            return coloredBar(
                totalSeconds: totalSeconds,
                remainingSeconds: remainingSeconds,
                width: width,
                remainingColor: remainingColor
            )
        }

        let availableWidth = max(1, columns - labelWidth)
        let preferredWidth = min(100, max(40, availableWidth))
        let barWidth = min(preferredWidth, availableWidth)
        let visibleWidth = labelWidth + barWidth
        let barLine = progressBarLine(
            totalSeconds: totalSeconds,
            remainingSeconds: remainingSeconds,
            width: barWidth,
            remainingColor: remainingColor
        )

        return centeredStyledLine(
            visibleWidth: visibleWidth,
            styledText: barLine,
            lineWidth: columns
        )
    }

    private func adaptiveCompactStatusLine(
        columns: Int,
        remainingSeconds: Int,
        remainingColor: String
    ) -> String {
        let counter = "\(remainingSeconds)s "
        let barWidth = max(1, columns - counter.count)
        let bar = coloredBar(
            totalSeconds: totalSeconds,
            remainingSeconds: remainingSeconds,
            width: barWidth,
            remainingColor: remainingColor
        )

        if counter.count >= columns {
            return whiteText(String("\(remainingSeconds)s".prefix(max(1, columns))))
        }

        return highlightedSeconds(remainingSeconds) + whiteText("s ") + bar
    }
}

private func ensureAccessibilityPermission() -> Bool {
    let options = [
        kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
    ] as CFDictionary

    return AXIsProcessTrustedWithOptions(options)
}

private final class HIDSeizer {
    private let manager: IOHIDManager
    private var isOpen = false

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, Self.matchingDictionaries() as CFArray)
    }

    func open() -> IOReturn {
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        isOpen = result == kIOReturnSuccess
        return result
    }

    func close() {
        guard isOpen else {
            return
        }

        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
    }

    private static func matchingDictionaries() -> [NSDictionary] {
        [
            matchingDictionary(page: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Keyboard),
            matchingDictionary(page: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Keypad),
            matchingDictionary(page: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Mouse),
            matchingDictionary(page: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Pointer),
            matchingDictionary(page: kHIDPage_Digitizer, usage: kHIDUsage_Dig_TouchPad),
            matchingDictionary(page: kHIDPage_Consumer, usage: 1),
        ]
    }

    private static func matchingDictionary(page: Int, usage: Int) -> NSDictionary {
        [
            kIOHIDDeviceUsagePageKey: page,
            kIOHIDDeviceUsageKey: usage,
        ] as NSDictionary
    }
}

private func cgBool(_ value: Bool) -> boolean_t {
    value ? 1 : 0
}

private func currentCursorPosition() -> CGPoint {
    CGEvent(source: nil)?.location ?? .zero
}

private func makeEventTap(location: CGEventTapLocation, mask: CGEventMask) -> (
    tap: CFMachPort,
    source: CFRunLoopSource
)? {
    guard let eventTap = CGEvent.tapCreate(
        tap: location,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: mask,
        callback: eventTapCallback,
        userInfo: nil
    ) else {
        return nil
    }

    guard let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0) else {
        return nil
    }

    return (eventTap, runLoopSource)
}

private func restoreInputState(
    hidSeizer: HIDSeizer?,
    eventTaps: [CFMachPort],
    runLoopSources: [CFRunLoopSource],
    cursorPosition: CGPoint?
) {
    for eventTap in eventTaps {
        CGEvent.tapEnable(tap: eventTap, enable: false)
    }
    for runLoopSource in runLoopSources {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
    }

    hidSeizer?.close()
    restoreCursorAssociation()
    if let cursorPosition {
        CGWarpMouseCursorPosition(cursorPosition)
    }
}

private func startCursorAssociationWatchdog(duration: TimeInterval) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [
        "swift",
        CommandLine.arguments[0],
        "--restore-cursor-after",
        String(max(1, duration + 2)),
    ]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice

    try? process.run()
}

private func installSignalCleanupHandlers(cleanup: @escaping () -> Void) -> [DispatchSourceSignal] {
    let signals: [Int32] = [SIGINT, SIGTERM, SIGHUP, SIGQUIT]

    return signals.map { signalNumber in
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
        source.setEventHandler {
            cleanup()
            exit(128 + signalNumber)
        }
        source.resume()
        return source
    }
}

private let blockedEventTypes: [CGEventType] = [
    .leftMouseDown,
    .leftMouseUp,
    .rightMouseDown,
    .rightMouseUp,
    .mouseMoved,
    .leftMouseDragged,
    .rightMouseDragged,
    .keyDown,
    .keyUp,
    .flagsChanged,
    .scrollWheel,
    .tabletPointer,
    .tabletProximity,
    .otherMouseDown,
    .otherMouseUp,
    .otherMouseDragged,
    // kCGEventSystemDefined / NX_SYSDEFINED, used by media and special keys.
    CGEventType(rawValue: 14)!,
    // NSEventTypeBeginGesture, EndGesture, and Gesture for trackpad gestures.
    CGEventType(rawValue: 19)!,
    CGEventType(rawValue: 20)!,
    CGEventType(rawValue: 29)!,
]

private let earlyStopKeyCode: Int64 = 32
private var shouldStopEarly = false

private func isEarlyStopShortcut(type: CGEventType, event: CGEvent) -> Bool {
    guard type == .keyDown else {
        return false
    }

    let flags = event.flags
    let hasRequiredModifiers = flags.contains(.maskCommand) && flags.contains(.maskShift)
    let hasConflictingModifiers = flags.contains(.maskAlternate) || flags.contains(.maskControl)
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

    return hasRequiredModifiers && !hasConflictingModifiers && keyCode == earlyStopKeyCode
}

private let eventTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        return Unmanaged.passUnretained(event)
    }

    if isEarlyStopShortcut(type: type, event: event) {
        shouldStopEarly = true
    }

    return nil
}

do {
    let mode = try parseArguments(Array(CommandLine.arguments.dropFirst()))
    let config: Config
    switch mode {
    case .lock(let lockConfig):
        config = lockConfig
    case .setDefault(let providedDuration):
        let duration = try providedDuration ?? promptForDefaultDuration()
        try saveDefaultDuration(duration)
        print("Default lock duration set to \(durationText(duration)) seconds.")
        exit(0)
    case .restoreCursor(let delay):
        runCursorAssociationRestorer(after: delay)
    }

    var hidSeizer: HIDSeizer?
    var eventTaps: [CFMachPort] = []
    var runLoopSources: [CFRunLoopSource] = []
    var lockedCursorPosition: CGPoint?
    var signalCleanupHandlers: [DispatchSourceSignal] = []
    var didRestoreInputState = false

    func cleanupInputState() {
        guard !didRestoreInputState else {
            return
        }

        didRestoreInputState = true
        restoreInputState(
            hidSeizer: hidSeizer,
            eventTaps: eventTaps,
            runLoopSources: runLoopSources,
            cursorPosition: lockedCursorPosition
        )
    }

    restoreCursorAssociation()

    defer {
        cleanupInputState()
        _ = signalCleanupHandlers
    }

    guard ensureAccessibilityPermission() else {
        fputs(
            """
            KeyLock needs Accessibility permission before it can block input.
            Grant permission to your terminal app in System Settings > Privacy & Security > Accessibility, then run the command again.

            """,
            stderr
        )
        exit(2)
    }

    let mask = eventMask(for: blockedEventTypes)
    guard let hidEventTap = makeEventTap(location: .cghidEventTap, mask: mask) else {
        fputs(
            """
            Failed to create an input event tap.
            Check Accessibility permission for your terminal app and try again.

            """,
            stderr
        )
        exit(3)
    }
    eventTaps.append(hidEventTap.tap)
    runLoopSources.append(hidEventTap.source)

    if let sessionEventTap = makeEventTap(location: .cgSessionEventTap, mask: mask) {
        eventTaps.append(sessionEventTap.tap)
        runLoopSources.append(sessionEventTap.source)
    }

    lockedCursorPosition = currentCursorPosition()
    let createdHIDSeizer = HIDSeizer()
    hidSeizer = createdHIDSeizer
    _ = createdHIDSeizer.open()

    signalCleanupHandlers = installSignalCleanupHandlers(cleanup: cleanupInputState)
    startCursorAssociationWatchdog(duration: config.duration)

    let cursorAssociationError = CGAssociateMouseAndMouseCursorPosition(cgBool(false))
    if cursorAssociationError != .success {
        fputs(
            """
            Warning: failed to detach the mouse/trackpad from the cursor (\(cursorAssociationError.rawValue)).
            Key and click events will still be blocked, but pointer movement may not be fully locked.

            """,
            stderr
        )
    }

    for runLoopSource in runLoopSources {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
    }
    for eventTap in eventTaps {
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    let totalDisplaySeconds = max(1, Int(ceil(config.duration)))
    let display = LockDisplayRenderer(totalSeconds: totalDisplaySeconds)
    let endTime = Date().addingTimeInterval(config.duration)
    var lastDisplayedSecond = totalDisplaySeconds
    var stoppedEarly = false

    display.renderLocked(remainingSeconds: totalDisplaySeconds)

    while true {
        if shouldStopEarly {
            stoppedEarly = true
            break
        }

        let remaining = endTime.timeIntervalSinceNow
        guard remaining > 0 else {
            break
        }

        let displayedSecond = min(totalDisplaySeconds, Int(ceil(remaining)))
        if displayedSecond != lastDisplayedSecond || display.terminalSizeChanged() {
            display.renderLocked(remainingSeconds: displayedSecond)
            lastDisplayedSecond = displayedSecond
        }

        if let lockedCursorPosition {
            CGWarpMouseCursorPosition(lockedCursorPosition)
        }

        CFRunLoopRunInMode(.defaultMode, 0.05, true)
        for eventTap in eventTaps {
            CGEvent.tapEnable(tap: eventTap, enable: true)
        }
    }

    if stoppedEarly {
        cleanupInputState()
        display.renderStopped(remainingSeconds: lastDisplayedSecond)
    } else {
        display.renderFinished(lastDisplayedSecond: lastDisplayedSecond)
    }
} catch let error as CLIError {
    if error.showsUsage {
        fputs("\(error.description)\n\n\(usage())\n", stderr)
    } else {
        fputs("\(error.description)\n", stderr)
    }
    exit(1)
} catch {
    fputs("Unexpected error: \(error)\n", stderr)
    exit(1)
}
