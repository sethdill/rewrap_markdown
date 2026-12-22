# BBEdit Hard Wrap dialog

The **Text → Hard Wrap…** menu attachment runs a standalone AppKit helper
at `Rewrap Markdown/Hard Wrap Dialog/HardWrapDialog` in BBEdit’s support
folder. The window and Auto Layout constraints are defined in `main.swift`.

With the macOS Command Line Tools and Swift 5.8.1 or newer, run
`make install-hard-wrap` to install the executable and menu actions.
Use `make install-all` to include the text filter. Running `make install`
alone installs the CLI and text filter without the dialog.

Source installs build the helper for the current architecture. The macOS
installer builds it for both Intel and Apple silicon.

## Preview the dialog

From the repository root on macOS, run

```sh
make hard-wrap-dialog
.build/bbedit-hard-wrap/HardWrapDialog 70 0 1000 0 0 preserve 'rewrap-markdown 0.5'
```

The arguments after the initial, minimum, and maximum widths are the
Unwrap state, Repair state, indentation style, and formatter version. Pass
`0` or `1` for the two checkboxes. The indentation styles are `preserve`,
`spaces`, and `tabs`.
