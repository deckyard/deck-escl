#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * Print what a scanner offers over eSCL and what it is doing now. Read-only:
 * no scan job is started.
 *
 *   jennifer run examples/info.j 192.168.1.40:8080
 *   jennifer run examples/info.j --cacert scanner.pem https://scanner.local
 *   jennifer run examples/info.j --insecure https://192.168.1.50
 *
 * CI only parses this example: it needs a scanner on the network.
 */
use convert;
use fs;
use io;
use os;
use strings;
import "args.j" as args;

import "../src/escl.j" as escl;

func joinInts(xs as list of int) as string {
    def parts as list of string init [];
    for (def x in $xs) {
        $parts[] = convert.toString($x);
    }
    return strings.join($parts, ", ");
}

def p as args.Parser init args.parser("info.j", "Print what an eSCL scanner offers.");
$p = args.flag(
    $p,
    "cacert",
    "",
    "",
    "PEM file with the certificate to trust for https (the scanner's own, or its CA)");
$p = args.boolFlag($p, "insecure", "k", "accept any https certificate; on a trusted network only");
$p = args.positional($p, "scanner", "host[:port] or URL");
def r as args.Result init args.parse($p, os.ARGS);
if ($r.done) {
    io.printf("%s\n", $r.helpText);
    exit 0;
}
def opts as escl.Options;
$opts.skipVerify = args.asBool($r, "insecure");
if (args.asString($r, "cacert") != "") {
    $opts.caCert = fs.readBytes(args.asString($r, "cacert"));
}
def s as escl.Scanner init escl.scannerWith(args.asString($r, "scanner"), $opts);

def caps as escl.Capabilities init escl.capabilities($s);
io.printf("%s (eSCL %s)\n", $caps.makeAndModel, $caps.version);
io.printf("serial: %s\nadmin:  %s\n", $caps.serialNumber, $caps.adminUri);
io.printf("feeder options: %s\n", strings.join($caps.feederOptions, ", "));
io.printf(
    "blank pages: detection %t, removal %t\n",
    $caps.blankPageDetection,
    $caps.blankPageRemoval);

for (def inp in $caps.inputs) {
    def side as string init "simplex";
    if ($inp.duplex) {
        $side = "duplex";
    }
    io.printf("\n[%s, %s]\n", $inp.source, $side);
    io.printf(
        "  area:        %d-%d x %d-%d (1/300 in)\n",
        $inp.minWidth,
        $inp.maxWidth,
        $inp.minHeight,
        $inp.maxHeight);
    io.printf("  color modes: %s\n", strings.join($inp.colorModes, ", "));
    io.printf("  formats:     %s\n", strings.join($inp.formats, ", "));
    io.printf("  resolutions: %s\n", joinInts($inp.resolutions));
    for (def rr in $inp.resolutionRanges) {
        io.printf("  range:       %d-%d step %d dpi\n", $rr.min, $rr.max, $rr.step);
    }
    io.printf("  intents:     %s\n", strings.join($inp.intents, ", "));
    io.printf("  b/w:         %s\n", strings.join($inp.binaryRenderings, ", "));
}

if (len($caps.adjustments) > 0) {
    io.printf("\nadjustments:\n");
    for (def name in $caps.adjustments) {
        def a as escl.Adjustment init $caps.adjustments[$name];
        io.printf(
            "  %s: %d..%d (default %d, step %d)\n",
            $name,
            $a.min,
            $a.max,
            $a.normal,
            $a.step);
    }
}

def st as escl.Status init escl.status($s);
io.printf("\nstate: %s, feeder: %s, jobs remembered: %d\n", $st.state, $st.adfState, len($st.jobs));
