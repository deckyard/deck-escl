# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * How much of a scanned page is dark, to tell blank pages apart when the
 * scanner does not. It only measures: which share counts as blank, and what
 * to do with such a page, is the program's choice.
 *
 * @module ink
 */
use convert;
use images;
use math;

import "./escl.j" as escl;

# The page is scaled down by this much before its darkness is added up. A
# single dark pixel is still 4 of 255 levels; much smaller images lose it.
def const SHRINK as int init 8;

/**
 * Throw an error of kind "escl".
 *
 * @param message {string} what went wrong
 * @throws {Error} kind "escl"
 */
func fail(message as string) {
    throw escl.EsclError{kind: "escl", message: "escl: " + $message, status: 0, retryAfterMs: -1};
}

/**
 * The share of a JPEG or PNG page that is dark, inside a margin: an estimate,
 * exact for an all-white and an all-black page, else within about a fifth of
 * the true share.
 *
 * @param page {escl.Page} the page
 * @param margin {float} the part of the width and height left out at each edge, 0.0 to below 0.5;
 *   scanned edges often show a shadow or punch holes
 * @param level {int} a pixel with a luminance below this is dark, 1 to 255; 128 suits text
 * @return {float} 0.0 (none dark) to 1.0
 * @throws {Error} kind "escl" for an argument out of range or a page that is no JPEG or PNG image
 *   (a PDF page); kind "limit" past the pixel cap of `images.decode` (64 million)
 * @example
 *   def blank as bool init ink.coverage($page, 0.05, 128) < 0.001;
 */
export func coverage(page as escl.Page, margin as float, level as int) as float {
    if (not ($margin >= 0.0 and $margin < 0.5)) {
        fail("the margin must be 0.0 to below 0.5, got {$margin}");
    }
    if ($level < 1 or $level > 255) {
        fail("the level must be 1 to 255, got {$level}");
    }
    def ext as string init escl.pageExtension($page);
    if ($ext != "jpg" and $ext != "png") {
        fail("ink is measured on JPEG and PNG pages, got a page of type ." + $ext);
    }
    def img as images.Image;
    try {
        $img = images.decode($page.data);
    } catch (e) {
        if ($e.kind == "limit") {
            throw $e;
        }
        fail("the page is not a readable image: " + $e.message);
    }
    def w as int init images.width($img);
    def h as int init images.height($img);
    def left as int init math.trunc(convert.toFloat($w) * $margin);
    def top as int init math.trunc(convert.toFloat($h) * $margin);
    if ($left > 0 or $top > 0) {
        $w = $w - 2 * $left;
        $h = $h - 2 * $top;
        $img = images.crop($img, $left, $top, $w, $h);
    }
    $w = math.max(1, $w // SHRINK);
    $h = math.max(1, $h // SHRINK);
    def pixels as bytes init images.pixels(images.resize(images.threshold($img, $level), $w, $h));
    def dark as int init 0;
    # RGBA; after threshold the three colours are the same
    for (def i in 0..$w * $h) {
        $dark = $dark + 255 - $pixels[$i * 4];
    }
    return convert.toFloat($dark) / (255.0 * convert.toFloat($w * $h));
}
