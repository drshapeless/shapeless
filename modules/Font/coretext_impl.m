#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#include <common.h>
#include <math.h>
#include <string.h>

// CoreText backend for the Font module. The Jai side owns the glyph
// cache and the GPU arena; this file owns CTFont/CTTypesetter/CTLine
// and rasterizes single glyphs into caller-provided memory.

typedef struct Font_Metrics {
    float ascent;
    float descent;
    float leading;
    float monospace_advance;
} Font_Metrics;

// One glyph in a shaped line, filled by coretext_line_get_glyphs.
typedef struct Shaped_Glyph {
    void *font;      // CTFontRef, borrowed from the line
    float x;         // pen position, points, y up from baseline
    float y;
    u16   glyph;
    bool  is_color;
    u8    _padding;
    u32   _padding1;
} Shaped_Glyph;

static CTFontRef base_font; // current face, borrowed from style_fonts
static CTFontRef style_fonts[4]; // indexed by Font_Style bits
static u8 current_style;
static CFDictionaryRef font_attributes;
static CGColorSpaceRef color_space_gray;
static CGColorSpaceRef color_space_rgb;
static float current_font_size;

static void rebuild_font_attributes(void) {
    CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(
        NULL, 1, &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(attrs, kCTFontAttributeName, base_font);
    if (font_attributes) CFRelease(font_attributes);
    font_attributes = attrs;
}

static CFStringRef to_cf_string(string s) {
    return CFStringCreateWithBytes(NULL, (const UInt8 *)s.data, s.count,
                                   kCFStringEncodingUTF8, false);
}

bool coretext_init(string base_font_name, float default_font_size,
               Array_View fallbacks) {
    CFMutableArrayRef descriptors = CFArrayCreateMutable(
        NULL, fallbacks.count, &kCFTypeArrayCallBacks);

    string *fallback_names = (string *)fallbacks.data;
    for (s64 i = 0; i < fallbacks.count; i++) {
        CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(
            NULL, 1, &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
        CFStringRef name = to_cf_string(fallback_names[i]);
        CFDictionarySetValue(attrs, kCTFontNameAttribute, name);
        CFRelease(name);

        CTFontDescriptorRef desc =
            CTFontDescriptorCreateWithAttributes(attrs);
        CFArrayAppendValue(descriptors, desc);
        CFRelease(desc);
        CFRelease(attrs);
    }

    CFMutableDictionaryRef primary_attrs = CFDictionaryCreateMutable(
        NULL, 2, &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks);
    CFStringRef primary_name = to_cf_string(base_font_name);
    CFDictionarySetValue(primary_attrs, kCTFontNameAttribute, primary_name);
    CFRelease(primary_name);
    if (fallbacks.count > 0) {
        CFDictionarySetValue(primary_attrs, kCTFontCascadeListAttribute,
                             descriptors);
    }
    CFRelease(descriptors);

    CTFontDescriptorRef primary_desc =
        CTFontDescriptorCreateWithAttributes(primary_attrs);
    CFRelease(primary_attrs);

    base_font = CTFontCreateWithFontDescriptor(primary_desc,
                                               default_font_size, NULL);
    CFRelease(primary_desc);
    if (!base_font) return false;
    current_font_size = default_font_size;
    style_fonts[0] = base_font;
    current_style = 0;

    color_space_gray = CGColorSpaceCreateDeviceGray();
    color_space_rgb  = CGColorSpaceCreateDeviceRGB();

    rebuild_font_attributes();

    return true;
}

void coretext_deinit(void) {
    for (int i = 0; i < 4; i++) {
        if (style_fonts[i]) CFRelease(style_fonts[i]);
        style_fonts[i] = NULL;
    }
    base_font = NULL;
    CFRelease(font_attributes);
    CFRelease(color_space_gray);
    CFRelease(color_space_rgb);
    font_attributes = NULL;
}

void coretext_set_size(float font_size) {
    if (font_size > 64.0f) font_size = 64.0f;
    current_font_size = font_size;

    for (int i = 0; i < 4; i++) {
        if (!style_fonts[i]) continue;
        CTFontRef old_font = style_fonts[i];
        style_fonts[i] = CTFontCreateCopyWithAttributes(old_font, font_size,
                                                        NULL, NULL);
        CFRelease(old_font);
    }
    base_font = style_fonts[current_style]
                    ? style_fonts[current_style]
                    : style_fonts[0];

    rebuild_font_attributes();
}

// style is Font_Style bits: 1 = italic, 2 = bold. Variants are
// created lazily from the regular face and kept for the session,
// so glyph cache keys (font pointer) stay stable per face.
void coretext_set_style(u8 style) {
    style &= 3;
    if (style == current_style) return;
    current_style = style;

    if (style != 0 && !style_fonts[style]) {
        CTFontSymbolicTraits traits = 0;
        if (style & 1) traits |= kCTFontTraitItalic;
        if (style & 2) traits |= kCTFontTraitBold;
        style_fonts[style] = CTFontCreateCopyWithSymbolicTraits(
            style_fonts[0], current_font_size, NULL, traits, traits);
    }

    // A face the font does not have falls back to regular.
    base_font = style_fonts[style] ? style_fonts[style] : style_fonts[0];
    rebuild_font_attributes();
}

float coretext_current_size(void) {
    return current_font_size;
}

void coretext_get_metrics(Font_Metrics *metrics) {
    metrics->ascent  = (float)CTFontGetAscent(base_font);
    metrics->descent = (float)CTFontGetDescent(base_font);
    metrics->leading = (float)CTFontGetLeading(base_font);

    // Advance of 'M' as the monospace advance; 0 if it does not match
    // 'i', i.e. the font is not monospace.
    UniChar chars[2] = { 'M', 'i' };
    CGGlyph glyphs[2];
    CGSize advances[2];
    if (CTFontGetGlyphsForCharacters(base_font, chars, glyphs, 2)) {
        CTFontGetAdvancesForGlyphs(base_font, kCTFontOrientationHorizontal,
                                   glyphs, advances, 2);
        metrics->monospace_advance =
            advances[0].width == advances[1].width
                ? (float)advances[0].width : 0.0f;
    } else {
        metrics->monospace_advance = 0.0f;
    }
}

// Typesetter over one text. Handle is CTTypesetterRef.
void *coretext_create_typesetter(string text) {
    CFStringRef cf_text = to_cf_string(text);
    CFAttributedStringRef attr_str =
        CFAttributedStringCreate(NULL, cf_text, font_attributes);
    CFRelease(cf_text);
    if (!attr_str) return NULL;

    CTTypesetterRef typesetter =
        CTTypesetterCreateWithAttributedString(attr_str);
    CFRelease(attr_str);
    return (void *)typesetter;
}

void coretext_destroy_typesetter(void *typesetter) {
    CFRelease((CTTypesetterRef)typesetter);
}

// Byte count of the next visual line starting at start, or <= 0.
s64 coretext_suggest_line_break(void *typesetter, s64 start, float width) {
    return CTTypesetterSuggestLineBreak((CTTypesetterRef)typesetter,
                                        start, width);
}

// Handle is CTLineRef. Caller destroys with coretext_destroy_line.
void *coretext_create_line(void *typesetter, s64 start, s64 count,
                       float *width) {
    CFRange range = CFRangeMake(start, count);
    CTLineRef line = CTTypesetterCreateLine((CTTypesetterRef)typesetter,
                                           range);
    if (width) {
        *width = (float)CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    }
    return (void *)line;
}

void coretext_destroy_line(void *line) {
    CFRelease((CTLineRef)line);
}

s64 coretext_line_glyph_count(void *line) {
    return CTLineGetGlyphCount((CTLineRef)line);
}

// Fill out[0..capacity) with the line's glyphs in visual order.
// Returns the glyph count. Font pointers are borrowed from the line
// and only valid while the line lives.
s64 coretext_line_get_glyphs(void *line, Shaped_Glyph *out, s64 capacity) {
    CFArrayRef runs = CTLineGetGlyphRuns((CTLineRef)line);
    CFIndex run_count = CFArrayGetCount(runs);
    s64 written = 0;

    for (CFIndex r = 0; r < run_count; r++) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, r);
        CFIndex glyph_count = CTRunGetGlyphCount(run);
        if (glyph_count == 0) continue;

        CFDictionaryRef run_attributes = CTRunGetAttributes(run);
        CTFontRef run_font = (CTFontRef)CFDictionaryGetValue(
            run_attributes, kCTFontAttributeName);

        bool is_color = false;
        if (run_font) {
            CFStringRef font_name = CTFontCopyPostScriptName(run_font);
            if (font_name) {
                is_color = CFStringCompare(font_name,
                                           CFSTR("AppleColorEmoji"), 0)
                           == kCFCompareEqualTo;
                CFRelease(font_name);
            }
        }

        // Runs are usually short; stack buffers with a heap fallback
        // would complicate this, so cap by capacity and read in place
        // through CTRun's direct pointers when available.
        const CGGlyph *glyphs = CTRunGetGlyphsPtr(run);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        CGGlyph glyph_buffer[256];
        CGPoint position_buffer[256];

        for (CFIndex base = 0; base < glyph_count; base += 256) {
            CFIndex chunk = glyph_count - base;
            if (chunk > 256) chunk = 256;
            const CGGlyph *chunk_glyphs = glyphs;
            const CGPoint *chunk_positions = positions;
            if (!glyphs) {
                CTRunGetGlyphs(run, CFRangeMake(base, chunk), glyph_buffer);
                chunk_glyphs = glyph_buffer;
            } else {
                chunk_glyphs = glyphs + base;
            }
            if (!positions) {
                CTRunGetPositions(run, CFRangeMake(base, chunk),
                                  position_buffer);
                chunk_positions = position_buffer;
            } else {
                chunk_positions = positions + base;
            }

            for (CFIndex i = 0; i < chunk && written < capacity; i++) {
                Shaped_Glyph *g = &out[written++];
                g->font     = (void *)run_font;
                g->x        = (float)chunk_positions[i].x;
                g->y        = (float)chunk_positions[i].y;
                g->glyph    = chunk_glyphs[i];
                g->is_color = is_color;
            }
        }
    }

    return written;
}

// Bitmap bounds of one glyph at the font's current size.
// bitmap_offset is pen position to bitmap top-left, y down.
void coretext_glyph_bounds(void *font, u16 glyph, s32x2 *bitmap_offset,
                       u32x2 *extent) {
    CGGlyph cg_glyph = glyph;
    CGRect rect;
    CTFontGetBoundingRectsForGlyphs((CTFontRef)font,
                                    kCTFontOrientationHorizontal,
                                    &cg_glyph, &rect, 1);

    double left   = floor(rect.origin.x);
    double bottom = floor(rect.origin.y);
    double right  = ceil(rect.origin.x + rect.size.width);
    double top    = ceil(rect.origin.y + rect.size.height);

    bitmap_offset->x = (s32)left;
    bitmap_offset->y = (s32)top;
    extent->x = (u32)(right - left);
    extent->y = (u32)(top - bottom);
}

// Rasterize one glyph into ptr, which must hold extent.x * extent.y
// bytes (alpha) or * 4 bytes (color, premultiplied BGRA8).
// extent/bitmap_offset must come from coretext_glyph_bounds.
void coretext_rasterize_glyph(void *font, u16 glyph, void *ptr,
                          u32x2 extent, s32x2 bitmap_offset, bool is_color) {
    CGGlyph cg_glyph = glyph;
    // Point is the pen position in bitmap space, y up: bitmap top is
    // bitmap_offset.y above the baseline, so the baseline sits at
    // extent.y - bitmap_offset.y from the bottom.
    CGPoint point = CGPointMake(-bitmap_offset.x,
                                (double)extent.y - bitmap_offset.y);

    CGContextRef ctx;
    if (is_color) {
        memset(ptr, 0, (size_t)extent.x * extent.y * 4);
        ctx = CGBitmapContextCreate(
            ptr, extent.x, extent.y, 8, extent.x * 4, color_space_rgb,
            (CGBitmapInfo)(kCGImageAlphaPremultipliedFirst |
                           kCGBitmapByteOrder32Little));
    } else {
        memset(ptr, 0, (size_t)extent.x * extent.y);
        ctx = CGBitmapContextCreate(
            ptr, extent.x, extent.y, 8, extent.x, color_space_gray,
            (CGBitmapInfo)kCGImageAlphaOnly);
    }

    CTFontDrawGlyphs((CTFontRef)font, &cg_glyph, &point, 1, ctx);
    CGContextRelease(ctx);
}
