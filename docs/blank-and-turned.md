# Blank and turned pages

## Turning pages

A scanner sends a page the way it was fed, and eSCL has no setting to turn it.
`scanpdf` turns pages in the PDF instead: the image goes in unchanged, so a
JPEG loses nothing.

| Setting | Turns |
|---|---|
| `rotate` | every page, degrees clockwise: 0, 90, 180 or 270 |
| `rotateBack` | the back sides of a duplex job, on top of `rotate` |

```jennifer
$st.source = escl.FEEDER;
$st.duplex = true;
$st.rotateBack = 180;      # sheets that flip on the short edge
scanpdf.scanToPdf($s, $st, "/srv/scans/calendar.pdf");
```

`scan`, `scanEach` and `nextPage` set `Page.rotate` and leave the data as it
came; `scanpdf.build` applies it, so a program can set it per page too. A loop
of your own must count each page with `countPage`, or every page is taken for
a front. `scanToFiles` refuses both settings: turning a JPEG file would
compress it again. `rotateBack` is refused with `blankPageRemoval`, which
leaves no way to tell which pages are back sides.

## Blank pages

A duplex scan of one-sided sheets gives a blank page per sheet. Some scanners
deal with them, and most that do only mark them:

| `Capabilities` | Setting | Effect |
|---|---|---|
| `blankPageRemoval` | `$st.blankPageRemoval = true` | the scanner drops blank pages; the pages that come are counted as usual, and a job of blank pages only is an error (no pages) |
| `blankPageDetection` | `$st.blankPageDetection = true` | every page comes; `imageInfo` tells after each one whether it is blank |

`blankReported` is false when the scanner did not say, although asked:

```jennifer
$st.blankPageDetection = $caps.blankPageDetection;
def job as escl.Job init escl.start($s, $caps, $st);
while (true) {
    def p as escl.Page init escl.nextPage($job);
    if ($p.done) {
        break;
    }
    $job = escl.countPage($job, $p);
    if ($caps.blankPageDetection and escl.imageInfo($job).blank) {
        continue;
    }
    # use $p
}
escl.finish($job);
```

For the other scanners, `ink.coverage` measures how much of a JPEG or PNG page
is dark. What counts as blank is up to the program: try it on your own paper,
as a page with a single short line is close to an empty one.

```jennifer
import "@deckyard/escl/ink.j" as ink;

# leave out 5 % at each edge; darker than 128 is ink
if (ink.coverage($p, 0.05, 128) < 0.001) {
    io.printf("blank\n");
}
```

Remove pages only from a copy, or show which ones went: a scan that dropped a
faint page cannot be repeated once the paper is gone.
