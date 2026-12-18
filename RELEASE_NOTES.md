# Rewrap Markdown 0.5

Rewrap Markdown 0.5 adds a native Hard Wrap dialog in BBEdit, direct file input and output in both command-line versions, and automatic protection for YAML front matter.

## A new Hard Wrap dialog in BBEdit

Choose **Text → Hard Wrap…** in a Markdown document to set the wrap width, unwrap paragraphs and list items, enable inline-code spacing repair, or choose how to indent lists. The footer shows which version of Rewrap Markdown BBEdit is using.

![BBEdit’s native Rewrap Markdown dialog with the v0.5 footer](https://raw.githubusercontent.com/sethdill/rewrap_markdown/v0.5/docs/images/bbedit-hard-wrap-v0.5.png)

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

YAML front matter is a block of metadata at the start of a Markdown file, often used to set the title, description, or tags. It usually begins and ends with a line containing only `---`.

Both CLIs preserve leading YAML front matter byte for byte when wrapping, unwrapping, or formatting a line range. Both `---` and `...` are recognized as closing delimiters. If the closing delimiter is missing, the document is left unchanged.
