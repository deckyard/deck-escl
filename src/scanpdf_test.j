# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * White-box tests for scanpdf: jennifer test src/scanpdf_test.j
 *
 * Pages are real JPEG and PNG images made with the `images` library;
 * `scanToPdf` runs against a small `httpd` fake scanner.
 */
use binary;
use convert;
use fs;
use strings;
use httpd;
use images;
use net;
use task;
use testing;
use time;

def const CAPS as string init '<scan:ScannerCapabilities ' +
    'xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm"
    xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03">
  <pwg:Version>2.63</pwg:Version>
  <scan:Platen><scan:PlatenInputCaps>
    <scan:MinWidth>8</scan:MinWidth><scan:MaxWidth>2550</scan:MaxWidth>
    <scan:MinHeight>8</scan:MinHeight><scan:MaxHeight>3508</scan:MaxHeight>
    <scan:SettingProfiles><scan:SettingProfile>
      <scan:ColorModes><scan:ColorMode>RGB24</scan:ColorMode></scan:ColorModes>
      <scan:DocumentFormats><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
        <pwg:DocumentFormat>application/pdf</pwg:DocumentFormat></scan:DocumentFormats>
      <scan:SupportedResolutions><scan:DiscreteResolutions><scan:DiscreteResolution>
        <scan:XResolution>150</scan:XResolution><scan:YResolution>150</scan:YResolution>
      </scan:DiscreteResolution></scan:DiscreteResolutions></scan:SupportedResolutions>
    </scan:SettingProfile></scan:SettingProfiles>
  </scan:PlatenInputCaps></scan:Platen>
  <scan:Adf><scan:AdfSimplexInputCaps>
    <scan:MinWidth>8</scan:MinWidth><scan:MaxWidth>2550</scan:MaxWidth>
    <scan:MinHeight>8</scan:MinHeight><scan:MaxHeight>3508</scan:MaxHeight>
    <scan:SettingProfiles><scan:SettingProfile>
      <scan:ColorModes><scan:ColorMode>RGB24</scan:ColorMode></scan:ColorModes>
      <scan:DocumentFormats><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
        <pwg:DocumentFormat>application/pdf</pwg:DocumentFormat></scan:DocumentFormats>
      <scan:SupportedResolutions><scan:DiscreteResolutions><scan:DiscreteResolution>
        <scan:XResolution>150</scan:XResolution><scan:YResolution>150</scan:YResolution>
      </scan:DiscreteResolution></scan:DiscreteResolutions></scan:SupportedResolutions>
    </scan:SettingProfile></scan:SettingProfiles>
  </scan:AdfSimplexInputCaps></scan:Adf>
</scan:ScannerCapabilities>';

/**
 * A page holding an image of this size in this format.
 *
 * @param format {string} `jpeg` or `png`
 * @param width {int} pixels
 * @param height {int} pixels
 * @return {escl.Page} the page
 */
func imagePage(format as string, width as int, height as int) {
    def img as images.Image init images.create($width, $height, images.rgb(200, 30, 30));
    return escl.Page{
        done: false,
        contentType: "image/" + $format,
        data: images.encode($format, $img),
        rotate: 0
    };
}

/**
 * How often `needle` occurs in the PDF.
 *
 * @param doc {bytes} the PDF
 * @param needle {string} the text
 * @return {int} the count
 */
func occurrences(doc as bytes, needle as string) {
    def n as bytes init encoding.encode("utf-8", $needle);
    def count as int init 0;
    def at as int init binary.indexOf($doc, $n);
    while ($at >= 0) {
        $count = $count + 1;
        $at = binary.indexOf($doc, $n, $at + 1);
    }
    return $count;
}

func testBuildSizesPagesFromPixelsAndResolution() {
    def jpeg as escl.Page init imagePage("jpeg", 300, 150);
    def doc as bytes init build([$jpeg, imagePage("png", 150, 300)], 150);
    testing.assertTrue(binary.startsWith($doc, encoding.encode("utf-8", "%PDF-")));
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 144 72]"), 1);
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 72 144]"), 1);
    testing.assertEqual(occurrences($doc, "/DCTDecode"), 1);
    # the JPEG goes in as it came
    testing.assertTrue(binary.contains($doc, $jpeg.data));
}

func testBuildTurnsPages() {
    def pages as list of escl.Page init [];
    for (def turn in [0, 90, 180, 270]) {
        def p as escl.Page init imagePage("jpeg", 300, 600);
        $p.rotate = $turn;
        $pages[] = $p;
    }
    def doc as bytes init build($pages, 150);
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 144 288]"), 2);
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 288 144]"), 2);
    # the JPEG goes in as it came, whatever the turn
    testing.assertTrue(binary.indexOf($doc, $pages[1].data) > 0);
    # the lower left corner of the image goes to the upper left, upper right and lower right
    def img as pdf.Image init pdf.loadImage("P1", $pages[0].data);
    testing.assertContains(placed($img, 144, 288, 90, 1).content, "0 -1 1 0 0 144 cm");
    testing.assertContains(placed($img, 144, 288, 180, 1).content, "-1 0 0 -1 144 288 cm");
    testing.assertContains(placed($img, 144, 288, 270, 1).content, "0 1 -1 0 288 0 cm");
    def odd as escl.Page init $pages[0];
    $odd.rotate = 45;
    def msg as string init "";
    try {
        build([$odd], 150);
    } catch (e) {
        $msg = $e.kind + " " + $e.message;
    }
    testing.assertContains($msg, "escl escl: page 1 turns by 0, 90, 180 or 270 degrees, got 45");
}

func testBuildRefusesWhatItCannotBind() {
    def pdfPage as escl.Page init escl.Page{
        done: false,
        contentType: "application/pdf",
        data: encoding.encode("utf-8", "%PDF-1.4"),
        rotate: 0
    };
    def junk as escl.Page init escl.Page{
        done: false,
        contentType: "image/jpeg",
        data: encoding.encode("utf-8", "not an image at all"),
        rotate: 0
    };
    def none as bytes;
    def end as escl.Page init escl.Page{done: true, contentType: "", data: $none, rotate: 0};
    def cases as list of list of escl.Page init [[], [$pdfPage], [$junk], [$end]];
    def wants as list of string init [
        "there are no pages to bind",
        "page 1 is a PDF already",
        "page 1 is not a JPEG or PNG image",
        "page 1 is the end-of-job marker"
    ];
    for (def k in 0..len($cases)) {
        def msg as string init "";
        try {
            build($cases[$k], 150);
        } catch (e) {
            $msg = $e.kind + " " + $e.message;
        }
        testing.assertContains($msg, "escl escl: " + $wants[$k]);
    }
    def big as escl.Page init imagePage("png", 2001, 10);
    def msg as string init "";
    try {
        build([$big], 10);
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertContains($msg, "would be 14407 x 72 points");
    $msg = "";
    try {
        build([$big], 0);
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertContains($msg, "the resolution must be 1 to 10000 dpi");
}

/**
 * Answer one request per reply, in order.
 *
 * @param srv {httpd.Server} the server
 * @param replies {list of bytes} the bodies; a body starting with `<` is XML, an empty one a 404,
 *   `!` a 500, else a JPEG
 * @return {int} the requests answered
 */
func serve(srv as httpd.Server, replies as list of bytes) {
    for (def body in $replies) {
        def req as httpd.Request init httpd.accept($srv);
        if (len($body) == 0) {
            httpd.respond($req, 404, $body);
        } elseif ($body == FAILURE) {
            httpd.respond($req, 500, "");
        } elseif ($body[0] == 60) {
            httpd.setHeader($req, "Content-Type", "text/xml");
            if (httpd.method($req) == "POST") {
                httpd.setHeader($req, "Location", "/eSCL/ScanJobs/1");
                httpd.respond($req, 201, "");
            } else {
                httpd.respond($req, 200, $body);
            }
        } else {
            def kind as string init "image/jpeg";
            if ($body[0] == 37) {
                $kind = "application/pdf";
            }
            httpd.setHeader($req, "Content-Type", $kind);
            httpd.respond($req, 200, $body);
        }
    }
    return len($replies);
}

func testScanToPdf() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def status as string init "<scan:ScannerStatus " +
        "xmlns:scan=\"http://schemas.hp.com/imaging/escl/2011/05/03\" " +
        "xmlns:pwg=\"http://www.pwg.org/schemas/2010/12/sm\">" +
        "<pwg:State>Idle</pwg:State></scan:ScannerStatus>";
    def none as bytes;
    def x as bytes init encoding.encode("utf-8", "<post/>");
    def replies as list of bytes init [
        encoding.encode("utf-8", CAPS),
        encoding.encode("utf-8", STATUS),
        $x,
        imagePage("jpeg", 300, 600).data,
        imagePage("jpeg", 300, 600).data,
        $none,
        encoding.encode("utf-8", $status),
        $none
    ];
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def t as task of int init spawn {
        return serve($srv, $replies);
    };
    def st as escl.Settings init escl.settings();
    $st.source = escl.FEEDER;
    $st.resolution = 150;
    def path as string init $dir + "/out.pdf";
    def o as escl.Options;
    $o.timeoutMs = 5000;
    def s as escl.Scanner init escl.scannerWith(httpd.address($srv), $o);
    testing.assertEqual(scanToPdf($s, $st, $path), 2);
    testing.assertEqual(task.waitTimeout($t, 10000), 8);
    httpd.shutdown($srv);
    def doc as bytes init fs.readBytes($path);
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 144 288]"), 2);
    # the file now exists: refused before any request
    def msg as string init "";
    try {
        scanToPdf($s, $st, $path);
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertContains($msg, "will not overwrite");
    $st.format = "application/pdf";
    $msg = "";
    try {
        scanToPdf($s, $st, $dir + "/other.pdf");
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertContains($msg, "set the format to image/jpeg or image/png");
}

/**
 * Bytes from a list of byte values.
 *
 * @param xs {list of int} the values
 * @return {bytes} the bytes
 */
func raw(xs as list of int) {
    def out as bytes;
    for (def x in $xs) {
        $out[] = $x;
    }
    return $out;
}

/**
 * A PNG made only of its signature, an IHDR and one more chunk; enough for
 * the header checks, never decoded.
 *
 * @param kind {int} the colour type
 * @param interlace {int} the interlace method
 * @param extra {string} the next chunk's type
 * @return {escl.Page} the page
 */
func fakePng(kind as int, interlace as int, extra as string) {
    def b as bytes init raw([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        1,
        0,
        0,
        0,
        1,
        0,
        8,
        $kind,
        0,
        0,
        $interlace,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0
    ]);
    def e as bytes init encoding.encode("utf-8", $extra);
    for (def i in 0..4) {
        $b[] = $e[$i];
    }
    for (def i in 0..4) {
        $b[] = 0;
    }
    return escl.Page{done: false, contentType: "image/png", data: $b, rotate: 0};
}

func testBuildChecksHeadersBeforeDecoding() {
    # a JPEG frame header claiming 65535 x 65535 pixels
    def huge as escl.Page init escl.Page{
        done: false,
        contentType: "image/jpeg",
        data: raw([
            255,
            216,
            255,
            224,
            0,
            4,
            0,
            0,
            255,
            192,
            0,
            11,
            8,
            255,
            255,
            255,
            255,
            1,
            1,
            17,
            0
        ]),
        rotate: 0
    };
    def alpha as images.Image init images.create(400, 400, images.Color{r: 1, g: 2, b: 3, a: 100});
    def cases as list of escl.Page init [
        $huge,
        escl.Page{
            done: false,
            contentType: "image/png",
            data: images.encode("png", $alpha),
            rotate: 0
        },
        fakePng(6, 0, "IDAT"),
        fakePng(2, 1, "IDAT"),
        fakePng(2, 0, "tRNS"),
        escl.Page{
            done: false,
            contentType: "image/jpeg",
            data: raw([255, 216, 255, 218, 0, 2]),
            rotate: 0
        },
        escl.Page{
            done: false,
            contentType: "image/png",
            data: raw([137, 80, 78, 71, 13, 10, 26, 10]),
            rotate: 0
        }
    ];
    def wants as list of string init [
        "would be 15728 x 15728 points",
        "is a PNG with transparency",
        "is a PNG with transparency",
        "is an interlaced PNG",
        "is a PNG with transparency",
        "is a JPEG without a frame header",
        "is a PNG without a header"
    ];
    for (def k in 0..len($cases)) {
        def t0 as time.Time init time.now();
        def msg as string init "";
        try {
            build([$cases[$k]], 300);
        } catch (e) {
            $msg = $e.kind + " " + $e.message;
        }
        testing.assertContains($msg, "escl escl: page 1 " + $wants[$k]);
        testing.assertTrue(time.milliseconds(time.sub(time.now(), $t0)) < 1000);
    }
}

func testScanToPdfRefusesBeforeScanning() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    fs.symlink($dir + "/nowhere", $dir + "/link.pdf");
    def s as escl.Scanner init escl.scanner("127.0.0.1:1");
    def msg as string init "";
    try {
        scanToPdf($s, escl.settings(), $dir + "/link.pdf");
    } catch (e) {
        $msg = $e.message;
    }
    # refused before any request: the scanner address is unreachable
    testing.assertContains($msg, "will not overwrite");
    testing.assertFalse(fs.exists($dir + "/nowhere"));
}

/**
 * A PNG with a colour IHDR and then empty chunks of these types.
 *
 * @param types {list of string} the chunk types, in order
 * @return {escl.Page} the page
 */
func pngOf(types as list of string) {
    def p as escl.Page init fakePng(2, 0, $types[0]);
    for (def k in 1..len($types)) {
        def e as bytes init encoding.encode("utf-8", $types[$k]);
        for (def i in 0..4) {
            $p.data[] = 0;
        }
        for (def i in 0..4) {
            $p.data[] = $e[$i];
        }
        for (def i in 0..4) {
            $p.data[] = 0;
        }
    }
    return $p;
}

func testHeaderWalksAreBounded() {
    def many as list of string init [];
    for (def i in 0..65) {
        $many[] = "tEXt";
    }
    $many[] = "IDAT";
    $many[] = "IEND";
    # a JPEG of 200000 empty APP0 segments before its frame header
    def segs as bytes init raw([255, 216]);
    for (def i in 0..200000) {
        $segs[] = 255;
        $segs[] = 224;
        $segs[] = 0;
        $segs[] = 2;
    }
    def cases as list of escl.Page init [
        pngOf($many),
        escl.Page{done: false, contentType: "image/jpeg", data: $segs, rotate: 0},
        pngOf(["IDAT", "tRNS", "IEND"]),
        pngOf(["IDAT", "IHDR", "IEND"]),
        pngOf(["IDAT", "PLTE", "IEND"]),
        pngOf(["tEXt", "IEND"])
    ];
    def wants as list of string init [
        "is a PNG with more than 64 chunks before its image data",
        "is a JPEG with more than 64 segments before its frame header",
        "is a PNG with transparency",
        "is a malformed PNG",
        "is a malformed PNG",
        "is a PNG without image data"
    ];
    for (def k in 0..len($cases)) {
        def t0 as time.Time init time.now();
        def msg as string init "";
        def kind as string init "";
        try {
            build([$cases[$k]], 300);
        } catch (e) {
            $msg = $e.message;
            $kind = $e.kind;
        }
        testing.assertContains($msg, "escl: page 1 " + $wants[$k]);
        # the chunk and segment budgets are reached caps; the rest are format rules
        if ($k < 2) {
            testing.assertEqual($kind, "limit");
        } else {
            testing.assertEqual($kind, "escl");
        }
        testing.assertTrue(time.milliseconds(time.sub(time.now(), $t0)) < 1000);
    }
    # 200000 empty image-data chunks is a flood, refused fast
    def flood as list of string init [];
    for (def i in 0..200000) {
        $flood[] = "IDAT";
    }
    $flood[] = "IEND";
    def floodPage as escl.Page init pngOf($flood);
    def t0 as time.Time init time.now();
    def msg as string init "";
    def kind as string init "";
    try {
        build([$floodPage], 300);
    } catch (e) {
        $msg = $e.message;
        $kind = $e.kind;
    }
    testing.assertContains($msg, "is a PNG of more than 2407 chunks");
    testing.assertEqual($kind, "limit");
    testing.assertTrue(time.milliseconds(time.sub(time.now(), $t0)) < 1000);
    # chunks after the image data, as encoders write them, pass the walk
    testing.assertEqual(imageSize(pngOf(["IDAT", "IDAT", "tEXt", "IEND"]).data, 1).width, 256);
}

func testBeReadsWithinTheImage() {
    testing.assertEqual(be(raw([1, 2, 3, 4, 5]), 0, 4, 1), 16909060);
    testing.assertEqual(be(raw([1, 2, 3, 4, 5]), 3, 2, 1), 1029);
    for (def at in [-1, 2, 4]) {
        def kind as string init "";
        def msg as string init "";
        try {
            be(raw([1, 2, 3, 4, 5]), $at, 4, 7);
        } catch (e) {
            $kind = $e.kind;
            $msg = $e.message;
        }
        testing.assertEqual([$kind, $msg], ["escl", "escl: page 7 is a truncated image"]);
    }
}

func testTruncatedImagesAreRefused() {
    # a PNG and a JPEG whose sizes read; a prefix is refused until it holds
    # the PNG's IEND type or the JPEG's frame width
    def png as bytes init pngOf(["IDAT", "IEND"]).data;
    def jpeg as bytes init raw([
        255,
        216,
        255,
        224,
        0,
        2,
        255,
        192,
        0,
        11,
        8,
        1,
        44,
        2,
        88,
        1,
        1,
        17,
        0
    ]);
    testing.assertEqual(imageSize($png, 1).width, 256);
    testing.assertEqual([imageSize($jpeg, 1).width, imageSize($jpeg, 1).height], [600, 300]);
    def images as list of bytes init [$png, $jpeg];
    def short as list of int init [len($png) - 4, 15];
    for (def k in 0..2) {
        def image as bytes init $images[$k];
        for (def n in 0..$short[$k]) {
            def kind as string init "";
            def msg as string init "";
            try {
                imageSize($image[0..$n], 1);
            } catch (e) {
                $kind = $e.kind;
                $msg = $e.message;
            }
            testing.assertEqual($kind, "escl");
            testing.assertContains($msg, "escl: page 1 ");
        }
    }
}

func testScanToPdfNeedsAWritablePlaceFirst() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    # unreachable: a request would fail with a GET error instead
    def s as escl.Scanner init escl.scanner("127.0.0.1:1");
    def msg as string init "";
    try {
        scanToPdf($s, escl.settings(), $dir + "/typo/out.pdf");
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertContains($msg, "cannot write");
    testing.assertFalse(strings.contains($msg, "GET"));
    # a failed scan leaves no empty file behind; nothing listens there, so
    # the failure is net's NetError
    def kind as string init "";
    try {
        scanToPdf($s, escl.settings(), $dir + "/out.pdf");
    } catch (e) {
        $kind = $e.kind;
    }
    testing.assertEqual($kind, "net");
    testing.assertFalse(fs.exists($dir + "/out.pdf"));
}

func testScanToPdfKeepsPagesItCannotBind() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def status as string init "<scan:ScannerStatus " +
        "xmlns:scan=\"http://schemas.hp.com/imaging/escl/2011/05/03\" " +
        "xmlns:pwg=\"http://www.pwg.org/schemas/2010/12/sm\">" +
        "<pwg:State>Idle</pwg:State></scan:ScannerStatus>";
    def none as bytes;
    def junk as bytes init encoding.encode("utf-8", "not an image");
    def replies as list of bytes init [
        encoding.encode("utf-8", CAPS),
        encoding.encode("utf-8", STATUS),
        encoding.encode("utf-8", "<post/>"),
        imagePage("jpeg", 30, 60).data,
        $junk,
        $none,
        encoding.encode("utf-8", $status),
        $none
    ];
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def t as task of int init spawn {
        return serve($srv, $replies);
    };
    def o as escl.Options;
    $o.timeoutMs = 5000;
    def s as escl.Scanner init escl.scannerWith(httpd.address($srv), $o);
    def st as escl.Settings init escl.settings();
    $st.source = escl.FEEDER;
    $st.resolution = 150;
    def msg as string init "";
    try {
        scanToPdf($s, $st, $dir + "/out.pdf");
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertEqual(task.waitTimeout($t, 10000), 8);
    httpd.shutdown($srv);
    testing.assertContains($msg, "page 2 is not a JPEG or PNG image");
    testing.assertContains($msg, "the 2 scanned page(s) were kept as");
    testing.assertFalse(fs.exists($dir + "/out.pdf"));
    testing.assertEqual(fs.readBytes($dir + "/out-002.jpg"), $junk);
    testing.assertTrue(fs.exists($dir + "/out-001.jpg"));
}

# a scanner's PDF of 200 x 24 black and white pages with the bits of every byte reversed
func garbledPdf(pages as int) {
    def image as bytes init encoding.fromText(
        "base64",
        'JqGSL/IKg5KyCkPlDqG/xf//JWWOU5EgrCoKcw4UuzOdzjlwayY5OMqys+CKiMw6EQuw6CKH' +
            'iOEVDqlEQRUeIbdUXi779CDL8XFIoepdhB/3/++vf69fJd/vrzhcvjvHB1hLyEfH/fHyK7YP' +
            'BcQv///6b+4RBx///S/X7/8lmd//zZ4JJBK4s7j9b/9f9JcIE5HQIEPsRERERERERERER/YP' +
            'H4AIAIA=');
    def kids as string init "";
    def leaves as string init "";
    for (def i in 0..$pages) {
        $kids = $kids + " {$i + 4} 0 R";
        $leaves = $leaves + "{$i + 4} 0 obj << /Type /Page >> endobj\n";
    }
    def text as string init "%PDF-1.4\n1 0 obj << /Pages 2 0 R >> endobj\n" +
        "2 0 obj << /Kids [" + $kids + " ] /Resources << /XObject << /I 3 0 R >> >> >> endobj\n" +
        $leaves;
    $text = $text + "3 0 obj << /Subtype /Image /Width 200 /Height 24 /BitsPerComponent 1 " +
        "/ColorSpace /DeviceGray /Filter /CCITTFaxDecode /DecodeParms << /K -1 /Columns 200 " +
        "/BlackIs1 true >> /Length {len($image)} >> stream\n";
    return binary.join([
        encoding.encode("utf-8", $text),
        $image,
        encoding.encode("utf-8", "\nendstream endobj\nxref\ntrailer << /Root 1 0 R >>\n")
    ]);
}

# scan these transfers in black and white with `reverseBitOrder`: the page count, or the error;
# a `back` other than 0 makes it a duplex job with that `rotateBack`
func scanReversed(transfers as list of bytes, maxPages as int, path as string, back as int) {
    def none as bytes;
    def caps as string init strings.replace(CAPS, "RGB24", "BlackAndWhite1");
    if ($back != 0) {
        $caps = strings.replace(
            $caps,
            "<scan:Adf>",
            "<scan:Adf><scan:AdfOptions><scan:AdfOption>Duplex</scan:AdfOption></scan:AdfOptions>");
    }
    def replies as list of bytes init [
        encoding.encode("utf-8", $caps),
        encoding.encode("utf-8", STATUS),
        encoding.encode("utf-8", "<post/>")
    ];
    for (def body in $transfers) {
        $replies[] = $body;
    }
    $replies[] = $none;
    $replies[] = encoding.encode("utf-8", STATUS);
    $replies[] = $none;
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def t as task of int init spawn {
        return serve($srv, $replies);
    };
    def o as escl.Options;
    $o.timeoutMs = 5000;
    $o.maxPages = $maxPages;
    $o.reverseBitOrder = true;
    # the settings keep the default format, JPEG, which such a scanner refuses for 1-bit pages
    def st as escl.Settings init escl.settings();
    $st.source = escl.FEEDER;
    $st.resolution = 150;
    $st.colorMode = "BlackAndWhite1";
    $st.duplex = $back != 0;
    $st.rotateBack = $back;
    def out as string init "";
    try {
        $out = convert.toString(scanToPdf(escl.scannerWith(httpd.address($srv), $o), $st, $path));
    } catch (e) {
        $out = $e.kind + " " + $e.message;
    }
    testing.assertEqual(task.waitTimeout($t, 10000), len($replies));
    httpd.shutdown($srv);
    return $out;
}

func testScanToPdfRepairsReversedBits() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    # one transfer of two pages, one of one
    testing.assertEqual(scanReversed([garbledPdf(2), garbledPdf(1)], 0, $dir + "/a.pdf", 0), "3");
    def doc as bytes init fs.readBytes($dir + "/a.pdf");
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 96 12]"), 3);
    testing.assertEqual(occurrences($doc, "/Width 200"), 3);
    testing.assertEqual(occurrences($doc, "/CCITTFaxDecode"), 0);
    # back sides are counted by page, not by transfer: the second of three
    testing.assertEqual(
        scanReversed([garbledPdf(2), garbledPdf(1)], 0, $dir + "/turned.pdf", 90),
        "3");
    $doc = fs.readBytes($dir + "/turned.pdf");
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 96 12]"), 2);
    testing.assertEqual(occurrences($doc, "/MediaBox [0 0 12 96]"), 1);
}

func testScanToPdfKeepsThePdfsItCannotRepair() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def other as bytes init encoding.encode("utf-8", "%PDF-1.4\n");
    def msg as string init scanReversed([garbledPdf(1), $other], 0, $dir + "/a.pdf", 0);
    testing.assertContains($msg, "escl escl: the scanner's PDF has");
    testing.assertContains($msg, "2 of the 2 scanned page(s) were kept as");
    testing.assertEqual(fs.readBytes($dir + "/a-001.pdf"), garbledPdf(1));
    testing.assertFalse(fs.exists($dir + "/a.pdf"));
    # the page cap counts the pages in the PDFs too
    $msg = scanReversed([garbledPdf(3)], 2, $dir + "/b.pdf", 0);
    testing.assertContains($msg, "limit escl: the job gave more than 2 pages");
}

/** A reply body the fake answers with HTTP 500. */
def const FAILURE as bytes init encoding.encode("utf-8", "!");

/**
 * Run `scanToPdf` against a fake scanner giving these replies.
 *
 * @param replies {list of bytes} as `serve` takes them
 * @param path {string} the PDF file
 * @return {string} the error message, `""` if it succeeded
 */
func scanAgainst(replies as list of bytes, path as string) {
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def t as task of int init spawn {
        return serve($srv, $replies);
    };
    def o as escl.Options;
    $o.timeoutMs = 5000;
    def st as escl.Settings init escl.settings();
    $st.source = escl.FEEDER;
    $st.resolution = 150;
    def msg as string init "";
    try {
        scanToPdf(escl.scannerWith(httpd.address($srv), $o), $st, $path);
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertEqual(task.waitTimeout($t, 10000), len($replies));
    httpd.shutdown($srv);
    return $msg;
}

func testScanToPdfKeepsThePagesOfAFailedJob() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def one as bytes init imagePage("jpeg", 30, 60).data;
    def none as bytes;
    def msg as string init scanAgainst(
        [
            encoding.encode("utf-8", CAPS),
            encoding.encode("utf-8", STATUS),
            encoding.encode("utf-8", "<post/>"),
            $one,
            $one,
            FAILURE,
            $none
        ],
        $dir + "/out.pdf");
    testing.assertContains($msg, "page 3: HTTP 500");
    testing.assertContains($msg, "2 of the 2 scanned page(s) were kept as");
    testing.assertFalse(fs.exists($dir + "/out.pdf"));
    testing.assertEqual(fs.readBytes($dir + "/out-002.jpg"), $one);
}

# A scanner that goes away in mid-job: the NetError reaches the caller with
# its fields, the failed cancel and the kept pages noted in its message.
func testAScannerThatVanishesIsANetError() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def one as bytes init imagePage("jpeg", 30, 60).data;
    def replies as list of bytes init [
        encoding.encode("utf-8", CAPS),
        encoding.encode("utf-8", STATUS),
        encoding.encode("utf-8", "<post/>"),
        $one
    ];
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def t as task of int init spawn {
        def n as int init serve($srv, $replies);
        httpd.shutdown($srv);
        return $n;
    };
    def o as escl.Options;
    $o.timeoutMs = 5000;
    def st as escl.Settings init escl.settings();
    $st.source = escl.FEEDER;
    $st.resolution = 150;
    def caught as bool init false;
    try {
        scanToPdf(escl.scannerWith(httpd.address($srv), $o), $st, $dir + "/out.pdf");
    } catch (e) {
        $caught = true;
        testing.assertEqual($e.kind, "net");
        def ne as net.NetError init $e;
        testing.assertEqual($ne.reason, "refused");
        testing.assertContains($ne.message, "cancelling the job failed too");
        testing.assertContains($ne.message, "1 of the 1 scanned page(s) were kept as");
    }
    testing.assertTrue($caught);
    testing.assertEqual(task.waitTimeout($t, 10000), 4);
    testing.assertFalse(fs.exists($dir + "/out.pdf"));
    testing.assertEqual(fs.readBytes($dir + "/out-001.jpg"), $one);
}

func testKeptPagesTakeFreeNames() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    fs.writeNew($dir + "/out-002.jpg", "earlier");
    def one as bytes init imagePage("jpeg", 30, 60).data;
    def none as bytes;
    def msg as string init scanAgainst(
        [
            encoding.encode("utf-8", CAPS),
            encoding.encode("utf-8", STATUS),
            encoding.encode("utf-8", "<post/>"),
            $one,
            encoding.encode("utf-8", "not an image"),
            $none,
            encoding.encode("utf-8", STATUS),
            $none
        ],
        $dir + "/out.pdf");
    testing.assertContains($msg, "page 2 is not a JPEG or PNG image");
    testing.assertContains(
        $msg,
        "were kept as \"" + $dir + "/out-2-001.jpg\" to \"" + $dir +
            "/out-2-002.jpg\"");
    testing.assertEqual(fs.readString($dir + "/out-002.jpg"), "earlier");
    testing.assertFalse(fs.exists($dir + "/out-001.jpg"));
    testing.assertEqual(fs.readBytes($dir + "/out-2-001.jpg"), $one);
}

/** An idle scanner's status. */
def const STATUS as string init "<scan:ScannerStatus " +
    "xmlns:scan=\"http://schemas.hp.com/imaging/escl/2011/05/03\" " +
    "xmlns:pwg=\"http://www.pwg.org/schemas/2010/12/sm\">" +
    "<pwg:State>Idle</pwg:State></scan:ScannerStatus>";

func testErrorTextLosesControlsAndBidi() {
    testing.assertEqual(quoted("a\u202eb\u001b[2J\u061cc"), "\"a?b?[2J?c\"");
}

func testAFailedReleaseKeepsTheFirstError() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def sub as string init $dir + "/locked";
    fs.mkdir($sub);
    fs.writeNew($sub + "/out.pdf", "");
    fs.chmod($sub, 365);
    defer fs.chmod($sub, 493);
    def note as string init releaseNote($sub + "/out.pdf");
    testing.assertTrue(strings.startsWith($note, "; cannot remove the empty "));
    testing.assertFalse(strings.contains($note, "escl: "));
}

# A failed job rethrown with the pages kept keeps the escl error's fields.
func testARethrownEsclErrorKeepsItsFields() {
    try {
        failAs("escl: page 3: HTTP 503; 2 of the 2 scanned page(s) were kept", 503, 2000);
        throw Error{kind: "missed", message: "failAs did not throw"};
    } catch (e) {
        testing.assertEqual($e.kind, "escl");
        testing.assertEqual($e.status, 503);
        testing.assertEqual($e.retryAfterMs, 2000);
    }
}

# passOn throws calls whose name a test passes to assertThrows.
func passOnLimit() {
    passOn(Error{kind: "limit", message: "loadImage: 'P1' is too large"}, "page 1: ");
}
func passOnTimeout() {
    passOn(Error{kind: "timeout", message: "slow"}, "page 1: ");
}

# What the pdf module reports in a generic kind keeps that kind: a cap stays
# "limit" (with the page in front), a timeout goes on unchanged, and only the
# module's own kinds are left for build to turn into "escl".
func testPdfErrorsInAGenericKindPassOn() {
    testing.assertThrows("passOnLimit", "limit");
    def msg as string init "";
    try {
        passOnLimit();
    } catch (e) {
        $msg = $e.message;
    }
    testing.assertEqual($msg, "escl: page 1: loadImage: 'P1' is too large");
    testing.assertThrows("passOnTimeout", "timeout");
    def left as bool init true;
    try {
        passOn(Error{kind: "pdf", message: "malformed"}, "page 1: ");
    } catch (e) {
        $left = false;
    }
    testing.assertTrue($left);
}

/**
 * Play a scanner that never sends the page, until the job is cancelled.
 *
 * @param srv {httpd.Server} the server
 * @return {string} the method and path of the request after the page's
 */
func hangingScanner(srv as httpd.Server) {
    serve($srv, [encoding.encode("utf-8", CAPS), encoding.encode("utf-8", "<post/>")]);
    def page as httpd.Request init httpd.accept($srv);
    def next as httpd.Request init httpd.accept($srv);
    def out as string init httpd.method($next) + " " + httpd.path($next);
    httpd.respond($next, 200, "");
    httpd.respond($page, 404, "");
    return $out;
}

# A cancelled task still sends the job's DELETE and gives the name back.
func testACancelledScanToPdfCancelsTheJob() {
    def dir as string init fs.makeTempDir();
    defer fs.removeAll($dir);
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    defer httpd.shutdown($srv);
    def server as task of string init spawn {
        return hangingScanner($srv);
    };
    def st as escl.Settings init escl.settings();
    $st.resolution = 150;
    def path as string init $dir + "/out.pdf";
    def t as task of int init spawn {
        return scanToPdf(escl.scanner(httpd.address($srv)), $st, $path);
    };
    time.sleep(time.fromMilliseconds(500));
    task.cancel($t);
    def kind as string init "";
    try {
        task.wait($t);
    } catch (e) {
        $kind = $e.kind;
    }
    testing.assertEqual($kind, "cancelled");
    testing.assertFalse(fs.exists($path));
    def sent as string init "nothing";
    try {
        $sent = task.waitTimeout($server, 5000);
    } catch (e) {
        task.discard($server);
    }
    testing.assertEqual($sent, "DELETE /eSCL/ScanJobs/1");
}
