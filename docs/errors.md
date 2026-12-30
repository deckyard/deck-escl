# Errors

Every error the deck raises itself (kind `"escl"` or `"limit"`) has a
message that starts with `escl: `. Most are an `escl.EsclError` of kind
`"escl"`: a setting the scanner does not offer (named, with what it does offer), an empty feeder, a refused
or aborted job (with the scanner's reasons, e.g. a paper jam), a malformed
reply. Its `status` is the HTTP status of a refused
request (0 otherwise) and `retryAfterMs` the scanner's `Retry-After` (-1 when
it gave none), so a busy scanner (503) says how long to wait. A reached cap is
`Error{kind: "limit"}`: an oversized reply or document, a job past its page
or byte limit, an image with too many PNG chunks or JPEG segments, a scanner's PDF with too
many objects or page tree nodes. A read
that stalls past `Options.timeoutMs`, or a request past
`Options.deadlineMs`, is kind `"timeout"`; a connection the scanner closes
mid-reply `"closed"`; a cancelled task `"cancelled"` (its job on the
scanner is cancelled in the background). A scanner
the deck cannot reach, or one that resets or drops the connection, is the
`net.NetError` (kind `"net"`) that `net` threw: `reason` says `refused`,
`reset`, `unreachable`, `dns` or `tls`, and `sent` / `replied` what had got
through; anything the deck adds (a cancel that failed too, the pages written
or kept) is appended to its message, its fields stay as they were. What your
own `scanEach` handler throws reaches you as it is; if cancelling the job
then fails too, that is added to the message of an `Error`, an `EsclError` or
a `net.NetError`.

## Text from a scanner

Text the deck returns from a scanner (`makeAndModel`, `state`, job reasons,
a page's `contentType`, discovered names, ...) has every control character
replaced by `?`, so printing it cannot drive a terminal, and every
bidirectional-text control and invisible format character too (zero-width
spaces, line separators, the byte order mark), so a name cannot display
reversed or hide text; text quoted in an error is cut to 80 characters. A
text element over 1024 characters, a document over 1 MiB or 10,000
elements (refused before it is parsed), or a page whose `Content-Type` is
not a plain `type/subtype`, is an error.

```jennifer
try {
    escl.scan($s, $st);
} catch (e) {
    io.printf("%s\n", $e.message);
}
```
