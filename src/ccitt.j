# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * CCITT Group 4 (ITU-T T.6), the lossless 1-bit compression of fax, TIFF and
 * scanner PDFs: decoding only, whole pages only. Group 3 is not read.
 *
 * @module ccitt
 */
use binary;
use strings;

import "./escl.j" as escl;

/** The most columns, and the most rows, of a page. */
def const MAX_SIDE as int init 65535;

/** The most pixels of a page (32 MiB packed): A4 at 1200 dpi has 139 million. */
def const MAX_PIXELS as int init 268435456;

# the code words of T.4 tables 2 and 3: runs of 0 to 63, then the make-up codes
# for 64, 128, ... 1728 of each colour, then 1792 to 2560 for both
def const WHITE as string init
    '00110101 000111 0111 1000 1011 1100 1110 1111 10011 10100 00111 01000 001000 000011 ' +
    '110100 110101 101010 101011 0100111 0001100 0001000 0010111 0000011 0000100 0101000 ' +
    '0101011 0010011 0100100 0011000 00000010 00000011 00011010 00011011 00010010 ' +
    '00010011 00010100 00010101 00010110 00010111 00101000 00101001 00101010 00101011 ' +
    '00101100 00101101 00000100 00000101 00001010 00001011 01010010 01010011 01010100 ' +
    '01010101 00100100 00100101 01011000 01011001 01011010 01011011 01001010 01001011 ' +
    '00110010 00110011 00110100';
def const WHITE_LONG as string init
    '11011 10010 010111 0110111 00110110 00110111 01100100 01100101 01101000 01100111 ' +
    '011001100 011001101 011010010 011010011 011010100 011010101 011010110 011010111 ' +
    '011011000 011011001 011011010 011011011 010011000 010011001 010011010 011000 ' +
    '010011011';
def const BLACK as string init
    '0000110111 010 11 10 011 0011 0010 00011 000101 000100 0000100 0000101 0000111 ' +
    '00000100 00000111 000011000 0000010111 0000011000 0000001000 00001100111 ' +
    '00001101000 00001101100 00000110111 00000101000 00000010111 00000011000 ' +
    '000011001010 000011001011 000011001100 000011001101 000001101000 000001101001 ' +
    '000001101010 000001101011 000011010010 000011010011 000011010100 000011010101 ' +
    '000011010110 000011010111 000001101100 000001101101 000011011010 000011011011 ' +
    '000001010100 000001010101 000001010110 000001010111 000001100100 000001100101 ' +
    '000001010010 000001010011 000000100100 000000110111 000000111000 000000100111 ' +
    '000000101000 000001011000 000001011001 000000101011 000000101100 000001011010 ' +
    '000001100110 000001100111';
def const BLACK_LONG as string init
    '0000001111 000011001000 000011001001 000001011011 000000110011 000000110100 ' +
    '000000110101 0000001101100 0000001101101 0000001001010 0000001001011 0000001001100 ' +
    '0000001001101 0000001110010 0000001110011 0000001110100 0000001110101 0000001110110 ' +
    '0000001110111 0000001010010 0000001010011 0000001010100 0000001010101 0000001011010 ' +
    '0000001011011 0000001100100 0000001100101';
def const LONG as string init
    '00000001000 00000001100 00000001101 000000010010 000000010011 000000010100 ' +
    '000000010101 000000010110 000000010111 000000011100 000000011101 000000011110 ' +
    '000000011111';

/**
 * Throw an escl error.
 *
 * @param message {string} what went wrong, without the `escl: ` prefix
 * @throws {escl.EsclError} kind "escl", always
 */
func fail(message as string) {
    throw escl.EsclError{kind: "escl", message: "escl: " + $message, status: 0, retryAfterMs: -1};
}

/**
 * A run table with one code added at every 13-bit window that starts with it.
 *
 * @param table {list of int} the table
 * @param code {string} the code word, as `0` and `1`
 * @param run {int} the run length it stands for
 * @return {list of int} the table
 */
func withCode(table as list of int, code as string, run as int) {
    def first as int init 0;
    for (def c in strings.chars($code)) {
        $first = $first * 2;
        if ($c == "1") {
            $first = $first + 1;
        }
    }
    def free as int init 13 - len($code);
    $first = $first << $free;
    for (def i in 0..1 << $free) {
        $table[$first + $i] = $run * 16 + len($code);
    }
    return $table;
}

/**
 * The runs of one colour by the next 13 bits: run length * 16 + code length,
 * 0 where no code starts.
 *
 * @param short {string} the codes of 0 to 63
 * @param long {string} the codes of 64, 128, ... 1728
 * @return {list of int} the 8192 entries
 */
func runTable(short as string, long as string) {
    def table as list of int init [];
    for (def i in 0..8192) {
        $table[] = 0;
    }
    def run as int init 0;
    for (def code in strings.split($short, " ")) {
        $table = withCode($table, $code, $run);
        $run = $run + 1;
    }
    for (def code in strings.split($long + " " + LONG, " ")) {
        $table = withCode($table, $code, $run);
        $run = $run + 64;
    }
    return $table;
}

def const WHITE_RUNS as list of int init runTable(WHITE, WHITE_LONG);
def const BLACK_RUNS as list of int init runTable(BLACK, BLACK_LONG);

/**
 * For each byte value, the bits kept when a run is cleared.
 *
 * @param fromLeft {bool} the run covers pixels 0 to `i`, else `i` to 7
 * @param reversed {bool} pixel 0 is the lowest bit, not the highest
 * @return {list of int} the 8 masks
 */
func masks(fromLeft as bool, reversed as bool) {
    def out as list of int init [];
    for (def i in 0..8) {
        def mask as int init 0;
        for (def p in 0..8) {
            def bit as int init 128 >> $p;
            if ($reversed) {
                $bit = 1 << $p;
            }
            if (($fromLeft and $p > $i) or (not $fromLeft and $p < $i)) {
                $mask = $mask | $bit;
            }
        }
        $out[] = $mask;
    }
    return $out;
}

/**
 * A row drawn: a white line with its ink cleared to 0.
 *
 * @param line {bytes} the white line
 * @param row {list of int} the columns where the colour changes, the first to black, then the width
 *   three times
 * @param whiteIsInk {bool} the runs coded white are the ink, else those coded black
 * @param head {list of int} `masks` to the left of a run
 * @param tail {list of int} `masks` to the right of a run
 * @return {bytes} the packed row
 */
func inked(
    line as bytes,
    row as list of int,
    whiteIsInk as bool,
    head as list of int,
    tail as list of int) {
    def width as int init $row[len($row) - 1];
    def from as int init 0;
    def k as int init 0;
    if (not $whiteIsInk) {
        $from = $row[0];
        $k = 1;
    }
    while ($from < $width) {
        def end as int init $row[$k] - 1;
        def first as int init $from >> 3;
        def last as int init $end >> 3;
        if ($end >= $from and $first == $last) {
            $line[$first] = $line[$first] & ($head[$from & 7] | $tail[$end & 7]);
        } elseif ($end >= $from) {
            $line[$first] = $line[$first] & $head[$from & 7];
            for (def j in $first + 1..$last) {
                $line[$j] = 0;
            }
            $line[$last] = $line[$last] & $tail[$end & 7];
        }
        $from = $row[$k + 1];
        $k = $k + 2;
    }
    return $line;
}

/**
 * How a page is coded.
 *
 * @field columns {int} pixels per row, a multiple of 8
 * @field rows {int} rows
 * @field blackIsWhite {bool} the runs coded black are the white ones (a PDF's `/BlackIs1 true` in
 *   `DeviceGray`)
 * @field reverseBits {bool} mirror the 8 pixels of every byte, to undo a scanner that sent them so
 */
export def struct Coding {
    columns as int,
    rows as int,
    blackIsWhite as bool,
    reverseBits as bool
};

/**
 * Decode a page of Group 4 data.
 *
 * @param data {bytes} the coded page
 * @param page {Coding} its size and how it is coded
 * @return {list of bytes} the rows, 8 pixels to a byte, the first in the highest bit, 1 is white
 * @throws {Error} kind "escl" if the data is damaged or ends early, or the size is not usable; kind
 *   "limit" past 65535 columns or rows, or 268435456 pixels
 */
export func decode(data as bytes, page as Coding) as list of bytes {
    def width as int init $page.columns;
    if ($width < 1 or $page.rows < 1 or $width % 8 != 0) {
        fail("a CCITT image must have rows and a multiple of 8 columns, got {$width} x " +
            "{$page.rows}");
    }
    if ($width > MAX_SIDE or $page.rows > MAX_SIDE or $width * $page.rows > MAX_PIXELS) {
        throw Error{
            kind: "limit",
            message: "escl: a CCITT image of {$width} x {$page.rows} pixels is too large"
        };
    }
    def bits as int init len($data) * 8;
    # room to read 3 bytes at any position a valid code can start at
    def d as bytes init binary.join([$data, binary.make(4)]);
    def head as list of int init masks(false, $page.reverseBits);
    def tail as list of int init masks(true, $page.reverseBits);
    def blank as bytes init binary.make($width // 8, 255);
    def out as list of bytes init [];
    def pos as int init 0;
    # the columns where the colour changes, the first to black; `width` three
    # times at the end stands for the changes past the row
    def above as list of int init [$width, $width, $width];
    for (def y in 0..$page.rows) {
        def row as list of int init [];
        def at as int init 0;
        def black as int init 0;
        def b as int init 0;
        while ($at < $width) {
            if ($pos >= $bits) {
                fail("the CCITT data ends in row {$y} of {$page.rows}");
            }
            # b: the first change above to the other colour, right of `at`
            while ($b > 1 and $above[$b - 2] > $at) {
                $b = $b - 2;
            }
            if (($b & 1) != $black) {
                if ($b > 0) {
                    $b = $b - 1;
                } else {
                    $b = 1;
                }
            }
            def started as bool init $at > 0 or len($row) > 0;
            while ($above[$b] < $width and
                ($above[$b] < $at or ($above[$b] == $at and $started))) {
                $b = $b + 2;
            }
            def i as int init $pos >> 3;
            def w as int init (($d[$i] << 16 | $d[$i + 1] << 8 | $d[$i + 2]) >>
                (11 - ($pos & 7))) & 8191;
            def next as int init $above[$b];
            if ($w >= 4096) {
                $pos = $pos + 1;
            } elseif ($w >= 3072) {
                $next = $next + 1;
                $pos = $pos + 3;
            } elseif ($w >= 2048) {
                $next = $next - 1;
                $pos = $pos + 3;
            } elseif ($w >= 1024) {
                # horizontal: a run of this colour and one of the other
                $pos = $pos + 3;
                for (def k in 0..2) {
                    def run as int init 64;
                    while ($run >= 64) {
                        if ($pos >= $bits) {
                            fail("the CCITT data ends in row {$y} of {$page.rows}");
                        }
                        $i = $pos >> 3;
                        $w = (($d[$i] << 16 | $d[$i + 1] << 8 | $d[$i + 2]) >>
                            (11 - ($pos & 7))) & 8191;
                        def code as int init 0;
                        if ($k == $black) {
                            $code = WHITE_RUNS[$w];
                        } else {
                            $code = BLACK_RUNS[$w];
                        }
                        if ($code == 0) {
                            fail("the CCITT data is damaged in row {$y}");
                        }
                        $pos = $pos + ($code & 15);
                        $run = $code >> 4;
                        $at = $at + $run;
                    }
                    if ($at > $width) {
                        fail("the CCITT data is damaged in row {$y}");
                    }
                    $row[] = $at;
                }
                continue;
            } elseif ($w >= 512) {
                # pass: this colour goes on under the next run above
                $pos = $pos + 4;
                $at = $above[$b + 1];
                if ($at >= $width) {
                    fail("the CCITT data is damaged in row {$y}");
                }
                continue;
            } elseif ($w >= 384) {
                $next = $next + 2;
                $pos = $pos + 6;
            } elseif ($w >= 256) {
                $next = $next - 2;
                $pos = $pos + 6;
            } elseif ($w >= 192) {
                $next = $next + 3;
                $pos = $pos + 7;
            } elseif ($w >= 128) {
                $next = $next - 3;
                $pos = $pos + 7;
            } elseif (($w >> 1) == 1) {
                # the end-of-block code
                fail("the CCITT data ends after {$y} of {$page.rows} rows");
            } else {
                fail("the CCITT data is damaged in row {$y}");
            }
            if ($next < $at or ($next == $at and $at > 0) or $next > $width) {
                fail("the CCITT data is damaged in row {$y}");
            }
            $row[] = $next;
            $at = $next;
            $black = 1 - $black;
        }
        if ($pos > $bits) {
            fail("the CCITT data ends in row {$y} of {$page.rows}");
        }
        $row[] = $width;
        $row[] = $width;
        $row[] = $width;
        $above = $row;
        $out[] = inked($blank, $row, $page.blackIsWhite, $head, $tail);
    }
    return $out;
}
