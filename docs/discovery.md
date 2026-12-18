<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Finding the scanner

`escl.discover(2000)` asks the network once over mDNS and returns every
scanner that answers within two seconds, with a ready `url`:

```jennifer
for (def f in escl.discover(2000)) {
    io.printf("%s  %s\n", $f.name, $f.url);
}
```

Answers are not authenticated (mDNS has no way to): any host on the network
can announce a scanner, so check `name` and `url` before scanning anything
sensitive. Names come back with control characters as `?`. Only answers
from port 5353 with no error code count. The query leaves
by the default route's interface, and only IPv4 addresses are read; a scanner on another subnet or VLAN, or behind Wi-Fi client
isolation, does not answer. Then give the address yourself. A scanner
announces itself as `_uscan._tcp` (`_uscans._tcp` for HTTPS), with its port
and, in the TXT record `rs`, its eSCL root (almost always `eSCL`):

```sh
avahi-browse -rt _uscan._tcp
curl -s http://192.168.1.40:8080/eSCL/ScannerCapabilities | head
```

Many devices use port 80; the HP™ LaserJet™ M28 series uses 8080. When the
second command prints a `ScannerCapabilities` document, the deck can drive
the scanner.
