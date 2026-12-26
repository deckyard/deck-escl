#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * Scan the feeder, both sides, into one PDF:
 *
 *   jennifer run examples/topdf.j 192.168.1.40 letter.pdf
 *   jennifer run examples/topdf.j --cacert scanner.pem https://scanner.local letter.pdf
 *   jennifer run examples/topdf.j --insecure https://192.168.1.50 letter.pdf
 *
 * CI only parses this example: it needs a scanner on the network.
 */
use fs;
use io;
use os;
import "args.j" as args;

import "../src/escl.j" as escl;
import "../src/scanpdf.j" as scanpdf;

def p as args.Parser init args.parser("topdf.j", "Scan the feeder, both sides, into one PDF.");
$p = args.flag(
    $p,
    "cacert",
    "",
    "",
    "PEM file with the certificate to trust for https (the scanner's own, or its CA)");
$p = args.boolFlag($p, "insecure", "k", "accept any https certificate; on a trusted network only");
$p = args.positional($p, "scanner", "host[:port] or URL");
$p = args.positional($p, "file", "the PDF to write; it must not exist yet");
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
def st as escl.Settings init escl.settings();
$st.source = escl.FEEDER;
$st.duplex = true;
$st.resolution = 200;
def n as int init scanpdf.scanToPdf($s, $st, args.asString($r, "file"));
io.printf("%d pages in %s\n", $n, args.asString($r, "file"));
