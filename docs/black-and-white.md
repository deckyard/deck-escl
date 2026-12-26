<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Black and white

A `BlackAndWhite1` job without a `binaryRendering` gets the scanner's default.
Where that is `Halftone` (the Epson ES-C380W and ET-2850), grey is drawn as a
dot pattern, which suits photos. With `Threshold`, each pixel is black or white
by a limit, which suits text:

```jennifer
$st.colorMode = "BlackAndWhite1";
$st.binaryRendering = "Threshold";
```

The limit itself is the `Threshold` adjustment, where the scanner offers it.

## Garbled pages

The Epson ES-C380W sends the 8 pixels of every byte of a `BlackAndWhite1` page
in reverse order, with either rendering: letters come out smeared and doubled,
while grey and colour pages are fine. `Options.reverseBitOrder` repairs that,
without loss, in `scanToPdf`:

```jennifer
$o.reverseBitOrder = true;
def s as escl.Scanner init escl.scannerWith("https://192.168.1.40", $o);
$st.colorMode = "BlackAndWhite1";
$st.binaryRendering = "Threshold";
scanpdf.scanToPdf($s, $st, "/srv/scans/letter.pdf");
```

- Such a job is scanned as the scanner's own PDF, whatever `format` says; its
  pages are decoded, put in order and bound as 1-bit PNG images, 1.4 to 2.1
  times the size of the scanner's. An A4 page takes about half a second at
  200 dpi, 1.5 at 600.
- If a PDF cannot be repaired, the error says why and the scanner's PDFs are
  kept beside the target.
- Only the PDFs scanners write are read: one 1-bit CCITT Group 4 image to a
  page, a multiple of 8 pixels wide, no rotation, encryption or object streams.
- Set it only for a scanner with this fault: on any other it garbles the page.
  Nothing detects it, so that a firmware that fixes it is not garbled again.

`scan`, `scanEach` and `scanToFiles` give the scanner's page as it is.
`repair.repairPdf(data)` repairs one, without loading `pdf.j`:

```jennifer
import "@deckyard/escl/repair.j" as repair;

$st.format = "application/pdf";
for (def p in escl.scan($s, $st)) {
    def pages as list of escl.Page init repair.repairPdf($p.data);   # image/png
}
```

Without the repair, scan `Grayscale8` there and use `images.threshold`.
