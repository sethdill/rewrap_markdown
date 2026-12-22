// Copyright 2026 Seth Dillingham
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Formats Markdown documents, selected line ranges, and Git commit messages.
public enum RewrapMarkdown {
    /// List indentation policy for preserving whitespace or using tabs or spaces.
    public enum IndentStyle: String {
        case preserve, tabs, spaces
    }

    /// The release version shared with the Python formatter.
    public static let version = "0.5.2"
    /// Default wrap width for Markdown documents, in columns.
    public static let defaultWidth = 70
    /// Default wrap width for Git commit bodies, in columns.
    public static let defaultCommitMessageWidth = 72

    /// The program name and version printed by `--version`.
    public static var versionString: String {
        "rewrap-markdown \(version)"
    }

    /// Try the first argument, then `MD_REWRAP_WIDTH`, then the fallback.
    ///
    /// - Parameters:
    ///   - arguments: Arguments after the executable name. Only the first is examined.
    ///   - environment: Variables to check if the first argument supplies no width.
    ///   - fallback: Width to use if neither source supplies an integer.
    /// - Returns: The first valid integer. Zero unwraps and negatives become one.
    public static func width(
        arguments: [String] = Array(CommandLine.arguments.dropFirst()),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fallback: Int = defaultWidth
    ) -> Int {
        if let first = arguments.first, let value = Int(first) {
            return normalizedWidth(value)
        }
        if let env = environment["MD_REWRAP_WIDTH"], let value = Int(env) {
            return normalizedWidth(value)
        }
        return normalizedWidth(fallback)
    }

    /// Reflow Markdown using the original list indentation where possible.
    ///
    /// - Parameters:
    ///   - text: The Markdown document.
    ///   - width: Available columns, or zero to unwrap.
    /// - Returns: The formatted document with leading YAML front matter preserved.
    public static func rewrap(_ text: String, width: Int) -> String {
        rewrap(text, width: width, indent: .preserve)
    }

    /// Reflow Markdown prose while preserving block structure and explicit hard breaks.
    ///
    /// - Parameters:
    ///   - text: The Markdown document.
    ///   - width: Available columns, or zero to unwrap.
    ///   - indent: How to indent list markers and continuation lines.
    ///   - repair: Remove extra spaces inside matched delimiters around inline code.
    ///   - utf16Width: Count UTF-16 code units instead of Swift characters.
    /// - Returns: The formatted document, unchanged if front matter is unclosed.
    public static func rewrap(_ text: String, width: Int, indent: IndentStyle = .preserve, repair: Bool = false, utf16Width: Bool = false) -> String {
        rewrapDocument(text, width: normalizedWidth(width), indent: indent, repair: repair, utf16Width: utf16Width)
    }

    /// An inclusive, one-based selection of source lines for `--lines`.
    public struct LineRange {
        /// First selected line.
        public let start: Int
        /// Last selected line.
        public let end: Int

        /// Parse a `START:END` selection. Document bounds are checked during formatting.
        ///
        /// - Parameter argument: Two positive decimal line numbers. Invalid or reversed
        ///   ranges produce `nil`.
        public init?(_ argument: String) {
            let parts = argument.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
                  let start = Int(parts[0]), let end = Int(parts[1]),
                  start > 0, end >= start else { return nil }
            self.start = start
            self.end = end
        }
    }

    /// A selection that extends beyond the end of the input document.
    public struct LineRangeError: LocalizedError {
        /// The selection that failed validation.
        public let range: LineRange
        /// Number of lines in the input document.
        public let lineCount: Int

        /// A diagnostic identifying the selection and document length.
        public var errorDescription: String? {
            "--lines \(range.start):\(range.end) is out of bounds for input with \(lineCount) lines."
        }
    }

    /// Reflow entire prose blocks touched by the selected lines.
    ///
    /// Selecting a list item includes its direct paragraphs. Nested items are independent.
    ///
    /// - Parameters:
    ///   - text: The complete Markdown document.
    ///   - ranges: Inclusive, one-based selections in any order.
    ///   - width: Available columns, or zero to unwrap.
    ///   - indent: How to indent list markers and continuation lines.
    ///   - repair: Remove extra spaces inside matched delimiters around inline code.
    ///   - utf16Width: Count UTF-16 code units instead of Swift characters.
    /// - Returns: The document with selected prose replaced and untouched lines preserved.
    /// - Throws: `LineRangeError` if any selection extends past the last source line.
    public static func rewrap(
        _ text: String, lines ranges: [LineRange], width: Int,
        indent: IndentStyle = .preserve, repair: Bool = false, utf16Width: Bool = false
    ) throws -> String {
        let source = sourceLines(text)
        for range in ranges where range.end > source.count {
            throw LineRangeError(range: range, lineCount: source.count)
        }

        var edits: [ProseEdit] = []
        let context = IndentContext(style: indent, repair: repair, utf16Width: utf16Width)
        _ = processBlock(source.map(\.text), width: normalizedWidth(width),
                         context: context, lazyLines: [],
                         start: frontMatterLineCount(source), collect: { edits.append($0) })

        let sortedRanges = ranges.sorted { $0.start < $1.start }
        var selected: Set<Int> = []
        var rangeIndex = 0
        for edit in edits {
            while rangeIndex < sortedRanges.count, sortedRanges[rangeIndex].end <= edit.span.lowerBound {
                rangeIndex += 1
            }
            if rangeIndex < sortedRanges.count, sortedRanges[rangeIndex].start <= edit.span.upperBound {
                selected.insert(edit.group ?? edit.span.lowerBound)
            }
        }

        var output = ""
        var cursor = 0
        for edit in edits where selected.contains(edit.group ?? edit.span.lowerBound) {
            for line in source[cursor..<edit.span.lowerBound] {
                output += line.text + line.ending
            }
            let rendered = edit.render(normalizedWidth(width), 0)
            let last = edit.span.upperBound - 1
            for (index, line) in rendered.enumerated() {
                let ending = index == rendered.count - 1 ? source[last].ending
                    : source[min(edit.span.lowerBound + index, max(edit.span.lowerBound, last - 1))].ending
                output += line + (index < rendered.count - 1 && ending.isEmpty ? "\n" : ending)
            }
            cursor = edit.span.upperBound
        }
        for line in source[cursor...] {
            output += line.text + line.ending
        }
        return output
    }

    /// Reflow the body of a Git commit message with the default formatting options.
    ///
    /// - Parameters:
    ///   - text: A commit message with LF line endings.
    ///   - width: Available columns, or zero to unwrap.
    /// - Returns: The message with subject, comments, trailers, and final newline preserved.
    public static func rewrapCommitMessage(
        _ text: String,
        width: Int = defaultCommitMessageWidth
    ) -> String {
        rewrapCommitMessage(text, width: width, indent: .preserve)
    }

    /// Reflow the body of a Git commit message.
    ///
    /// - Parameters:
    ///   - text: A commit message with LF line endings.
    ///   - width: Available columns, or zero to unwrap.
    ///   - indent: How to indent list markers and continuation lines.
    ///   - repair: Remove extra spaces inside matched delimiters around inline code.
    ///   - utf16Width: Count UTF-16 code units instead of Swift characters.
    /// - Returns: The message with subject, comments, trailers, and final newline preserved.
    public static func rewrapCommitMessage(
        _ text: String,
        width: Int = defaultCommitMessageWidth,
        indent: IndentStyle = .preserve,
        repair: Bool = false, utf16Width: Bool = false
    ) -> String {
        let hadTrailingNewline = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hadTrailingNewline, lines.last == "" {
            lines.removeLast()
        }

        guard let subject = lines.first else {
            return text
        }

        let body = processCommitMessageBody(
            Array(lines.dropFirst()),
            width: normalizedWidth(width),
            indent: indent, repair: repair, utf16Width: utf16Width
        )
        var result = ([subject] + body).joined(separator: "\n")
        if hadTrailingNewline {
            result += "\n"
        }
        return result
    }
}

/// Normalize a requested width for the parser.
///
/// - Parameter width: Requested column limit.
/// - Returns: Zero for unwrap mode, otherwise at least one column.
private func normalizedWidth(_ width: Int) -> Int {
    width == 0 ? 0 : max(1, width)
}

/// Separate leading YAML front matter before formatting the document body.
///
/// - Parameters:
///   - document: Complete Markdown source.
///   - width: Available columns, or zero to unwrap.
///   - indent: How to indent list markers and continuation lines.
///   - repair: Remove extra spaces inside matched delimiters around inline code.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: The original front matter followed by the formatted body.
private func rewrapDocument(_ document: String, width: Int, indent: RewrapMarkdown.IndentStyle, repair: Bool, utf16Width: Bool) -> String {
    var prefix = ""
    var text = document
    if document.hasPrefix("---") {
        let source = sourceLines(document)
        let count = frontMatterLineCount(source)
        if count > 0 {
            if count == source.count { return document }
            prefix = source.prefix(count).map { $0.text + $0.ending }.joined()
            text = source.dropFirst(count).map { $0.text + ($0.ending.isEmpty ? "" : "\n") }.joined()
        }
    }
    let hadTrailingNewline = text.hasSuffix("\n")
    var lines = text.components(separatedBy: "\n")
    if hadTrailingNewline, lines.last == "" {
        lines.removeLast()
    }

    var result = processBlock(lines, width: width, indent: indent, repair: repair, utf16Width: utf16Width).joined(separator: "\n")
    if hadTrailingNewline {
        result += "\n"
    }
    return prefix + result
}

/// Find a YAML block opened by `---` on the first line.
///
/// - Parameter lines: Source lines paired with their original terminators.
/// - Returns: Zero without an opener, the line count through the closing delimiter, or the
///   full count if unclosed.
private func frontMatterLineCount(_ lines: [(text: String, ending: String)]) -> Int {
    guard lines.first?.text == "---" else { return 0 }
    let closing = lines.indices.dropFirst().first { lines[$0].text == "---" || lines[$0].text == "..." }
    return closing.map { $0 + 1 } ?? lines.count
}

private let blank = RegexPattern(#"^\s*$"#)
private let fence = RegexPattern(#"^( {0,3})(`{3,}|~{3,})\s*(.*)$"#)
private let atx = RegexPattern(#"^ {0,3}#{1,6}(?:\s+.*|)$"#)
private let thematicBreak = RegexPattern(#"^ {0,3}(?:-(?:[ \t]*-){2,}|\*(?:[ \t]*\*){2,}|_(?:[ \t]*_){2,})[ \t]*$"#)
private let setextH1 = RegexPattern(#"^ {0,3}=+ *$"#)
private let setextH2 = RegexPattern(#"^ {0,3}-+ *$"#)
private let blockquote = RegexPattern(#"^ {0,3}>( ?)(.*)$"#)
private let taskMarker = RegexPattern(#"^\[[ xX-]\][ \t]+"#)
private let listMarker = RegexPattern(#"^([ \t]*)([-*+]|\d{1,9}[.)])([ \t]+)(.*)$"#)
private let footnote = RegexPattern(#"^\[\^([^\]]+)\]:( +)(.*)$"#)
private let referenceDefinition = RegexPattern(#"^ {0,3}\[[^\]]+\]:\s+\S+.*$"#)
private let tableDelimiter = RegexPattern(#"^ {0,3}\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$"#)
private let htmlBlockStart = RegexPattern(#"^ {0,3}</?[a-zA-Z][a-zA-Z0-9-]*(?:\s|/?>|$)"#)
private let htmlCommentStart = RegexPattern(#"^ {0,3}<!--"#)
private let htmlCommentEnd = RegexPattern(#"-->\s*$"#)
private let htmlDeclarationStart = RegexPattern(#"^ {0,3}<(?:\?|![A-Za-z]|!\[CDATA\[)"#)
private let gfmAlertMarker = RegexPattern(#"^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*$"#)
// Only an odd run of backslashes ends in an unescaped hard-break marker.
private let hardBreak = RegexPattern(#"(?<!\\)(?:\\\\)*(\\)$| {2,}$"#)
private let commitComment = RegexPattern(#"^[ \t]*#"#)
private let commitTrailer = RegexPattern(#"^[A-Za-z0-9][A-Za-z0-9-]*[ \t]*[:=][ \t]+.+$"#)
/// Split a document at LF, CR, and CRLF boundaries.
///
/// - Parameter text: The complete source document.
/// - Returns: Line and terminator pairs. The last terminator may be empty.
private func sourceLines(_ text: String) -> [(text: String, ending: String)] {
    var lines: [(String, String)] = []
    var start = text.startIndex
    for index in text.indices {
        let character = text[index]
        if character == "\n" || character == "\r" || character == "\r\n" {
            lines.append((String(text[start..<index]), String(character)))
            start = text.index(after: index)
        }
    }
    if start < text.endIndex {
        lines.append((String(text[start...]), ""))
    }
    return lines
}

/// Renders prose within the remaining width at a zero-based output column.
private typealias ProseRenderer = (_ width: Int, _ column: Int) -> [String]

/// Receives a deferred edit in the current container’s line coordinates.
private typealias EditCollector = (ProseEdit) -> Void

/// The next index is relative to the input array, even when parsing starts partway through it.
private typealias BlockResult = (rendered: [String], nextIndex: Int)

/// A deferred replacement for a zero-based, half-open span in the current container.
private struct ProseEdit {
    var span: Range<Int>
    /// Selection key shared by paragraphs in one item, or `nil` for a standalone edit.
    var group: Int?
    /// Whether this paragraph belongs directly to the current container.
    var direct = true
    /// Renders the replacement given the remaining width and the starting output column.
    var render: ProseRenderer

    /// Translate a child edit into its parent’s line coordinates.
    ///
    /// - Parameters:
    ///   - offset: Index of the first child line in the parent.
    ///   - render: Replacement renderer that restores the parent prefix.
    /// - Returns: An indirect edit with the span and any selection key shifted by `offset`.
    func nested(at offset: Int, render: @escaping ProseRenderer) -> Self {
        Self(span: (span.lowerBound + offset)..<(span.upperBound + offset),
             group: group.map { $0 + offset },
             direct: false, render: render)
    }
}

/// Tracks source and output columns separately because changing a prefix can shift tab stops.
private struct IndentContext {
    let style: RewrapMarkdown.IndentStyle
    var input = 0
    var output = 0
    var repair = false
    var utf16Width = false

    var tabStopsShift: Bool { input % 4 != output % 4 }

    /// Advance both columns past a container prefix.
    ///
    /// - Parameters:
    ///   - input: Source prefix width in columns.
    ///   - output: Rendered prefix width in columns.
    /// - Returns: A child context with the same formatting options.
    func nested(input: Int, output: Int) -> Self {
        Self(style: style, input: self.input + input, output: self.output + output, repair: repair, utf16Width: utf16Width)
    }
}

/// Format a complete sequence of top-level blocks.
///
/// - Parameters:
///   - lines: Source lines without terminators.
///   - width: Available columns, or zero to unwrap.
///   - indent: How to indent list markers and continuation lines.
///   - repair: Remove extra spaces inside matched delimiters around inline code.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: Rendered lines without terminators.
private func processBlock(_ lines: [String], width: Int, indent: RewrapMarkdown.IndentStyle, repair: Bool, utf16Width: Bool) -> [String] {
    processBlock(lines, width: width, context: IndentContext(style: indent, repair: repair, utf16Width: utf16Width), lazyLines: []).rendered
}

/// Parse Markdown blocks within one container.
///
/// An under-indented line can continue prose but cannot begin a block or extend a code fence.
/// Parsing stops when such a line belongs to the parent.
///
/// - Parameters:
///   - lines: Source lines without terminators.
///   - width: Available columns, or zero to unwrap.
///   - context: Input and output columns and formatting options for this container.
///   - lazyLines: Indices of under-indented lines eligible to continue prose.
///   - start: Zero-based index of the first line to examine.
///   - taskIndent: Extra columns aligning the opening paragraph with text after a checkbox,
///     if present.
///   - collect: Receives edits in source order. Pass `nil` to render immediately.
/// - Returns: Rendered lines and the first unconsumed index in `lines`. Starting at 5 and
///   consuming three lines yields 8. When collecting edits, use the callbacks instead of the
///   partial output.
private func processBlock(
    _ lines: [String], width: Int, context: IndentContext, lazyLines: Set<Int>,
    start: Int = 0, taskIndent: Int? = nil, collect: EditCollector? = nil
) -> BlockResult {
    var output: [String] = []
    var i = start

    while i < lines.count, !lazyLines.contains(i) {
        let line = lines[i]
        let syntax = blockSyntax(line, column: context.input)

        if blank.matches(line) {
            output.append("")
            i += 1
            continue
        }

        if let match = fence.firstMatch(in: syntax) {
            let fenceText = match[2]
            let fenceChar = String(fenceText.prefix(1))
            let fenceLength = fenceText.count
            let closingFence = RegexPattern(#"^ {0,3}("# + NSRegularExpression.escapedPattern(for: fenceChar) + #"{\#(fenceLength),})\s*$"#)
            var block = [context.tabStopsShift ? syntax : line]
            i += 1
            while i < lines.count, !lazyLines.contains(i) {
                let codeLine = lines[i]
                let codeSyntax = blockSyntax(codeLine, column: context.input)
                let isClose = closingFence.matches(codeSyntax)
                if context.tabStopsShift, isClose {
                    block.append(codeSyntax)
                } else {
                    block.append(rebaseCodeIndent(codeLine, width: match[1].count, context: context))
                }
                i += 1
                if isClose {
                    break
                }
            }
            output.append(contentsOf: block)
            continue
        }

        if thematicBreak.matches(syntax) {
            output.append(trimRight(context.tabStopsShift ? syntax : line))
            i += 1
            continue
        }

        if atx.matches(syntax) {
            output.append(trimRight(context.tabStopsShift ? syntax : line))
            i += 1
            continue
        }

        if gfmAlertMarker.matches(line) {
            output.append(trimRight(line))
            i += 1
            continue
        }

        if referenceDefinition.matches(syntax) {
            output.append(trimRight(context.tabStopsShift ? syntax : line))
            i += 1
            continue
        }

        if leadingIndent(line, column: context.input) >= 4 {
            while i < lines.count, !lazyLines.contains(i), blank.matches(lines[i]) || leadingIndent(lines[i], column: context.input) >= 4 {
                output.append(trimRight(rebaseCodeIndent(lines[i], width: 4, context: context)))
                i += 1
            }
            continue
        }

        if !blank.matches(line),
           !isBlockquote(syntax),
           listMarker.firstMatch(in: line) == nil,
           i + 1 < lines.count, !lazyLines.contains(i + 1),
           setextH1.matches(blockSyntax(lines[i + 1], column: context.input))
            || setextH2.matches(blockSyntax(lines[i + 1], column: context.input)) {
            output.append(trimRight(line))
            output.append(trimRight(lines[i + 1]))
            i += 2
            continue
        }

        if isHTMLBlockStart(syntax) {
            while i < lines.count, !lazyLines.contains(i), !blank.matches(lines[i]) {
                output.append(trimRight(lines[i]))
                i += 1
            }
            continue
        }

        if htmlCommentStart.matches(syntax) {
            while i < lines.count, !lazyLines.contains(i) {
                output.append(trimRight(lines[i]))
                let isEnd = htmlCommentEnd.matches(lines[i])
                i += 1
                if isEnd {
                    break
                }
            }
            continue
        }

        if isTableRow(line), i + 1 < lines.count, !lazyLines.contains(i + 1), tableDelimiter.matches(lines[i + 1]) {
            output.append(trimRight(line))
            output.append(trimRight(lines[i + 1]))
            i += 2
            while i < lines.count, !lazyLines.contains(i), isTableRow(lines[i]), !blank.matches(lines[i]) {
                output.append(trimRight(lines[i]))
                i += 1
            }
            continue
        }

        if let openingQuote = blockquote.firstMatch(in: syntax) {
            let start = i
            var inner: [String] = []
            while i < lines.count, !lazyLines.contains(i), let match = blockquote.firstMatch(in: blockSyntax(lines[i], column: context.input)) {
                inner.append(match[2])
                i += 1
            }
            let prefixLength = openingQuote.rangeEnd(1)
            let prefix = substring(syntax, toUTF16Offset: prefixLength)
            let collectQuoted: EditCollector? = collect.map { collect in
                { edit in
                    collect(edit.nested(at: start) { width, column in
                        edit.render(nestedWidth(width, removing: prefixLength), column + prefixLength)
                            .map { $0.isEmpty ? trimRight(prefix) : prefix + $0 }
                    })
                }
            }
            let rendered = processBlock(
                inner, width: nestedWidth(width, removing: 2),
                context: context.nested(input: openingQuote.rangeEnd(1), output: 2), lazyLines: [], collect: collectQuoted
            ).rendered
            output.append(contentsOf: rendered.map { $0.isEmpty ? ">" : "> " + $0 })
            continue
        }

        if let match = footnote.firstMatch(in: line) {
            let marker = "[^\(match[1])]: "
            let firstText = substring(line, fromUTF16Offset: match.rangeEnd(2))
            let item = processListItem(
                lines, start: i, marker: marker, firstText: firstText, width: width,
                context: context, parentLazyLines: lazyLines, allowsLazyLines: false, collect: collect
            )
            output.append(contentsOf: item.rendered)
            i = item.nextIndex
            continue
        }

        if let match = listMarker.firstMatch(in: line) {
            let marker = match[1] + match[2]
            let markerEnd = endColumn(marker, from: context.input)
            let padding = match[3]
            let paddingWidth = endColumn(padding, from: markerEnd) - markerEnd
            let inputPadding = paddingWidth <= 4 ? padding : " "
            let firstText = paddingWidth <= 4
                ? match[4]
                : dropIndent(padding, column: markerEnd, width: 1).text + match[4]
            let outputMarker: (Int) -> String = { column in
                renderListMarker(leading: match[1], marker: match[2], padding: inputPadding,
                                 tabPadding: paddingWidth <= 4,
                                 context: context.nested(input: 0, output: column - context.output))
            }
            let item = processListItem(
                lines, start: i, marker: marker + inputPadding, firstText: firstText, width: width,
                context: context, parentLazyLines: lazyLines, allowsLazyLines: true,
                outputMarker: outputMarker, collect: collect
            )
            if paddingWidth > 4, context.style == .preserve, !context.tabStopsShift {
                output.append(trimRight(line))
                output.append(contentsOf: item.rendered.dropFirst())
            } else {
                output.append(contentsOf: item.rendered)
            }
            i = item.nextIndex
            continue
        }

        let start = i
        var paragraph = [line]
        i += 1
        while i < lines.count, !blank.matches(lines[i]) {
            var continuation = lines[i]
            // Checkbox alignment belongs only to the opening paragraph.
            // Nested blocks and code retain the list's structural indent.
            if start == 0, let taskIndent, leadingIndent(continuation, column: context.input) == taskIndent {
                continuation = String(continuation.drop { $0 == " " || $0 == "\t" })
            }
            if startsNewBlock(continuation, column: context.input) { break }
            paragraph.append(continuation)
            i += 1
        }
        if let collect {
            let span = start..<i
            collect(ProseEdit(span: span) { width, column in
                wrapParagraphText(paragraph, width: width, column: column, repair: context.repair, utf16Width: context.utf16Width)
            })
        } else {
            output.append(contentsOf: wrapParagraphText(paragraph, width: width, column: context.output, repair: context.repair, utf16Width: context.utf16Width))
        }
    }

    return (output, i)
}

// Markdown syntax is opaque to punctuation rules. Treat bare square brackets
// as potentially referencing definitions outside the supplied text.
private let bracketedText = #"\[(?:\\.|[^\[\]\\]|\[[^\[\]]*\])*\]"#
private let linkDestination = #"\((?:\\.|[^()\\]|\([^()]*\))*\)"#
private let inlineAtomic = RegexPattern([
    #"\\[!-/:-@\[-`{-~]"#, // Markdown escape
    #"(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)|`+"#, // Code span or unmatched backtick run
    #"!?\#(bracketedText)\#(linkDestination)|\#(bracketedText)(?:\#(bracketedText))?"#,
    #"<!--.*?-->|</?[a-zA-Z][a-zA-Z0-9-]*(?:[^<>"']|"[^"]*"|'[^']*')*>"#,
    #"<[^ >]+>|(https?://\S+)"#, // Autolink or bare URL
    #"\{\{.*?\}\}|\{%.*?%\}|\$\{[^}]*\}"#, // Common template delimiters
].joined(separator: "|"))
// Nonbreaking spaces are part of a word rather than wrap opportunities.
private let inlineWords = RegexPattern(#"(?:\S|[\u00A0\u202F])+"#)

/// Split prose at safe wrapping points while keeping inline constructs intact.
///
/// - Parameters:
///   - source: Joined prose from one paragraph segment.
///   - repair: Remove extra spaces inside matched delimiters around inline code.
/// - Returns: Tokens that can be separated by a space or a line break.
private func tokenizeInline(_ source: String, repair: Bool) -> [String] {
    let text = source as NSString
    var opaque = Array(repeating: false, count: text.length)
    var codeStarts: [Int: Int] = [:]
    var codeEnds: Set<Int> = []
    var bareURLEnds: Set<Int> = []
    var ranges: [NSRange] = []

    /// Append a token range, merging it with an adjacent predecessor.
    ///
    /// - Parameter range: UTF-16 range in the source paragraph.
    func append(_ range: NSRange) {
        if let last = ranges.last, NSMaxRange(last) == range.location {
            ranges[ranges.count - 1].length += range.length
        } else {
            ranges.append(range)
        }
    }

    /// Append word ranges from the gap between inline constructs.
    ///
    /// - Parameters:
    ///   - start: First UTF-16 offset in the gap.
    ///   - end: Exclusive end of the gap in UTF-16 units.
    func appendWords(from start: Int, to end: Int) {
        let gap = text.substring(with: NSRange(location: start, length: end - start))
        for word in inlineWords.matches(in: gap) {
            append(NSRange(location: start + word.range.location, length: word.range.length))
        }
    }

    var cursor = 0
    for atom in inlineAtomic.matches(in: source) {
        let start = atom.range.location
        let end = NSMaxRange(atom.range)
        appendWords(from: cursor, to: start)
        append(atom.range)
        let opaqueEnd = atom[2].isEmpty ? end : ProsePunctuation.bareURLQuoteStart(in: source, range: atom.range)
        for index in start..<opaqueEnd { opaque[index] = true }
        if !atom[1].isEmpty {
            codeStarts[start] = end
            codeEnds.insert(end)
        } else if !atom[2].isEmpty {
            bareURLEnds.insert(end)
        }
        cursor = end
    }
    appendWords(from: cursor, to: text.length)

    let punctuation = ProsePunctuation(text: text, opaque: opaque, repair: repair)
    var tokens: [String] = []
    var previous: NSRange?
    for range in ranges {
        let word = text.substring(with: range)
        if let previous, let spacing = punctuation.spacing(
            after: previous, before: range,
            previousEndsInCode: codeEnds.contains(NSMaxRange(previous)),
            previousEndsInBareURL: bareURLEnds.contains(NSMaxRange(previous)),
            nextCodeEnd: codeStarts[range.location]
        ) {
            let end = NSMaxRange(previous)
            let gap = text.substring(with: NSRange(location: end, length: range.location - end))
            tokens[tokens.count - 1] += spacing.separator(for: gap) + word
        } else {
            tokens.append(word)
        }
        previous = range
    }
    return tokens
}

/// Fit whole token groups greedily into the available width.
///
/// - Parameters:
///   - tokens: Inline tokens in source order.
///   - width: Available columns, or zero to unwrap.
///   - column: Zero-based starting column for tab expansion.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: Wrapped lines. An oversized group occupies a line of its own.
private func wrapTokens(_ tokens: [String], width: Int, column: Int, utf16Width: Bool) -> [String] {
    if width == 0 {
        return [tokens.joined(separator: " ")]
    }

    var lines: [String] = []
    var current: [String] = []
    var currentLength = 0

    for token in keepMarkdownMarkersWithProse(tokens, column: column) {
        let tokenStart = column + currentLength + (current.isEmpty ? 0 : 1)
        let nextLength = endColumn(token, from: tokenStart, utf16Width: utf16Width) - column
        if !current.isEmpty, nextLength > width {
            let line = current.joined(separator: " ")
            // Opening punctuation in prose can become a block if it stands alone.
            if !lines.isEmpty || !startsWrappedBlock(line, column: column) {
                lines.append(line)
                current = [token]
                currentLength = endColumn(token, from: column, utf16Width: utf16Width) - column
                continue
            }
        }
        current.append(token)
        currentLength = nextLength
    }

    if !current.isEmpty {
        lines.append(current.joined(separator: " "))
    }
    return lines.isEmpty ? [""] : lines
}

/// Attach potential Markdown block markers to preceding prose.
///
/// - Parameters:
///   - tokens: Inline tokens in source order.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: Token groups that keep wrapping from introducing new blocks.
private func keepMarkdownMarkersWithProse(_ tokens: [String], column: Int) -> [String] {
    guard !tokens.isEmpty else { return [] }
    var groups: [String] = []
    var start = 0

    for index in 1...tokens.count {
        if index < tokens.count, couldStartWrappedBlock(tokens, at: index, column: column) {
            continue
        }
        groups.append(tokens[start..<index].joined(separator: " "))
        start = index
    }
    return groups
}

/// Look ahead for block markers, including spaced thematic breaks.
///
/// - Parameters:
///   - tokens: Inline tokens in source order.
///   - index: Index of the proposed first token.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: Whether breaking before this token could change the document structure.
private func couldStartWrappedBlock(_ tokens: [String], at index: Int, column: Int) -> Bool {
    let token = tokens[index]
    guard let initial = token.first,
          initial.isNumber || "-+*#>[`~<=_|:".contains(initial) else {
        return false
    }
    let next = index + 1 < tokens.count ? tokens[index + 1] : ""
    let pair = token + " " + next
    // Look ahead for list content and for spaced thematic breaks like "_ _ _".
    return startsWrappedBlock(token, column: column)
        || startsWrappedBlock(pair, column: column)
        || (index + 2 < tokens.count && thematicBreak.matches(pair + " " + tokens[index + 2]))
}

/// Check a proposed line break for accidental Markdown syntax.
///
/// - Parameters:
///   - line: Candidate output line.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: Whether the line resembles a block opener, underline, or table delimiter.
private func startsWrappedBlock(_ line: String, column: Int) -> Bool {
    startsNewBlock(line, column: column)
        || setextH1.matches(line)
        || setextH2.matches(line)
        || tableDelimiter.matches(line)
        || htmlDeclarationStart.matches(line)
}

/// Format body prose between Git comments and before any final trailers.
///
/// - Parameters:
///   - lines: Commit message lines after the subject.
///   - width: Available columns, or zero to unwrap.
///   - indent: How to indent list markers and continuation lines.
///   - repair: Remove extra spaces inside matched delimiters around inline code.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: Body lines with comments and trailers preserved.
private func processCommitMessageBody(_ lines: [String], width: Int, indent: RewrapMarkdown.IndentStyle, repair: Bool, utf16Width: Bool) -> [String] {
    let trailerStart = commitTrailerBlockStart(in: lines)
    let bodyEnd = trailerStart ?? lines.count
    var output: [String] = []
    var pending: [String] = []

    /// Append the formatted pending lines to the output and clear the buffer.
    func flushPending() {
        guard !pending.isEmpty else {
            return
        }
        output.append(contentsOf: processBlock(pending, width: width, indent: indent, repair: repair, utf16Width: utf16Width))
        pending.removeAll()
    }

    for line in lines[..<bodyEnd] {
        if commitComment.matches(line) {
            flushPending()
            output.append(line)
        } else {
            pending.append(line)
        }
    }
    flushPending()

    if let trailerStart {
        output.append(contentsOf: lines[trailerStart...])
    }
    return output
}

/// Find a final Git trailer block before trailing comments and blank lines.
///
/// - Parameter lines: Source lines without terminators.
/// - Returns: The first trailer index, or `nil` if the final block contains ordinary prose or
///   no trailers.
private func commitTrailerBlockStart(in lines: [String]) -> Int? {
    guard !lines.isEmpty else {
        return nil
    }

    var end = lines.count - 1
    while end >= 0, blank.matches(lines[end]) || commitComment.matches(lines[end]) {
        end -= 1
    }
    guard end >= 0 else {
        return nil
    }

    var start = end
    while start > 0,
          !blank.matches(lines[start - 1]),
          !commitComment.matches(lines[start - 1]) {
        start -= 1
    }

    var foundTrailer = false
    for line in lines[start...end] {
        if commitTrailer.matches(line) {
            foundTrailer = true
        } else if line.first == " " || line.first == "\t" {
            guard foundTrailer else {
                return nil
            }
        } else {
            return nil
        }
    }
    return foundTrailer ? start : nil
}

/// Reserve columns for a container prefix.
///
/// - Parameters:
///   - width: Available columns, or zero to unwrap.
///   - prefixLength: Width of the rendered prefix in columns.
/// - Returns: Zero in unwrap mode, otherwise at least one column for content.
private func nestedWidth(_ width: Int, removing prefixLength: Int) -> Int {
    width == 0 ? 0 : max(1, width - prefixLength)
}

private let paragraphBoundarySpaces: Set<Character> = ["\u{00A0}", "\u{2009}", "\u{202F}"]
private let paragraphWhitespace = CharacterSet.whitespacesAndNewlines.subtracting(
    CharacterSet(charactersIn: "\u{00A0}\u{2009}\u{202F}")
)

/// Join soft lines without doubling spaces at their boundaries.
///
/// - Parameter lines: Paragraph fragments with edge whitespace trimmed.
/// - Returns: The joined paragraph with a space added where needed.
private func joinParagraphLines(_ lines: [String]) -> String {
    var joined = ""
    for line in lines where !line.isEmpty {
        if let last = joined.last, let first = line.first,
           !paragraphBoundarySpaces.contains(last), !paragraphBoundarySpaces.contains(first) {
            joined += " "
        }
        joined += line
    }
    return joined
}

/// Reflow each paragraph segment between explicit hard breaks.
///
/// - Parameters:
///   - rawLines: Paragraph lines with original trailing whitespace.
///   - width: Available columns, or zero to unwrap.
///   - column: Zero-based starting column for tab expansion.
///   - repair: Remove extra spaces inside matched delimiters around inline code.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: Lines with hard breaks marked by a backslash or two spaces.
private func wrapParagraphText(_ rawLines: [String], width: Int, column: Int, repair: Bool, utf16Width: Bool) -> [String] {
    var segments: [(text: String, breakStyle: String?)] = []
    var buffer: [String] = []

    for line in rawLines {
        let stripped = line.trimmingCharacters(in: paragraphWhitespace)
        if let match = hardBreak.firstMatch(in: line), !stripped.isEmpty {
            let breakStyle = match[1] == "\\" ? "\\" : "  "
            let textPart = breakStyle == "\\"
                ? String(line.dropLast())
                : substring(line, toUTF16Offset: match.range.location)
            buffer.append(textPart.trimmingCharacters(in: paragraphWhitespace))
            segments.append((joinParagraphLines(buffer), breakStyle))
            buffer.removeAll()
        } else {
            buffer.append(stripped)
        }
    }

    if !buffer.isEmpty {
        segments.append((joinParagraphLines(buffer), nil))
    }

    var output: [String] = []
    for segment in segments {
        let tokens = tokenizeInline(segment.text, repair: repair)
        var wrapped = tokens.isEmpty ? [""] : wrapTokens(tokens, width: width, column: column, utf16Width: utf16Width)
        if let breakStyle = segment.breakStyle, !wrapped.isEmpty {
            wrapped[wrapped.count - 1] += breakStyle
        }
        output.append(contentsOf: wrapped)
    }
    return output
}

/// Test whether a line interrupts the current paragraph.
///
/// - Parameters:
///   - line: A source line without its terminator.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: Whether the line begins a new block.
private func startsNewBlock(_ line: String, column: Int) -> Bool {
    let syntax = blockSyntax(line, column: column)
    return isFenceStart(syntax)
        || atx.matches(syntax)
        || gfmAlertMarker.matches(syntax)
        || thematicBreak.matches(syntax)
        || isBlockquote(syntax)
        || listMarker.firstMatch(in: line) != nil
        || footnote.firstMatch(in: syntax) != nil
        || referenceDefinition.matches(syntax)
        || isHTMLBlockStart(syntax)
        || htmlCommentStart.matches(syntax)
        || leadingIndent(line, column: column) >= 4
}

/// Gather and recursively format a list item or footnote definition.
///
/// - Parameters:
///   - lines: Source lines without terminators.
///   - i: Index of the marker line in the parent.
///   - marker: Source prefix including indentation, marker, and padding.
///   - firstText: Content after the marker on the first line.
///   - width: Available columns, or zero to unwrap.
///   - context: Input and output columns and formatting options for this container.
///   - parentLazyLines: Indices of under-indented continuations in the parent.
///   - allowsLazyLines: Allow under-indented prose. False for footnotes.
///   - outputMarker: Builds a list prefix at an output column. Pass `nil` to reuse the
///     footnote marker.
///   - collect: Receives edits in source order. Pass `nil` to render immediately.
/// - Returns: Prefixed output lines and the first unconsumed index in the parent’s `lines`.
///   Collecting edits leaves the output array empty.
private func processListItem(
    _ lines: [String],
    start i: Int,
    marker: String,
    firstText: String,
    width: Int,
    context: IndentContext,
    parentLazyLines: Set<Int>,
    allowsLazyLines: Bool,
    outputMarker: ((Int) -> String)? = nil,
    collect: EditCollector? = nil
) -> BlockResult {
    let contentColumn = endColumn(marker, from: context.input) - context.input
    let firstPrefix = outputMarker?(context.output) ?? marker
    let outputWidth = endColumn(firstPrefix, from: context.output) - context.output
    var originalContinuation: (index: Int, prefix: String)?
    var item = [firstText]
    var lazyLines: Set<Int> = []
    var j = i + 1

    while j < lines.count {
        if blank.matches(lines[j]) {
            var k = j
            while k < lines.count, blank.matches(lines[k]) {
                k += 1
            }
            if k < lines.count, !parentLazyLines.contains(k), leadingIndent(lines[k], column: context.input) >= contentColumn {
                while j < k {
                    item.append("")
                    j += 1
                }
                continue
            }
            break
        }

        let indent = leadingIndent(lines[j], column: context.input)
        if !parentLazyLines.contains(j), indent >= contentColumn {
            let split = dropIndent(lines[j], column: context.input, width: contentColumn)
            if originalContinuation == nil,
               endColumn(split.prefix, from: context.input) == context.input + contentColumn {
                originalContinuation = (item.count, split.prefix)
            }
            item.append(split.text)
            j += 1
            continue
        }

        guard allowsLazyLines else { break }
        let text = String(lines[j].drop { $0 == " " || $0 == "\t" })
        if startsNewBlock(text, column: context.input)
            || (isTableRow(lines[j]) && j + 1 < lines.count
                && !parentLazyLines.contains(j + 1) && tableDelimiter.matches(lines[j + 1])) {
            break
        }
        lazyLines.insert(item.count)
        item.append(text)
        j += 1
    }

    var edits: [ProseEdit] = []
    let collectItem: EditCollector? = collect.map { _ in { edits.append($0) } }
    let itemColumn = context.input + contentColumn
    let task = outputMarker == nil ? nil : taskMarker.firstMatch(in: firstText)
    let parsed = processBlock(
        item, width: nestedWidth(width, removing: outputWidth),
        context: context.nested(input: contentColumn, output: outputWidth), lazyLines: lazyLines,
        taskIndent: task.map { endColumn($0[0], from: itemColumn) - itemColumn }, collect: collectItem
    )
    let parentNextIndex = i + parsed.nextIndex

    /// Reuse a compatible continuation prefix or build one at the new column.
    ///
    /// - Parameters:
    ///   - prefix: Rendered first-line prefix.
    ///   - width: Width of the prefix in columns.
    ///   - column: Zero-based starting column for tab expansion.
    /// - Returns: Whitespace aligning subsequent lines with the item content.
    func continuationPrefix(_ prefix: String, width: Int, column: Int) -> String {
        if context.style == .preserve, let original = originalContinuation,
           original.index < parsed.nextIndex,
           endColumn(original.prefix, from: column) == column + width {
            return original.prefix
        }
        let useTabs = allowsLazyLines && (context.style == .tabs || prefix.contains("\t"))
        return indentation(width: width, from: column, tabs: useTabs)
    }

    if let collect {
        // Direct prose shares an item selection. Descendant items have their own.
        let group = edits.first(where: \.direct)?.span.lowerBound
        for var edit in edits {
            if edit.direct {
                edit.group = group
            }
            let startsItem = edit.span.lowerBound == 0
            let coversItem = startsItem && edit.span.upperBound == parsed.nextIndex
            collect(edit.nested(at: i) { width, column in
                // Keep the content column stable when other parts of the item
                // remain in the source, including nested items and code.
                let preferred = outputMarker?(column) ?? marker
                let preferredWidth = endColumn(preferred, from: column) - column
                let prefix = coversItem || preferredWidth == contentColumn ? preferred : marker
                let prefixWidth = endColumn(prefix, from: column) - column
                let continuation = continuationPrefix(prefix, width: prefixWidth, column: column)
                let rendered = edit.render(nestedWidth(width, removing: prefixWidth), column + prefixWidth)
                return renderHanging(rendered, firstPrefix: startsItem ? prefix : continuation,
                                     restPrefix: continuation, keepEmptyMarker: startsItem && allowsLazyLines)
            })
        }
        return ([], parentNextIndex)
    }
    let restPrefix = continuationPrefix(firstPrefix, width: outputWidth, column: context.output)
    let rendered = renderHanging(
        parsed.rendered, firstPrefix: firstPrefix, restPrefix: restPrefix, keepEmptyMarker: allowsLazyLines
    )
    // Each gathered line corresponds to one source line, including the marker line.
    return (rendered, parentNextIndex)
}

/// Apply a hanging indent to rendered content.
///
/// - Parameters:
///   - contentLines: Rendered lines without container prefixes.
///   - firstPrefix: Marker and padding for the first line.
///   - restPrefix: Indentation for later lines.
///   - keepEmptyMarker: Retain the first prefix even when its line has no content.
/// - Returns: Prefixed lines with blank continuation lines left empty.
private func renderHanging(
    _ contentLines: [String], firstPrefix: String, restPrefix: String, keepEmptyMarker: Bool
) -> [String] {
    contentLines.enumerated().map { index, line in
        if line.isEmpty, index != 0 || !keepEmptyMarker {
            return ""
        }
        return (index == 0 ? firstPrefix : restPrefix) + line
    }
}

/// Measure a single line using four-column tab stops.
///
/// - Parameters:
///   - text: Text to measure.
///   - start: Zero-based starting column.
///   - utf16Width: Count UTF-16 code units instead of Swift characters.
/// - Returns: The absolute column immediately after the text.
private func endColumn<S: StringProtocol>(_ text: S, from start: Int, utf16Width: Bool = false) -> Int {
    text.reduce(start) { column, character in
        if character == "\t" { return column + 4 - column % 4 }
        return column + (utf16Width ? character.utf16.count : 1)
    }
}

/// Measure leading spaces and tabs.
///
/// - Parameters:
///   - line: A source line without its terminator.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: Indentation in columns relative to the starting column.
private func leadingIndent(_ line: String, column: Int) -> Int {
    endColumn(line.prefix { $0 == " " || $0 == "\t" }, from: column) - column
}

// Expand leading tabs for structural tests, keeping the source for rendering.
/// Expand leading tabs for Markdown block recognition.
///
/// - Parameters:
///   - line: A source line without its terminator.
///   - column: Zero-based starting column for tab expansion.
/// - Returns: The line with leading indentation expressed in spaces.
private func blockSyntax(_ line: String, column: Int) -> String {
    let prefix = line.prefix { $0 == " " || $0 == "\t" }
    guard prefix.contains("\t") else { return line }
    return String(repeating: " ", count: endColumn(prefix, from: column) - column)
        + line.dropFirst(prefix.count)
}

/// Remove up to the requested number of indentation columns.
///
/// - Parameters:
///   - line: A source line without its terminator.
///   - column: Zero-based starting column for tab expansion.
///   - width: Columns to remove.
/// - Returns: The original prefix consumed and the remaining text. If a tab crosses the
///   boundary, the remainder begins with spaces for the excess columns.
private func dropIndent(_ line: String, column: Int, width: Int) -> (prefix: String, text: String) {
    let target = column + width
    var end = column
    var index = line.startIndex
    while end < target, index < line.endIndex {
        let character = line[index]
        guard character == " " || character == "\t" else { break }
        end += character == "\t" ? 4 - end % 4 : 1
        line.formIndex(after: &index)
    }
    let remainder = String(repeating: " ", count: max(0, end - target))
    return (String(line[..<index]), remainder + line[index...])
}

/// Build whitespace to reach a target column.
///
/// - Parameters:
///   - width: Columns to add.
///   - start: Zero-based starting column.
///   - tabs: Use whole tab stops where possible, then fill with spaces.
/// - Returns: A prefix advancing exactly the requested width.
private func indentation(width: Int, from start: Int, tabs: Bool) -> String {
    let target = start + width
    var column = start
    var prefix = ""
    while tabs, column + 4 - column % 4 <= target {
        prefix += "\t"
        column += 4 - column % 4
    }
    return prefix + String(repeating: " ", count: target - column)
}

// Recreate only the portion the Markdown parser strips from a code line.
/// Preserve the structural indentation of code when tab stops shift.
///
/// - Parameters:
///   - line: A source line without its terminator.
///   - width: Maximum columns Markdown removes from the code line.
///   - context: Input and output columns and formatting options for this container.
/// - Returns: The line with affected structural indentation expanded to spaces.
private func rebaseCodeIndent(_ line: String, width: Int, context: IndentContext) -> String {
    guard context.tabStopsShift, width > 0 else { return line }
    let removed = min(width, leadingIndent(line, column: context.input))
    return String(repeating: " ", count: removed)
        + dropIndent(line, column: context.input, width: removed).text
}

/// Recreate a list prefix at its output column.
///
/// - Parameters:
///   - leading: Source whitespace before the marker.
///   - marker: Bullet or ordered marker, including punctuation.
///   - padding: Whitespace separating the marker from its content.
///   - tabPadding: Allow a single tab after the marker in tabs mode.
///   - context: Input and output columns and formatting options for this container.
/// - Returns: The indentation, marker, and padding before the item text.
private func renderListMarker(
    leading: String, marker: String, padding: String, tabPadding: Bool, context: IndentContext
) -> String {
    let width = endColumn(leading, from: context.input) - context.input
    let leadingPrefix: String
    if context.style == .preserve, endColumn(leading, from: context.output) == context.output + width {
        leadingPrefix = leading
    } else {
        leadingPrefix = indentation(width: width, from: context.output, tabs: context.style == .tabs)
    }
    let inputEnd = context.input + width + marker.count
    let outputEnd = context.output + width + marker.count
    let paddingWidth = endColumn(padding, from: inputEnd) - inputEnd
    let outputPadding: String
    switch context.style {
    case .preserve where endColumn(padding, from: outputEnd) == outputEnd + paddingWidth:
        outputPadding = padding
    case .tabs where tabPadding:
        outputPadding = "\t"
    default:
        outputPadding = String(repeating: " ", count: paddingWidth)
    }
    return leadingPrefix + marker + outputPadding
}

/// Check for a blockquote marker.
///
/// - Parameter line: A source line without its terminator.
/// - Returns: Whether the line begins with a blockquote marker.
private func isBlockquote(_ line: String) -> Bool {
    blockquote.firstMatch(in: line) != nil
}

/// Check for a code fence.
///
/// - Parameter line: A source line without its terminator.
/// - Returns: Whether the line begins with a code fence.
private func isFenceStart(_ line: String) -> Bool {
    fence.firstMatch(in: line) != nil
}

/// Identify a potential Markdown table row.
///
/// - Parameter line: A source line without its terminator.
/// - Returns: Whether the line is nonblank and contains a pipe. The caller checks the
///   delimiter row.
private func isTableRow(_ line: String) -> Bool {
    line.contains("|") && !blank.matches(line)
}

/// Check for an HTML block opener.
///
/// - Parameter line: A source line without its terminator.
/// - Returns: Whether the line begins with an HTML block opener.
private func isHTMLBlockStart(_ line: String) -> Bool {
    htmlBlockStart.firstMatch(in: line) != nil
}

/// Trim trailing spaces and tabs.
///
/// - Parameter text: A single line.
/// - Returns: The remaining text, including any leading indentation.
private func trimRight(_ text: String) -> String {
    String(text.reversed().drop { $0 == " " || $0 == "\t" }.reversed())
}

/// Extract a substring using Foundation offsets.
///
/// - Parameters:
///   - text: The source string.
///   - range: A valid UTF-16 range in the source.
/// - Returns: The text covered by the range.
private func substring(_ text: String, utf16Range range: NSRange) -> String {
    let start = String.Index(utf16Offset: range.location, in: text)
    let end = String.Index(utf16Offset: range.location + range.length, in: text)
    return String(text[start..<end])
}

/// Extract a suffix using a UTF-16 boundary.
///
/// - Parameters:
///   - text: The source string.
///   - offset: Nonnegative UTF-16 offset, capped at the length of the string.
/// - Returns: The suffix starting at the boundary.
private func substring(_ text: String, fromUTF16Offset offset: Int) -> String {
    let start = String.Index(utf16Offset: min(offset, text.utf16.count), in: text)
    return String(text[start...])
}

/// Extract a prefix using a UTF-16 boundary.
///
/// - Parameters:
///   - text: The source string.
///   - offset: Nonnegative UTF-16 offset, capped at the length of the string.
/// - Returns: The prefix ending just before the boundary.
private func substring(_ text: String, toUTF16Offset offset: Int) -> String {
    let end = String.Index(utf16Offset: min(offset, text.utf16.count), in: text)
    return String(text[..<end])
}

/// A compiled parser pattern whose matches retain their source text.
private final class RegexPattern {
    private let expression: NSRegularExpression

    /// Compile a built-in regular expression. An invalid pattern fails a precondition.
    ///
    /// - Parameter pattern: Foundation regular expression syntax.
    init(_ pattern: String) {
        do {
            expression = try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("Invalid regex pattern: \(pattern)")
        }
    }

    /// Test for a match anywhere in the string.
    ///
    /// - Parameter text: The string to search.
    /// - Returns: Whether the pattern matches at least once.
    func matches(_ text: String) -> Bool {
        firstMatch(in: text) != nil
    }

    /// Find the first occurrence of this pattern.
    ///
    /// - Parameter text: The string to search.
    /// - Returns: The first match, or `nil` if there is none.
    func firstMatch(in text: String) -> RegexMatch? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = expression.firstMatch(in: text, range: range) else {
            return nil
        }
        return RegexMatch(text: text, match: match)
    }

    /// Find every nonoverlapping occurrence of this pattern.
    ///
    /// - Parameter text: The string to search.
    /// - Returns: Matches in source order.
    func matches(in text: String) -> [RegexMatch] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.matches(in: text, range: range).map { RegexMatch(text: text, match: $0) }
    }
}

/// A Foundation match paired with the source used to resolve capture ranges.
private struct RegexMatch {
    let text: String
    let match: NSTextCheckingResult

    /// UTF-16 range of the complete match.
    var range: NSRange {
        match.range
    }

    /// Read a capture by number.
    ///
    /// - Parameter group: Capture number, or zero for the entire match.
    /// - Returns: The captured text, or an empty string for an unmatched optional group.
    subscript(_ group: Int) -> String {
        let range = match.range(at: group)
        guard range.location != NSNotFound else {
            return ""
        }
        return substring(text, utf16Range: range)
    }

    /// Locate the boundary following a capture.
    ///
    /// - Parameter group: Capture number, or zero for the entire match.
    /// - Returns: The exclusive UTF-16 end offset, or zero for an unmatched optional group.
    func rangeEnd(_ group: Int) -> Int {
        let range = match.range(at: group)
        guard range.location != NSNotFound else {
            return 0
        }
        return range.location + range.length
    }
}
