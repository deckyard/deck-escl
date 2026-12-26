<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Devices

## Tested devices

Scanned with on the real device, December 2026:

| Device | Input | Address | Resolutions | Modes | Formats |
| --- | --- | --- | --- | --- | --- |
| Epson™ ES-C380W (eSCL 2.9) | feeder, duplex | `https` only | 100 to 600 dpi | colour, grey, 1-bit | JPEG, PDF |
| Epson™ ET-2856, reports `ET-2850 Series` (eSCL 2.63) | flatbed, 2550 x 3510 | `https` | 100 to 1200 dpi | colour, grey, 1-bit | JPEG, PDF |
| HP™ LaserJet™ MFP M28w (eSCL 2.63) | flatbed, 2550 x 3508 | `http` only | 200 to 600 dpi | colour, grey | JPEG, PDF |

- **ES-C380W:** plain `http` answers 404 for every eSCL path. 1-bit pages
  come with their bits reversed ([Black and white](black-and-white.md)), and
  1-bit as JPEG is refused with a 409: set `format` to `application/pdf`.
  The feeder centres the paper (below).
- **MFP M28w:** its `https` offers only TLS 1.2 with RSA key exchange, which
  Jennifer does not: the connection ends with `tls: handshake failure`. Over
  `http`, anyone on the network can read the pages.
- Both Epson certificates are self-signed ([HTTPS](scanning.md#https)).

Reports from other devices are welcome; `examples/info.j` prints what one
offers.

## Centred paper

A feeder may centre the paper: the ES-C380W reports `Justification` `Center`.
`x` counts from the left edge of the whole scan area, so a narrower page needs
an offset of half the difference, or it comes out shifted (3 mm for A4).
`escl.centre` sets it:

```jennifer
def caps as escl.Capabilities init escl.capabilities($s);
$st.source = escl.FEEDER;
$st.width = escl.fromMm(210.0);
$st.height = escl.fromMm(297.0);
$st = escl.centre($caps, $st);    # x = (2550 - 2480) // 2 = 35
```

The deck does not read `Justification`, so it does not centre on its own.

## Addresses and names

Every request names the scanner in its `Host` header with the port written
out (`192.168.1.50:80`): Epson devices refuse a request without it, and the
others accept it. This needs an interpreter whose `http.j` sends a `Host`
naming the URL's own host and port as written.

The job URL a scanner returns often names a host or port the client cannot
reach (`http://NPI6142D.local.:80/...`); the deck keeps only its path and
uses the address you gave. Elements are matched by local name, so a device
using a default namespace instead of the `scan:` / `pwg:` prefixes reads
the same.
