# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * White-box tests for ccitt: jennifer test src/ccitt_test.j
 *
 * The coded images were made with libtiff, an independent encoder, from the
 * rows beside them.
 */
use compress;
use encoding;
use testing;

# 200 x 24: the words "Jennifer reads", the ink coded black
def const TEXT as bytes init encoding.fromText(
    "base64",
    '8liOMrSnlaC+Nf/nGbyOziI5m8IMwZtF8+i8YZwzzzZ9BEfi4vDCQIj0cUECI9BEeQ0CI/0E3Nbn' +
        'v8J4KCoNi6PeEP+v/V/rf78f1/H6GYLdh+ef/56eeh7+GH///90vUN///b+9f+yN//yOOyUNWMxp' +
        'dr/9/diER0wiOoqoiIiIiIiIiI+CUeACACA=');
# its rows, zlib-compressed
def const TEXT_ROWS as bytes init encoding.fromText(
    "base64",
    'eNr7/59O4H07hP6LJAZmP5fHIfHfnhSJD5/kHZ/w8ad/s6iRb32AJPGogJ/huY07+4ckm37GI0gS' +
        '5w2f2zy3fW7/+fn8c5X3kSWMgRKW3+0/v5//rvI8ksQB4+c1zy3Y7T8fkOGrfYys4zNQwvK//efz' +
        'P9/V/sAm8f7zu8p/9WgSNkCJ55/PoUg8ANlhA7Tjg2U/4xlkDxYDJeyAEj9s9FsPIiR+4gpxnBKH' +
        '6RDdALsFGsU=');

# the same image with the bits of every byte reversed, the ink coded white
def const TEXT_REVERSED as bytes init encoding.fromText(
    "base64",
    'JqGSL/IKg5KyCkPlDqG/xf//JWWOU5EgrCoKcw4UuzOdzjlwayY5OMqys+CKiMw6EQuw6CKHiOEV' +
        'DqlEQRUeIbdUXi779CDL8XFIoepdhB/3/++vf69fJd/vrzhcvjvHB1hLyEfH/fHyK7YPBcQv///6' +
        'b+4RBx///S/X7/8lmd//zZ4JJBK4s7j9b/9f9JcIE5HQIEPsRERERERERERER/YPH4AIAIA=');

# 160 x 5: noise, so every mode and short run is used
def const NOISE as bytes init encoding.fromText(
    "base64",
    'I6L5dEfM0XyOiOyPl0XzaI6I8XjGR0R0XyOi+bRHy6I6I6I6L5dF0XRjI5F0R0R8uiOi+XyOZdEf' +
        'LoJRQQQQ4IEkEC+CBaGgkIdBEdBCOIxpoWCDC0ggmUOEihyhwuxYKkkU+KCQJKCBJBBModggSEdJ' +
        'K7KHKHCFS7SE+ZfI+R8IKHggnGwgmrUFy/F2ggTGkEl3SWJxwgmkggVRsjpUCBRLojojoI0Dq0EC' +
        'EMEIIjoWEKCC+GCoI7rpJhJdtHdkfFv4MMMjpsuggvYQRV7hJIocrAQJKY8ECGOCLpMIFdwgVhgg' +
        'SQIE4AIAIA==');
def const NOISE_ROWS as bytes init encoding.fromText(
    "base64",
    's0/2UJs9RjlZZ6arNtyBqazINN3tz6pUv3P0oBgH733Va1en9ZYxIlaFAqbV4wn/gySjZhy3JCZw' +
        'jJ9NZQQpVPLCT6o4LEgQv96kOs2NP7tyYnzUHC82rO8llfU514WxRK4NXA==');

# 5600 x 9: runs past 2560, the ink coded white
def const RUNS as bytes init encoding.fromText(
    "base64",
    'JqKTRGAHwbCmzUGcuB4bkcCUBZiJAtgbuQMobwQZwEzBNAJQFhnGYEoCwRLLwHhuRwZyaAUwUEcB' +
        '8GwuBlDcs6WBsBYJoBlDcps1ATBrJrmAJQFhgGcmmdjouDOZops1AfBsMwWwaokCsB81MmzUYkcB' +
        '8NyzpYGUN5mDOWdLjs1BnLgZQ3EyUwMwZQAQAQ==');
# its rows, zlib-compressed
def const RUNS_ROWS as bytes init encoding.fromText(
    "base64",
    'eNr7zwABjPL/RwHF4AHD8ASwxHEeSn+nUfg1kOSq4ZqK7Iepv45D6Q8MowBW7NKqIJJhppHJB0Yj' +
        'jSIAy9z30cKzfujk4/r/o4BiMH+0CTQQBSWNy92BBv9G68nhC47TyNx+tKxrAKVZYImKcbhWxqNp' +
        'ihpFKhnl7yggEwz3EYZBmcCHXhN9UIIG2iQd9mEaXD+oWcXRqmEoA6Vhww0/RxvWo4BKrXgAr36l' +
        'KA==');

func page(columns as int, rows as int) {
    return Coding{columns: $columns, rows: $rows, blackIsWhite: false, reverseBits: false};
}

func problem(data as bytes, p as Coding) {
    try {
        decode($data, $p);
    } catch (e) {
        return $e.kind + " " + $e.message;
    }
    return "";
}

# the bytes of a string of bits, filled up with 0
func coded(bits as string) {
    def s as string init strings.replace($bits, " ", "");
    while (len($s) % 8 != 0) {
        $s = $s + "0";
    }
    def out as bytes init binary.make(len($s) // 8);
    for (def i in 0..len($s)) {
        if ($s[$i..$i + 1] == "1") {
            $out[$i // 8] = $out[$i // 8] | (128 >> $i % 8);
        }
    }
    return $out;
}

func testDecodesText() {
    testing.assertEqual(
        binary.join(decode(TEXT, page(200, 24))),
        compress.unpack("zlib", TEXT_ROWS));
}

func testReversesTheBitsOfEveryByte() {
    def p as Coding init Coding{columns: 200, rows: 24, blackIsWhite: true, reverseBits: true};
    testing.assertEqual(binary.join(decode(TEXT_REVERSED, $p)), compress.unpack("zlib", TEXT_ROWS));
    # without it the page stays garbled
    $p.reverseBits = false;
    testing.assertNotEqual(
        binary.join(decode(TEXT_REVERSED, $p)),
        compress.unpack("zlib", TEXT_ROWS));
}

func testDecodesNoiseAndLongRuns() {
    testing.assertEqual(binary.join(decode(NOISE, page(160, 5))), NOISE_ROWS);
    def p as Coding init Coding{columns: 5600, rows: 9, blackIsWhite: true, reverseBits: false};
    testing.assertEqual(binary.join(decode(RUNS, $p)), compress.unpack("zlib", RUNS_ROWS));
}

func testEachMode() {
    # white rows: vertical 0
    testing.assertEqual(decode(coded("1 1"), page(8, 2)), [raw([255]), raw([255])]);
    # horizontal 3 white, 2 black; the same row again; pass over the run
    def rows as list of bytes init decode(coded("001 1000 11 1  1 1 1  0001 1"), page(8, 3));
    testing.assertEqual($rows, [raw([231]), raw([231]), raw([255])]);
    # a black run at 8..12, then its edges moved by -3 +3, +2 -2 (back) and +1 -1
    $rows = decode(
        coded("001 10011 011 1  0000010 0000011 1  000011 000010 1  011 010 1"),
        page(16, 4));
    testing.assertEqual($rows, [raw([255, 15]), raw([248, 1]), raw([254, 7]), raw([255, 15])]);
    # a row that starts black
    testing.assertEqual(decode(coded("001 00110101 000101"), page(8, 1)), [raw([0])]);
}

func testDamagedDataIsRefused() {
    # cut anywhere, it is never part of a page
    for (def n in 0..len(TEXT) - 4) {
        testing.assertContains(problem(TEXT[..$n], page(200, 24)), "escl escl: the CCITT data ");
    }
    testing.assertContains(
        problem(coded("1 000000000001 000000000001"), page(8, 2)),
        "escl escl: the CCITT data ends after 1 of 2 rows");
    testing.assertContains(problem(coded("0000000 1111"), page(8, 1)), "damaged in row 0");
    # no such white code; a run past the row; a change left of the row
    testing.assertContains(problem(coded("001 000000001 11"), page(8, 1)), "damaged in row 0");
    testing.assertContains(problem(coded("001 10011 0011 1"), page(8, 1)), "damaged in row 0");
    testing.assertContains(
        problem(coded("001 00110101 11 1  0000010 1"), page(8, 2)),
        "damaged in row 1");
    # a pass with nothing above to pass
    testing.assertContains(problem(coded("0001 1"), page(8, 1)), "damaged in row 0");
}

func testUnusableSizesAreRefused() {
    for (def p in [page(0, 1), page(8, 0), page(12, 1), page(-8, 1)]) {
        testing.assertContains(problem(TEXT, $p), "escl escl: a CCITT image must have rows");
    }
    for (def p in [page(65536, 1), page(8, 65536), page(65528, 65535)]) {
        testing.assertContains(problem(TEXT, $p), "limit escl: a CCITT image of");
    }
}

func raw(xs as list of int) {
    def out as bytes init binary.make(len($xs));
    for (def i in 0..len($xs)) {
        $out[$i] = $xs[$i];
    }
    return $out;
}
