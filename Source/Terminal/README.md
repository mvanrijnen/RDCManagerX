# Terminal tab assets

Embedded in the exe through `Source\Terminal.rc`. Nothing here is downloaded at run time.

| File | Source | Licence |
|---|---|---|
| `xterm.js`, `xterm.css` | npm `@xterm/xterm` 6.0.0 (`lib/xterm.js`, `css/xterm.css`) | MIT, `LICENSE-xterm.txt` |
| `addon-fit.js` | npm `@xterm/addon-fit` 0.11.0 (`lib/addon-fit.js`) | MIT (same authors) |
| `WebView2Loader.dll` | NuGet `Microsoft.Web.WebView2` 1.0.4370.26, `runtimes/win-x64/native/` (Authenticode: Microsoft Corporation) | `LICENSE-WebView2.txt` |
| `terminal.html` | own: the page that hosts xterm.js and talks to RDCManagerX | MIT (this repository) |

Changes to the upstream files: the last line `//# sourceMappingURL=...` is removed from `xterm.js` and `addon-fit.js` (the page has no network access; the map files are not shipped). Nothing else.

SHA-256 of the files as committed:

```
98d0973151aff2991d335b1adbbdac2e14da26341abe329d677d4c0034402bdf  xterm.js
854a7c0fb70e8b1a083c16797ab827299fb18744f5ad34f227b48337e33293c6  xterm.css
4df3789fa7bff5d545ba38462a8cd2f7460ba971021bce3f81c2870f937a201e  addon-fit.js
37996d81f0f3a13e93549f74f722fce25d70b00e93e4a470c34b75d7231bfd1d  WebView2Loader.dll
```

## Updating

1. Get the packages into an empty folder: `npm pack @xterm/xterm@<version>` and `npm pack @xterm/addon-fit@<version>`; the loader from `https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/<version>/microsoft.web.webview2.<version>.nupkg` (a zip).
2. Check the loader's signature (`Get-AuthenticodeSignature`: Valid, Microsoft Corporation).
3. Copy the files here, remove the `sourceMappingURL` line from the two scripts, and check that no file contains `</script` or `</style` (the page inlines them with a plain text replacement, `RdcTerminalPageHtml`).
4. Put the loader's SHA-256 in `cWebView2LoaderSha256` (`Source\RdcmX.WebView2.pas`); a wrong value means the terminal reports that WebView2 is not available.
5. Update the versions and hashes in this file, rebuild, and open a local shell to test.

The files are marked `-text` in `.gitattributes`, so a Windows checkout keeps them byte for byte (no line-ending conversion).
