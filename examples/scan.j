#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * Find scanners, or scan from one into the current directory:
 *
 *   jennifer run examples/scan.j                     # list the scanners that answer
 *   jennifer run examples/scan.j 192.168.1.40:8080   # scan
 *   jennifer run examples/scan.j --cacert scanner.pem https://scanner.local
 *   jennifer run examples/scan.j --insecure https://192.168.1.50
 *
 * Scans the feeder if the scanner has one, else the glass. CI only parses
 * this example: it needs a scanner on the network.
 */
use fs;
use io;
use os;
import "args.j" as args;

import "../src/escl.j" as escl;

def p as args.Parser init args.parser("scan.j", "List eSCL scanners, or scan from one.");
$p = args.flag(
    $p,
    "cacert",
    "",
    "",
    "PEM file with the certificate to trust for https (the scanner's own, or its CA)");
$p = args.boolFlag($p, "insecure", "k", "accept any https certificate; on a trusted network only");
$p = args.positionalOpt($p, "scanner", "", "host[:port] or URL; left out, list the scanners");
def r as args.Result init args.parse($p, os.ARGS);
if ($r.done) {
    io.printf("%s\n", $r.helpText);
    exit 0;
}
if (args.asString($r, "scanner") == "") {
    for (def f in escl.discover(2000)) {
        io.printf("%s  %s  %s\n", $f.name, $f.model, $f.url);
    }
    exit 0;
}
def opts as escl.Options;
$opts.skipVerify = args.asBool($r, "insecure");
if (args.asString($r, "cacert") != "") {
    $opts.caCert = fs.readBytes(args.asString($r, "cacert"));
}
def s as escl.Scanner init escl.scannerWith(args.asString($r, "scanner"), $opts);
def caps as escl.Capabilities init escl.capabilities($s);
io.printf("%s, eSCL %s\n", $caps.makeAndModel, $caps.version);
def st as escl.Settings init escl.settings();
for (def in2 in $caps.inputs) {
    io.printf(
        "  %s duplex=%v: %v dpi, %v\n",
        $in2.source,
        $in2.duplex,
        $in2.resolutions,
        $in2.colorModes);
    if ($in2.source == escl.FEEDER) {
        $st.source = escl.FEEDER;
    }
}
def files as list of string init escl.scanToFiles($s, $st, ".", "scan");
for (def f in $files) {
    io.printf("wrote %s\n", $f);
}
