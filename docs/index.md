# @deckyard/escl

A client for eSCL, the driverless scan protocol behind AirScan™ (AirPrint™
scanning) and Mopria™ Scan. Most network scanners and multifunction printers
made in the last decade speak it: XML documents and image data over HTTP or
HTTPS, no driver. The deck reads what a scanner can do, checks your settings
against it, runs the job and hands back the pages, or writes them to files.

## Conventions

Snippets assume this import:

```jennifer
import "@deckyard/escl/" as escl;
```

The deck needs the `net` capability, so it runs on the default `jennifer`
binary, not `jennifer-tiny`.

Lengths are in the protocol's unit, 1/300 inch: A4 is 2480 x 3508, US Letter
2550 x 3300. `escl.fromMm(210.0)` converts.

## Guides

| Page | What it covers |
|---|---|
| [Finding the scanner](discovery.md) | mDNS discovery, and addressing a scanner directly |
| [Scanning](scanning.md) | whole jobs, PDFs, page by page, settings, busy scanners, logins and HTTPS |
| [Blank and turned pages](blank-and-turned.md) | turning pages in the PDF, blank pages marked, dropped or measured |
| [Black and white](black-and-white.md) | threshold or halftone, and repairing the garbled pages of the Epson ES-C380W |
| [Devices](devices.md) | tested devices and their quirks, centred paper in a feeder |
| [Errors](errors.md) | `EsclError`, the generic kinds, and how text from a scanner is made safe |

## Trademarks

AirPrint™ is a trademark of Apple Inc. Mopria™ is a trademark of Mopria
Alliance, Inc. HP™, LaserJet™ and ScanJet™ are trademarks of HP Inc. Epson™ is a
trademark of Seiko Epson Corporation. Brother™ is a trademark of Brother
Industries, Ltd. Xerox™ is a trademark of Xerox Corporation. Other product and company names may be
trademarks of their respective owners. They are used only to identify the
protocols and devices this deck works with; the test fixtures shaped like
named devices are the deck's own data. This deck is an independent project,
not affiliated with, sponsored or endorsed by any of them.
