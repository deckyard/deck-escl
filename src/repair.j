# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * Repair the black and white pages of a scanner that sends the 8 pixels of
 * every byte in reverse order (the Epson ES-C380W): the images are taken out
 * of the scanner's PDF, decoded, put in order and returned as 1-bit PNG
 * pages, without loss.
 *
 * It reads the simple PDFs scanners write: one CCITT Group 4 image to a page.
 * Everything else is refused, not guessed at. `scanpdf.scanToPdf` does this by
 * itself with `Options.reverseBitOrder`.
 *
 * @module repair
 */
use binary;
use compress;
use convert;
use crc;
use encoding;
use maps;
use regex;

import "./ccitt.j" as ccitt;
import "./escl.j" as escl;

/** The most values nested in one another. */
def const MAX_DEPTH as int init 32;

/** The most values in one array or dictionary, objects in a file, page tree nodes to visit. */
def const MAX_ENTRIES as int init 10000;

/** The most characters of a name or number. */
def const MAX_WORD as int init 200;

/**
 * A PDF value.
 *
 * @field kind {string} `name`, `int`, `ref`, `array`, `dict`, `string` (its text is not kept) or
 *   `word` (`true`, `null`, a real number, a keyword); `""` for none
 * @field text {string} a name without its slash, or a word
 * @field num {int} an int, or the object a reference names
 * @field items {list of Value} an array's values
 * @field keys {map of string to Value} a dictionary's values
 */
def struct Value {
    kind as string,
    text as string,
    num as int,
    items as list of Value,
    keys as map of string to Value
};

/**
 * A value read, and where the text goes on.
 *
 * @field value {Value} the value
 * @field next {int} the offset after it
 */
def struct Parsed {
    value as Value,
    next as int
};

/**
 * An object of the file.
 *
 * @field value {Value} its value
 * @field start {int} where its stream starts, -1 without one
 * @field end {int} where its stream ends
 */
def struct Object {
    value as Value,
    start as int,
    end as int
};

/**
 * What a file holds.
 *
 * @field objects {map of int to Object} the objects by number; the last of a number counts
 * @field root {Value} the reference to the catalog
 */
def struct File {
    objects as map of int to Object,
    root as Value
};

/**
 * A page tree node still to visit. What it inherits is named by the node that
 * has it, not copied: many pages may share a large dictionary.
 *
 * @field num {int} its object
 * @field resources {int} the object of the nearest node with `/Resources`, 0 for none
 * @field rotate {int} the object of the nearest node with `/Rotate`, 0 for none
 */
def struct Node {
    num as int,
    resources as int,
    rotate as int
};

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
 * Throw a reached cap.
 *
 * @param message {string} what went wrong, without the `escl: ` prefix
 * @throws {Error} kind "limit", always
 */
func failLimit(message as string) {
    throw Error{kind: "limit", message: "escl: " + $message};
}

# text as bytes
func raw(s as string) {
    return encoding.encode("utf-8", $s);
}

def const PDF as bytes init raw("%PDF-");
def const STREAM as bytes init raw("stream");
def const ENDSTREAM as bytes init raw("endstream");
def const TRAILER as bytes init raw("trailer");
def const PNG as bytes init encoding.fromText("hex", "89504e470d0a1a0a");

# a value of a kind that carries text
func textValue(kind as string, text as string) {
    def v as Value;
    $v.kind = $kind;
    $v.text = $text;
    return $v;
}

# a value of a kind that carries a number
func numValue(kind as string, num as int) {
    def v as Value;
    $v.kind = $kind;
    $v.num = $num;
    return $v;
}

# whether a byte is PDF white space
func isSpace(c as int) {
    return $c == 32 or $c == 10 or $c == 13 or $c == 9 or $c == 12 or $c == 0;
}

# whether a byte ends a name, number or keyword: white space or ()<>[]{}/%
func isEnd(c as int) {
    return isSpace($c) or $c == 47 or $c == 60 or $c == 62 or $c == 91 or $c == 93 or $c == 40 or
        $c == 41 or $c == 123 or $c == 125 or $c == 37;
}

# the offset of the next byte that is not white space or in a comment
func skip(d as bytes, at as int) {
    while ($at < len($d)) {
        if ($d[$at] == 37) {
            while ($at < len($d) and $d[$at] != 10 and $d[$at] != 13) {
                $at = $at + 1;
            }
        } elseif (isSpace($d[$at])) {
            $at = $at + 1;
        } else {
            return $at;
        }
    }
    return $at;
}

# whether `want` is at `at`
func has(d as bytes, at as int, want as bytes) {
    return $at + len($want) <= len($d) and $d[$at..$at + len($want)] == $want;
}

/**
 * The name, number or keyword at an offset.
 *
 * @param d {bytes} the file
 * @param at {int} where it starts
 * @return {string} its characters, `""` if none starts here
 * @throws {Error} kind "escl" if it is over `MAX_WORD` characters or not ASCII
 */
func word(d as bytes, at as int) {
    def end as int init $at;
    while ($end < len($d) and not isEnd($d[$end])) {
        if ($end - $at >= MAX_WORD or $d[$end] > 126 or $d[$end] < 33) {
            fail("the scanner's PDF is malformed at byte {$at}");
        }
        $end = $end + 1;
    }
    return encoding.decode("utf-8", $d[$at..$end]);
}

# whether text is an unsigned int short enough to convert
func isInt(s as string) {
    return regex.matches('^[0-9]{1,15}$', $s);
}

/**
 * The value at an offset.
 *
 * @param d {bytes} the file
 * @param from {int} where to read, white space allowed before the value
 * @param depth {int} how many values it is in
 * @return {Parsed} the value and what follows
 * @throws {Error} kind "escl" if it is malformed, "limit" past `MAX_DEPTH` or `MAX_ENTRIES`
 */
func parse(d as bytes, from as int, depth as int) {
    if ($depth > MAX_DEPTH) {
        failLimit("the scanner's PDF nests more than {MAX_DEPTH} values");
    }
    def at as int init skip($d, $from);
    if ($at >= len($d)) {
        fail("the scanner's PDF is truncated");
    }
    def c as int init $d[$at];
    if ($c == 47) {
        def name as string init word($d, $at + 1);
        return Parsed{value: textValue("name", $name), next: $at + 1 + len($name)};
    }
    if ($c == 91) {
        return parseItems($d, $at + 1, 93, $depth);
    }
    if ($c == 60 and $at + 1 < len($d) and $d[$at + 1] == 60) {
        return parseItems($d, $at + 2, 62, $depth);
    }
    if ($c == 60) {
        def close as int init binary.indexOf($d, raw(">"), $at);
        if ($close < 0) {
            fail("the scanner's PDF is truncated");
        }
        return Parsed{value: textValue("string", ""), next: $close + 1};
    }
    if ($c == 40) {
        return Parsed{value: textValue("string", ""), next: stringEnd($d, $at)};
    }
    def w as string init word($d, $at);
    if ($w == "") {
        fail("the scanner's PDF is malformed at byte {$at}");
    }
    def next as int init $at + len($w);
    if (not isInt($w)) {
        return Parsed{value: textValue("word", $w), next: $next};
    }
    # `12 0 R` is a reference
    def second as int init skip($d, $next);
    def generation as string init word($d, $second);
    if (isInt($generation)) {
        def third as int init skip($d, $second + len($generation));
        if (word($d, $third) == "R") {
            return Parsed{value: numValue("ref", convert.toInt($w)), next: $third + 1};
        }
    }
    return Parsed{value: numValue("int", convert.toInt($w)), next: $next};
}

/**
 * The offset after a `(...)` string.
 *
 * @param d {bytes} the file
 * @param from {int} where its `(` is
 * @return {int} the offset
 * @throws {Error} kind "escl" if it does not end
 */
func stringEnd(d as bytes, from as int) {
    def open as int init 0;
    def at as int init $from;
    while ($at < len($d)) {
        if ($d[$at] == 92) {
            $at = $at + 1;
        } elseif ($d[$at] == 40) {
            $open = $open + 1;
        } elseif ($d[$at] == 41) {
            $open = $open - 1;
        }
        $at = $at + 1;
        if ($open == 0) {
            return $at;
        }
    }
    fail("the scanner's PDF is truncated");
    return $at;
}

/**
 * The rest of an array or dictionary.
 *
 * @param d {bytes} the file
 * @param from {int} the offset after its opening bracket
 * @param close {int} the byte that closes it: 93 for an array, 62 (twice) for a dictionary
 * @param depth {int} how many values it is in
 * @return {Parsed} the value and what follows
 * @throws {Error} kind "escl" if it is malformed, "limit" past a cap
 */
func parseItems(d as bytes, from as int, close as int, depth as int) {
    def items as list of Value init [];
    def at as int init skip($d, $from);
    while ($at < len($d) and $d[$at] != $close) {
        def p as Parsed init parse($d, $at, $depth + 1);
        $items[] = $p.value;
        if (len($items) > MAX_ENTRIES) {
            failLimit("the scanner's PDF has a value of more than {MAX_ENTRIES} entries");
        }
        $at = skip($d, $p.next);
    }
    def out as Value;
    if ($close == 93) {
        if ($at >= len($d)) {
            fail("the scanner's PDF is truncated");
        }
        $out.kind = "array";
        $out.items = $items;
        return Parsed{value: $out, next: $at + 1};
    }
    if ($at + 1 >= len($d) or $d[$at + 1] != 62 or len($items) % 2 != 0) {
        fail("the scanner's PDF has a malformed dictionary at byte {$from}");
    }
    $out.kind = "dict";
    def i as int init 0;
    while ($i < len($items)) {
        if ($items[$i].kind != "name") {
            fail("the scanner's PDF has a malformed dictionary at byte {$from}");
        }
        $out.keys[$items[$i].text] = $items[$i + 1];
        $i = $i + 2;
    }
    return Parsed{value: $out, next: $at + 2};
}

# a dictionary's value, kind "" if it has none
func get(v as Value, key as string) {
    def none as Value;
    if ($v.kind == "dict" and maps.has($v.keys, $key)) {
        return $v.keys[$key];
    }
    return $none;
}

/**
 * The object a reference names; a value in place is returned as it is.
 *
 * @param f {File} the file
 * @param v {Value} the value
 * @return {Object} the object, kind `""` if the file has none of this number
 * @throws {Error} kind "escl" if it is another reference
 */
func object(f as File, v as Value) {
    def out as Object init Object{value: $v, start: -1, end: -1};
    if ($v.kind != "ref") {
        return $out;
    }
    def none as Value;
    $out.value = $none;
    if (maps.has($f.objects, $v.num)) {
        $out = $f.objects[$v.num];
    }
    if ($out.value.kind == "ref") {
        fail("the scanner's PDF has a reference to a reference");
    }
    return $out;
}

# a dictionary's value, a reference followed
func at(f as File, v as Value, key as string) {
    return object($f, get($v, $key)).value;
}

/**
 * Read an object's stream: where it ends is its `/Length`, or, while that is
 * a number still to come in the file, the next `endstream`, which `checkEnds`
 * compares with it.
 *
 * @param d {bytes} the file
 * @param f {File} what is read so far
 * @param value {Value} the object's dictionary
 * @param from {int} the offset after `stream`
 * @return {Object} the object
 * @throws {Error} kind "escl" if the stream is malformed or truncated
 */
func readStream(d as bytes, f as File, value as Value, from as int) {
    def start as int init $from;
    if ($start < len($d) and $d[$start] == 13) {
        $start = $start + 1;
    }
    if ($start < len($d) and $d[$start] == 10) {
        $start = $start + 1;
    }
    def length as Value init at($f, $value, "Length");
    def end as int init -1;
    if ($length.kind == "int") {
        $end = $start + $length.num;
        if ($length.num < 0 or $end > len($d) or not has($d, skip($d, $end), ENDSTREAM)) {
            fail("the scanner's PDF has a stream of another length than it says");
        }
    } elseif (get($value, "Length").kind == "ref") {
        $end = binary.indexOf($d, ENDSTREAM, $start);
    }
    if ($end < 0) {
        fail("the scanner's PDF has a stream without an end");
    }
    return Object{value: $value, start: $start, end: $end};
}

/**
 * Settle the streams whose length came after them.
 *
 * @param f {File} the file
 * @return {File} the file, every stream ending where its `/Length` says
 * @throws {Error} kind "escl" if a length does not match
 */
func checkEnds(f as File) {
    for (def n in maps.keys($f.objects)) {
        def o as Object init $f.objects[$n];
        if ($o.start >= 0) {
            def length as Value init at($f, $o.value, "Length");
            def end as int init $o.start + $length.num;
            # a line break may stand before `endstream`
            if ($length.kind != "int" or $end > $o.end or $end < $o.end - 2) {
                fail("the scanner's PDF has a stream of another length than it says");
            }
            $f.objects[$n].end = $end;
        }
    }
    return $f;
}

/**
 * The file's objects, read from its start to its end, so a wrong
 * cross-reference table does no harm.
 *
 * @param d {bytes} the file
 * @return {File} the objects and the catalog
 * @throws {Error} kind "escl" if it is not such a PDF, is encrypted or has object streams; kind
 *   "limit" past a cap
 */
func readFile(d as bytes) {
    if (not has($d, 0, PDF)) {
        fail("the scanner sent no PDF");
    }
    def f as File;
    def at as int init skip($d, 0);
    while ($at < len($d)) {
        def w as string init word($d, $at);
        def info as Value;
        if ($w == "startxref") {
            $at = parse($d, $at + 9, 0).next;
        } elseif ($w == "xref") {
            $at = binary.indexOf($d, TRAILER, $at);
            if ($at < 0) {
                fail("the scanner's PDF has no trailer");
            }
            def p as Parsed init parse($d, $at + len(TRAILER), 0);
            $info = $p.value;
            $at = $p.next;
        } elseif (isInt($w)) {
            # `12 0 obj` VALUE [`stream` ... `endstream`] `endobj`
            def second as int init skip($d, $at + len($w));
            def third as int init skip($d, $second + len(word($d, $second)));
            if (word($d, $third) != "obj") {
                fail("the scanner's PDF is malformed at byte {$at}");
            }
            def p as Parsed init parse($d, $third + 3, 0);
            def o as Object init Object{value: $p.value, start: -1, end: -1};
            def next as int init skip($d, $p.next);
            if (has($d, $next, STREAM)) {
                $o = readStream($d, $f, $p.value, $next + len(STREAM));
                $next = skip($d, skip($d, $o.end) + len(ENDSTREAM));
            }
            if (word($d, $next) != "endobj") {
                fail("the scanner's PDF is malformed at byte {$next}");
            }
            def kind as string init get($o.value, "Type").text;
            if ($kind == "ObjStm") {
                fail("the scanner's PDF has object streams, which this deck does not read");
            }
            if ($kind == "XRef") {
                $info = $o.value;
            }
            $f.objects[convert.toInt($w)] = $o;
            if (len($f.objects) > MAX_ENTRIES) {
                failLimit("the scanner's PDF has more than {MAX_ENTRIES} objects");
            }
            $at = $next + 6;
        } else {
            fail("the scanner's PDF is malformed at byte {$at}");
        }
        if (get($info, "Encrypt").kind != "") {
            fail("the scanner's PDF is encrypted");
        }
        if (get($info, "Root").kind != "") {
            $f.root = get($info, "Root");
        }
        $at = skip($d, $at);
    }
    return checkEnds($f);
}

# the object a page tree's reference names
func nodeNum(v as Value) {
    if ($v.kind != "ref") {
        fail("the scanner's PDF has a malformed page tree");
    }
    return $v.num;
}

# what the page tree node `num` has under a key, a reference followed; kind "" for node 0
func inherited(f as File, num as int, key as string) {
    def none as Value;
    if ($num == 0) {
        return $none;
    }
    return at($f, $f.objects[$num].value, $key);
}

/**
 * The image of each page, in order.
 *
 * @param f {File} the file
 * @return {list of Object} the images
 * @throws {Error} kind "escl" if a page is rotated or has not exactly one image; kind "limit" past
 *   `escl.DEFAULT_MAX_PAGES` or `MAX_ENTRIES` nodes to visit
 */
func pageImages(f as File) {
    def out as list of Object init [];
    def seen as map of int to bool init {};
    # a stack, its first `left` nodes still to visit
    def todo as list of Node init [
        Node{num: nodeNum(get(object($f, $f.root).value, "Pages")), resources: 0, rotate: 0}
    ];
    def left as int init 1;
    while ($left > 0) {
        $left = $left - 1;
        def node as Node init $todo[$left];
        if (not maps.has($f.objects, $node.num) or maps.has($seen, $node.num)) {
            fail("the scanner's PDF has a malformed page tree");
        }
        $seen[$node.num] = true;
        def v as Value init $f.objects[$node.num].value;
        if ($v.kind != "dict") {
            fail("the scanner's PDF has a malformed page tree");
        }
        if (get($v, "Resources").kind != "") {
            $node.resources = $node.num;
        }
        if (get($v, "Rotate").kind != "") {
            $node.rotate = $node.num;
        }
        if (get($v, "Kids").kind != "") {
            def kids as list of Value init at($f, $v, "Kids").items;
            if ($left + len($kids) > MAX_ENTRIES) {
                failLimit("the scanner's PDF has a page tree of more than {MAX_ENTRIES} nodes");
            }
            def i as int init len($kids) - 1;
            while ($i >= 0) {
                $node.num = nodeNum($kids[$i]);
                if ($left < len($todo)) {
                    $todo[$left] = $node;
                } else {
                    $todo[] = $node;
                }
                $left = $left + 1;
                $i = $i - 1;
            }
            continue;
        }
        def n as int init len($out) + 1;
        if ($n > escl.DEFAULT_MAX_PAGES) {
            failLimit("the scanner's PDF has more than {escl.DEFAULT_MAX_PAGES} pages");
        }
        def rotate as Value init inherited($f, $node.rotate, "Rotate");
        if ($rotate.kind != "" and ($rotate.kind != "int" or $rotate.num != 0)) {
            fail("page {$n} of the scanner's PDF is rotated, which this deck does not read");
        }
        def images as list of Object init [];
        def xobjects as Value init at($f, inherited($f, $node.resources, "Resources"), "XObject");
        for (def name in $xobjects.keys) {
            def o as Object init object($f, $xobjects.keys[$name]);
            if (get($o.value, "Subtype").text == "Image" and $o.start >= 0) {
                $images[] = $o;
            }
        }
        if (len($images) != 1) {
            fail("page {$n} of the scanner's PDF has {len($images)} images, not one");
        }
        $out[] = $images[0];
    }
    if (len($out) == 0) {
        fail("the scanner's PDF has no pages");
    }
    return $out;
}

# the value, or the only one of an array: a filter and its parameters come both ways
func only(f as File, v as Value) {
    if ($v.kind == "array" and len($v.items) == 1) {
        return object($f, $v.items[0]).value;
    }
    return $v;
}

# whether a dictionary has a key set to `true`
func isTrue(f as File, v as Value, key as string) {
    return at($f, $v, $key).text == "true";
}

/**
 * How a page's image is coded.
 *
 * @param f {File} the file
 * @param image {Value} the image's dictionary
 * @param n {int} the page number, for errors
 * @return {ccitt.Coding} its size and coding, the bits reversed
 * @throws {Error} kind "escl" unless it is a 1-bit `DeviceGray` image in CCITT Group 4
 */
func coding(f as File, image as Value, n as int) {
    if (only($f, at($f, $image, "Filter")).text != "CCITTFaxDecode") {
        fail("page {$n} of the scanner's PDF is not a CCITT image; only black and white pages " +
            "can be repaired");
    }
    def parms as Value init only($f, at($f, $image, "DecodeParms"));
    def k as Value init at($f, $parms, "K");
    # K below 0 is Group 4; `parse` keeps a negative number as a word
    if ($k.kind != "word" or not regex.matches("^-[0-9]+$", $k.text)) {
        fail("page {$n} of the scanner's PDF is in CCITT Group 3, which this deck does not read");
    }
    if (isTrue($f, $parms, "EncodedByteAlign") or isTrue($f, $parms, "EndOfLine")) {
        fail("page {$n} of the scanner's PDF has aligned rows or end-of-line codes, which this " +
            "deck does not read");
    }
    def width as Value init at($f, $image, "Width");
    def height as Value init at($f, $image, "Height");
    def columns as Value init at($f, $parms, "Columns");
    if ($columns.kind == "") {
        $columns = numValue("int", 1728);
    }
    if (at($f, $image, "BitsPerComponent").num != 1 or
        at($f, $image, "ColorSpace").text != "DeviceGray" or
        $width.kind != "int" or $height.kind != "int" or $columns.num != $width.num) {
        fail("page {$n} of the scanner's PDF is not a plain 1-bit image");
    }
    # /Decode [1 0] swaps black and white once more
    def white as bool init isTrue($f, $parms, "BlackIs1");
    def range as list of Value init at($f, $image, "Decode").items;
    if (len($range) == 2 and $range[0].num == 1 and $range[1].num == 0) {
        $white = not $white;
    }
    return ccitt.Coding{
        columns: $width.num,
        rows: $height.num,
        blackIsWhite: $white,
        reverseBits: true
    };
}

# a PNG chunk: length, type, data, checksum
func chunk(kind as string, data as bytes) {
    def body as bytes init binary.join([raw($kind), $data]);
    return binary.join([binary.fromUint("be", len($data), 4), $body, crc.compute("crc32", $body)]);
}

/**
 * A 1-bit greyscale PNG.
 *
 * @param rows {list of bytes} the packed rows, 1 is white
 * @param columns {int} pixels per row
 * @return {bytes} the PNG
 */
func png(rows as list of bytes, columns as int) {
    def filter as bytes init binary.make(1);
    def parts as list of bytes init [];
    for (def row in $rows) {
        $parts[] = $filter;
        $parts[] = $row;
    }
    def header as bytes init binary.join([
        binary.fromUint("be", $columns, 4),
        binary.fromUint("be", len($rows), 4),
        encoding.fromText("hex", "0100000000")
    ]);
    return binary.join([
        PNG,
        chunk("IHDR", $header),
        chunk("IDAT", compress.pack("zlib", binary.join($parts))),
        chunk("IEND", binary.make(0))
    ]);
}

/**
 * The pages of a black and white PDF from a scanner that reverses the 8
 * pixels of every byte, put in order. On a PDF of a scanner without that
 * fault the result is garbled instead.
 *
 * @param data {bytes} the scanner's PDF, as `escl.scan` returns it for `BlackAndWhite1`
 * @return {list of escl.Page} one 1-bit PNG per page
 * @throws {Error} kind "escl" if it is not a PDF of one CCITT Group 4 image per page, or damaged;
 *   kind "limit" past 500 pages, or a page of more than 268435456 pixels
 * @example
 *   for (def p in escl.scan($s, $st)) {
 *       def fixed as list of escl.Page init repair.repairPdf($p.data);
 *   }
 */
export func repairPdf(data as bytes) as list of escl.Page {
    def f as File init readFile($data);
    def out as list of escl.Page init [];
    for (def image in pageImages($f)) {
        def page as ccitt.Coding init coding($f, $image.value, len($out) + 1);
        def rows as list of bytes init ccitt.decode($data[$image.start..$image.end], $page);
        $out[] = escl.Page{
            done: false,
            contentType: "image/png",
            data: png($rows, $page.columns),
            rotate: 0
        };
    }
    return $out;
}
