# Shared vectors

`golden.txt` is the transcript printed by both the `rustc` binary and the
proved Rattle binary. Each `CASE` is a deterministic input:

| Case | What it checks |
|---|---|
| `metaint-8192` | `icy-metaint` accepts spaces, tabs, and ASCII digits |
| `metaint-plus` | a signed value such as `+16` is not a step |
| `pass-through` | step 0 copies the body as audio |
| `step-4-title` | audio and one `StreamTitle` block; 1-byte feeding matches |
| `empty-block` | a zero length byte emits no metadata |
| `max-block` | length byte 255 yields a 4080-byte block |
| `in-body-icy` | `ICY 200 OK` headers are stripped; remainder is `XYZ` |
| `in-body-header-only` | the blank line completes the header even without trailing audio |
| `in-body-audio` | a body that is not a header is passed through |

The cases follow the Swift tests in `ICYParsingTests` and the `icy-stream` /
`icy-headers` fuzz properties. Framing is bytes. Swift title parsing after
`ICYText.decode` uses UTF-16 `String` indices and is not in this transcript.
