# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * White-box tests for repair: jennifer test src/repair_test.j
 *
 * The PDFs are shaped like the Epson ES-C380W's; the coded image is the one
 * of ccitt_test, made with libtiff.
 */
use images;
use strings;
use testing;

# 200 x 24: the words "Jennifer reads" with the bits of every byte reversed, coded in Group 4
def const GARBLED as bytes init encoding.fromText(
    "base64",
    'JqGSL/IKg5KyCkPlDqG/xf//JWWOU5EgrCoKcw4UuzOdzjlwayY5OMqys+CKiMw6EQuw6CKHiOEV' +
        'DqlEQRUeIbdUXi779CDL8XFIoepdhB/3/++vf69fJd/vrzhcvjvHB1hLyEfH/fHyK7YPBcQv///6' +
        'b+4RBx///S/X7/8lmd//zZ4JJBK4s7j9b/9f9JcIE5HQIEPsRERERERERERER/YPH4AIAIA=');
# the rows before the fault, zlib-compressed
def const ROWS as bytes init encoding.fromText(
    "base64",
    'eNr7/59O4H07hP6LJAZmP5fHIfHfnhSJD5/kHZ/w8ad/s6iRb32AJPGogJ/huY07+4ckm37GI0gS' +
        '5w2f2zy3fW7/+fn8c5X3kSWMgRKW3+0/v5//rvI8ksQB4+c1zy3Y7T8fkOGrfYys4zNQwvK//efz' +
        'P9/V/sAm8f7zu8p/9WgSNkCJ55/PoUg8ANlhA7Tjg2U/4xlkDxYDJeyAEj9s9FsPIiR+4gpxnBKH' +
        '6RDdALsFGsU=');

def const IMAGE as string init "/Type /XObject /Subtype /Image /Width 200 /Height 24 " +
    "/BitsPerComponent 1 /ColorSpace /DeviceGray /Filter /CCITTFaxDecode " +
    "/DecodeParms << /K -1 /Columns 200 /Rows 0 /BlackIs1 true >>";
def const PAGE as string init "/Type /Page /MediaBox [0 0 595.2 841.9] " +
    "/Resources << /XObject << /Im0 5 0 R >> >> /Contents 4 0 R";

# a PDF of these objects from number 1 on, the texts and streams by turns ("" for no stream)
func file(parts as list of bytes, trailer as string) {
    def out as list of bytes init [raw("%PDF-1.4\n%"), encoding.fromText("hex", "e2e3cfd30a")];
    def i as int init 0;
    while ($i < len($parts)) {
        $out[] = raw("{$i // 2 + 1} 0 obj\n");
        $out[] = $parts[$i];
        if (len($parts[$i + 1]) > 0) {
            $out[] = raw("\nstream\r\n");
            $out[] = $parts[$i + 1];
            $out[] = raw("\nendstream");
        }
        $out[] = raw("\nendobj\n");
        $i = $i + 2;
    }
    $out[] = raw("xref\n0 1\n0000000000 65535 f \ntrailer\n" + $trailer +
        "\nstartxref\n9\n%%EOF\n");
    return binary.join($out);
}

# a scan of `pages` pages, all with the one image, whose length comes after it
func scanOf(pages as int, page as string, image as string) {
    def none as bytes;
    def kids as string init "";
    def parts as list of bytes init [];
    for (def i in 0..$pages) {
        $kids = $kids + " {$i + 7} 0 R";
    }
    for (def text in [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [" + $kids + " ] /Count {$pages} >>",
        "<< /Producer (a \\) b (c)) /ID [<00ff> <00ff>] /Zoom 1.5 /Next null >>"
    ]) {
        $parts[] = raw($text);
        $parts[] = $none;
    }
    $parts[] = raw("<< /Length 4 >>");
    $parts[] = raw("q  Q");
    $parts[] = raw("<< " + $image + " /Length 6 0 R >>");
    $parts[] = GARBLED;
    $parts[] = raw(convert.toString(len(GARBLED)));
    $parts[] = $none;
    for (def i in 0..$pages) {
        $parts[] = raw("<< " + $page + " /Parent 2 0 R >>");
        $parts[] = $none;
    }
    return file($parts, "<< /Size 9 /Root 1 0 R /Info 3 0 R >>");
}

func problem(data as bytes) {
    try {
        repairPdf($data);
    } catch (e) {
        return $e.kind + " " + $e.message;
    }
    return "";
}

# black and white pixels of a PNG as packed rows
func packed(data as bytes) {
    def img as images.Image init images.decode($data);
    def rgb as bytes init images.colorPixels($img);
    def out as bytes init binary.make(len($rgb) // 24);
    for (def i in 0..len($rgb) // 3) {
        if ($rgb[$i * 3] == 255) {
            $out[$i // 8] = $out[$i // 8] | (128 >> $i % 8);
        }
    }
    return $out;
}

func testRepairsEveryPage() {
    def pages as list of escl.Page init repairPdf(scanOf(2, PAGE, IMAGE));
    testing.assertEqual(len($pages), 2);
    for (def p in $pages) {
        testing.assertEqual($p.contentType, "image/png");
        testing.assertFalse($p.done);
        testing.assertEqual(images.info($p.data).width, 200);
        testing.assertEqual(images.info($p.data).height, 24);
        testing.assertEqual(packed($p.data), compress.unpack("zlib", ROWS));
    }
}

func testReadsTheOtherSpellings() {
    def want as bytes init compress.unpack("zlib", ROWS);
    # a filter and its parameters as arrays of one
    def image as string init strings.replace(IMAGE, "/CCITTFaxDecode", "[/CCITTFaxDecode]");
    $image = strings.replace($image, "<< /K", "[<< /K");
    $image = strings.replace($image, "true >>", "true >>]");
    def data as bytes init scanOf(1, PAGE, $image);
    testing.assertEqual(packed(repairPdf($data)[0].data), $want);
    # /Decode [1 0] swaps the colours, and swapping BlackIs1 too leaves the page as it was
    $image = strings.replace(IMAGE, "BlackIs1 true >>", "BlackIs1 false >> /Decode [1 0]");
    testing.assertEqual(packed(repairPdf(scanOf(1, PAGE, $image))[0].data), $want);
    testing.assertEqual(
        packed(repairPdf(scanOf(1, PAGE + " /Rotate 0", IMAGE + " /Decode [0 1]"))[0].data),
        $want);
}

func testRefusesOtherImages() {
    def cases as map of string to string init {
        "/CCITTFaxDecode|/DCTDecode": "page 1 of the scanner's PDF is not a CCITT image",
        "/K -1|/K 0": "is in CCITT Group 3",
        "/K -1 |": "is in CCITT Group 3",
        "/Rows 0|/EncodedByteAlign true": "has aligned rows",
        "/Rows 0|/EndOfLine true": "has aligned rows",
        "/BitsPerComponent 1|/BitsPerComponent 8": "is not a plain 1-bit image",
        "/DeviceGray|/DeviceRGB": "is not a plain 1-bit image",
        "/Columns 200|/Columns 208": "is not a plain 1-bit image",
        "/Columns 200 |": "is not a plain 1-bit image",
        "/Height 24|/Height 30": "the CCITT data",
        "/Height 24|/Height 70000": "too large",
        "/Subtype /Image|/Subtype /Form": "page 1 of the scanner's PDF has 0 images"
    };
    for (def change in $cases) {
        def parts as list of string init strings.split($change, "|");
        def image as string init strings.replace(IMAGE, $parts[0], $parts[1]);
        testing.assertContains(problem(scanOf(1, PAGE, $image)), $cases[$change]);
    }
}

func testRefusesOtherPages() {
    testing.assertContains(problem(scanOf(1, PAGE + " /Rotate 90", IMAGE)), "is rotated");
    testing.assertContains(
        problem(scanOf(1, strings.replace(PAGE, "/Im0 5 0 R", "/A 5 0 R /B 5 0 R"), IMAGE)),
        "has 2 images, not one");
    testing.assertContains(problem(scanOf(0, PAGE, IMAGE)), "has no pages");
    # a page tree that comes back to itself
    testing.assertContains(
        problem(scanOf(1, "/Type /Pages /Kids [2 0 R]", IMAGE)),
        "a malformed page tree");
}

# a scan whose page tree is these objects from number 2 on, a page's image being
# the last object
func treeOf(nodes as list of string) {
    def none as bytes;
    def parts as list of bytes init [raw("<< /Type /Catalog /Pages 2 0 R >>"), $none];
    for (def node in $nodes) {
        $parts[] = raw("<< " + $node + " >>");
        $parts[] = $none;
    }
    $parts[] = raw("<< " + IMAGE + " /Length {len(GARBLED)} >>");
    $parts[] = GARBLED;
    return file($parts, "<< /Root 1 0 R >>");
}

func testPagesInheritFromTheNearestNode() {
    def images as string init "/Resources << /XObject << /Im0 7 0 R >> >>";
    testing.assertEqual(
        len(repairPdf(treeOf([
            "/Kids [3 0 R 4 0 R] /Rotate 90 " + $images,
            "/Type /Page /Rotate 0",
            "/Kids [5 0 R 6 0 R] /Rotate 0",
            "/Type /Page",
            "/Type /Page"
        ]))),
        3);
    def middle as string init "/Kids [5 0 R 6 0 R] /Resources << >>";
    testing.assertContains(
        problem(treeOf(["/Kids [3 0 R 4 0 R] " + $images, "/Type /Page", $middle, "", ""])),
        "page 2 of the scanner's PDF has 0 images");
    testing.assertContains(
        problem(treeOf(["/Kids [3 0 R 4 0 R] /Rotate 90 " + $images, "/Rotate 0", "", "", ""])),
        "page 2 of the scanner's PDF is rotated");
    testing.assertContains(
        problem(treeOf(["/Kids [3 0 R 3 0 R] " + $images, "", "", "", ""])),
        "a malformed page tree");
}

func testAPageTreeIsCapped() {
    # each list is under the cap, the nodes to visit are not
    def half as string init strings.replicate(" 9 0 R", MAX_ENTRIES // 2 + 1);
    testing.assertEqual(
        problem(treeOf(["/Kids [3 0 R" + $half + "]", "/Kids [" + $half + "]"])),
        "limit escl: the scanner's PDF has a page tree of more than 10000 nodes");
}

func testRefusesOtherFiles() {
    def none as bytes;
    def catalog as bytes init raw("<< /Type /Catalog /Pages 2 0 R >>");
    testing.assertContains(problem(raw("no pdf")), "escl escl: the scanner sent no PDF");
    testing.assertContains(
        problem(file([$catalog, $none], "<< /Root 1 0 R /Encrypt 5 0 R >>")),
        "is encrypted");
    testing.assertContains(
        problem(file([raw("<< /Type /ObjStm /Length 2 >>"), raw("1 ")], "<< /Root 1 0 R >>")),
        "has object streams");
    testing.assertContains(
        problem(file([raw("<< /Length 3 >>"), raw("1234567")], "<< /Root 1 0 R >>")),
        "a stream of another length");
    # the length comes later and is wrong
    testing.assertContains(
        problem(file(
            [raw("<< /Length 2 0 R >>"), raw("1234567"), raw("3"), $none],
            "<< /Root 1 0 R >>")),
        "a stream of another length");
    testing.assertContains(
        problem(file([raw(strings.replicate("[", 40)), $none], "<< /Root 1 0 R >>")),
        "limit escl: the scanner's PDF nests more than 32 values");
    testing.assertContains(
        problem(file([raw("[" + strings.replicate("1 ", 10001) + "]"), $none], "<< >>")),
        "limit escl: the scanner's PDF has a value of more than 10000 entries");
    testing.assertContains(
        problem(file([raw("<< /A >>"), $none], "<< /Root 1 0 R >>")),
        "a malformed dictionary");
}

func testATruncatedFileIsRefused() {
    def data as bytes init scanOf(1, PAGE, IMAGE);
    def end as int init binary.indexOf($data, raw("trailer"));
    def n as int init 0;
    while ($n < $end) {
        testing.assertTrue(strings.startsWith(problem($data[..$n]), "escl escl: "));
        $n = $n + 7;
    }
}
