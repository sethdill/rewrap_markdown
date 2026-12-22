# Rewrap Markdown 0.5.2 — Install without Xcode

You can now build the CLI and both BBEdit integrations with Apple’s standalone Command Line Tools and Swift 5.8.1 or newer. If your Mac blocks unsigned installers, download the source for this release, open its folder in Terminal, and run `make install-all`.

**Already ran `make install`?** Run `make install-hard-wrap` to add the dialog. Open a Markdown document in BBEdit and choose **Text → Hard Wrap…**. The footer should show **v0.5.2**. The plain `make install` command still installs the CLI and text filter and now explains how to add the dialog.

The dialog builds for your Mac’s processor and no longer needs Xcode’s Interface Builder. The packaged installer remains universal for Intel and Apple silicon. Your saved settings and formatting behavior are unchanged.

## Changes in 0.5.1

Wrapping and unwrapping now recognize task list continuations aligned with the text after a checkbox. This fixes [issue #9](https://github.com/sethdill/rewrap_markdown/issues/9) in both the Swift and Python formatters, including BBEdit’s Unwrap command.

## Changes in 0.5

Rewrap Markdown 0.5 adds a native Hard Wrap dialog in BBEdit, direct file input and output in both command-line versions, and automatic protection for YAML front matter.

## A new Hard Wrap dialog in BBEdit

Choose **Text → Hard Wrap…** in a Markdown document to set the wrap width, unwrap paragraphs and list items, enable inline-code spacing repair, or choose how to indent lists. The footer shows which version of Rewrap Markdown BBEdit is using.

<img src="https://raw.githubusercontent.com/sethdill/rewrap_markdown/v0.5/docs/images/bbedit-hard-wrap-v0.5.png" alt="BBEdit’s native Rewrap Markdown dialog with the v0.5 footer" width="376">

**Text → Hard Wrap** reuses your last applied settings. Hold Shift to use BBEdit’s built-in command. The macOS installer and `make install-hard-wrap` both install the dialog with the menu attachment.

## Rewrap files directly from the command line

Both the Swift and Python versions accept a file path. The result goes to stdout by default. Use `--output` to save a separate copy or `--in-place` to update the original.

```sh
rewrap-markdown 72 notes.md
rewrap-markdown 72 notes.md --output wrapped.md
rewrap-markdown 72 --lines 20:35 --in-place notes.md
```

Both file-writing options finish writing to a temporary file before replacing the destination. Unknown options now report an error before the formatter reads stdin.

## YAML front matter stays intact

Both CLIs (Python and Swift) preserve leading YAML front matter byte for byte when wrapping, unwrapping, or formatting a line range. The block starts with `---` on the first line and ends with `---` or `...` on its own line. If the closing delimiter is missing, the formatter leaves the whole document alone.

YAML front matter is a metadata block placed at the very top of a Markdown file. Many parsers and publishing tools strip it out before rendering the document body, turning structured key-value data into properties the system can read. YAML uses indentation and line breaks to express structure, so rewrapping it as prose can change its meaning or make it invalid.

### How a Front Matter Block is Used

**tl;dr** it's metadata about the file that shouldn't appear in the rendered document.

- **Static site generators & CMSs:** used for titles, slugs, publish dates, authors, layouts, SEO descriptions, and draft/status flags.
- **Personal knowledge bases** (like in Obsidian or Logseq): Note properties, aliases, statuses, review dates, and queryable tags.
- **Documentation & AI pipelines:** Version numbers, component names, audience scopes, or chunking metadata for search/RAG indexing. Some AI-specific files are required to have a front matter block. You'll often find it in a `SKILL.md` file.
- **Slide & report tools** (such as Marp, Quarto, Pandoc): Slide themes, bibliography paths, margins, and export formats.
