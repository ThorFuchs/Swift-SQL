# SourceKit-LSP diagnostics witness

Run with Swift 6.4.2 and its matching `sourcekit-lsp` on PATH:

```sh
python3 -B Tools/ide_diagnostics.py --output .qualification/ide-diagnostics/receipt.json
```

The tool builds a separate strict optimized consumer, then uses the actual
language server via JSON-RPC to inspect a valid dynamic builder. Each existing
invalid role and missing-field fixture opens first in its own document URI;
the tool restores valid source in that document after observing its error. It
records exact diagnostic messages and source hashes.
Generated sources, build products, and server logs remain under the output
directory. Use a fresh output directory; an existing consumer or build is
refused without deletion. Server and request timeouts terminate their process
groups.

This is one local scripted LSP witness, not an IDE user-interface or Apple
platform qualification. The tested server omitted document versions from its
diagnostic notifications; the receipt records this correlation limitation.
