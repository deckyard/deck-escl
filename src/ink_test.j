# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * White-box tests for ink: jennifer test src/ink_test.j
 */
use testing;

/**
 * A white image, 1240 x 1754 (A4 at 150 dpi).
 *
 * @return {images.Image} the image
 */
func paper() {
    return images.create(1240, 1754, images.rgb(255, 255, 255));
}

/**
 * A page of this image.
 *
 * @param format {string} `jpeg` or `png`
 * @param img {images.Image} the image
 * @return {escl.Page} the page
 */
func pageOf(format as string, img as images.Image) {
    return escl.Page{
        done: false,
        contentType: "image/" + $format,
        data: images.encode($format, $img),
        rotate: 0
    };
}

func testBlankAndBlackAreExact() {
    for (def format in ["png", "jpeg"]) {
        testing.assertEqual(coverage(pageOf($format, paper()), 0.0, 128), 0.0);
        def black as images.Image init images.create(1240, 1754, images.rgb(0, 0, 0));
        testing.assertEqual(coverage(pageOf($format, $black), 0.05, 128), 1.0);
    }
}

func testAFewLinesAreMeasured() {
    # 40 strokes of 3 x 400 pixels: 48000 of 2174960, 2.2 %
    def img as images.Image init paper();
    for (def i in 0..40) {
        $img = images.fill($img, 200, 200 + $i * 30, 400, 3, images.rgb(20, 20, 20));
    }
    def got as float init coverage(pageOf("png", $img), 0.0, 128);
    testing.assertTrue($got > 0.0176 and $got < 0.0265);
}

func testASingleDotIsNotLost() {
    def img as images.Image init images.fill(paper(), 600, 800, 3, 3, images.rgb(0, 0, 0));
    testing.assertTrue(coverage(pageOf("png", $img), 0.0, 128) > 0.0);
}

func testTheMarginIsLeftOut() {
    # a shadow along the left edge, 30 pixels wide (2.4 % of the width)
    def img as images.Image init images.fill(paper(), 0, 0, 30, 1754, images.rgb(0, 0, 0));
    testing.assertTrue(coverage(pageOf("png", $img), 0.0, 128) > 0.02);
    testing.assertEqual(coverage(pageOf("png", $img), 0.05, 128), 0.0);
}

func testTheLevelDecidesWhatIsDark() {
    def grey as images.Image init images.create(400, 400, images.rgb(200, 200, 200));
    testing.assertEqual(coverage(pageOf("png", $grey), 0.0, 128), 0.0);
    testing.assertEqual(coverage(pageOf("png", $grey), 0.0, 220), 1.0);
}

func testATinyPage() {
    def dot as images.Image init images.create(3, 3, images.rgb(0, 0, 0));
    testing.assertEqual(coverage(pageOf("png", $dot), 0.0, 128), 1.0);
}

func testRefusals() {
    def good as escl.Page init pageOf("png", paper());
    for (def margin in [-0.1, 0.5]) {
        testing.assertThrowsArgs("coverage", [$good, $margin, 128], "escl");
    }
    for (def level in [0, 256]) {
        testing.assertThrowsArgs("coverage", [$good, 0.0, $level], "escl");
    }
    def pdf as escl.Page init $good;
    $pdf.contentType = "application/pdf";
    testing.assertThrowsArgs("coverage", [$pdf, 0.0, 128], "escl");
    def broken as escl.Page init $good;
    $broken.data = $broken.data[..40];
    testing.assertThrowsArgs("coverage", [$broken, 0.0, 128], "escl");
}
