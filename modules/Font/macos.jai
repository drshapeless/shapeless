// CoreText backend. coretext_impl.m owns CTFont/CTTypesetter/CTLine;
// this file owns the glyph cache and turns shaped lines into draws.

init_font :: (base_font_name := "Hack", default_font_size: float = 18, fallbacks: [] string = .[]) {
    // Pre-size the glyph cache here, under the heap context:
    // Table remembers the allocator on first resize, and later
    // load_glyph adds happen under temp (get_draws).
    table_resize(*glyphs, 4096);
    init_glyph_arena();
    coretext_init(base_font_name, default_font_size, fallbacks);
}

deinit_font :: () {
    coretext_deinit();
    deinit_glyph_arena();
}

set_font_size :: (font_size: float) {
    coretext_set_size(font_size);
}

set_font_style :: (style: Font_Style) {
    coretext_set_style(style);
}

font_metrics :: () -> Font_Metrics {
    metrics: Font_Metrics;
    coretext_get_metrics(*metrics);
    return metrics;
}

// start_location and Line.start/count are byte offsets into text,
// as the cross-platform interface promises. CoreText indices are
// UTF-16 code units, so convert at this boundary; the two only
// agree for ASCII.
get_visual_lines :: (text: string, target_width: u32, start_location := 0) -> [] Line {
    lines: [..] Line;

    typesetter := coretext_create_typesetter(text);
    defer coretext_destroy_typesetter(typesetter);

    cursor := byte_offset_to_utf16(text, start_location);
    byte_cursor := start_location;
    while byte_cursor < text.count {
        count := coretext_suggest_line_break(typesetter, cursor, xx target_width);
        if count <= 0 break;

        byte_count := utf16_count_to_byte_count(text, byte_cursor, count);

        width: float;
        handle := coretext_create_line(typesetter, cursor, count, *width);
        array_add(*lines, Line.{handle = handle, start = byte_cursor, count = byte_count, width = width});

        cursor += count;
        byte_cursor += byte_count;
    }

    return lines;
}

destroy_line :: (line: Line) {
    coretext_destroy_line(line.handle);
}

get_draws :: (line: Line, origin: s32x2) -> [] Glyph_Draw, advance: s32x2 {
    draws: [..] Glyph_Draw;

    metrics := font_metrics();
    cursor := origin;
    cursor.y += xx ceil(metrics.ascent);

    glyph_count := coretext_line_glyph_count(line.handle);
    shaped := NewArray(glyph_count, Shaped_Glyph);
    defer array_free(shaped);
    coretext_line_get_glyphs(line.handle, shaped.data, glyph_count);

    for shaped_glyph: shaped {
        glyph := load_glyph(shaped_glyph.font, shaped_glyph.glyph, shaped_glyph.is_color);
        if !glyph.data continue;

        draw: Glyph_Draw;
        draw.data     = glyph.data;
        draw.extent   = glyph.extent;
        draw.is_color = glyph.is_color;
        draw.origin.x = cursor.x + cast(s32) floor(shaped_glyph.x) + glyph.bitmap_offset.x;
        draw.origin.y = cursor.y - cast(s32) floor(shaped_glyph.y) - glyph.bitmap_offset.y;
        array_add(*draws, draw);
    }

    advance := s32x2.{
        x = cast(s32) ceil(line.width),
        y = cast(s32) ceil(metrics.ascent + metrics.descent + metrics.leading),
    };

    return draws, advance;
}

#scope_module

// UTF-8 to UTF-16 index conversion. Assumes valid UTF-8; a 4-byte
// sequence is a surrogate pair (2 UTF-16 units), everything else 1.
byte_offset_to_utf16 :: (text: string, byte_offset: s64) -> s64 {
    utf16: s64 = 0;
    i: s64 = 0;
    while i < byte_offset && i < text.count {
        length := utf8_sequence_length(text[i]);
        utf16 += ifx length == 4 then 2 else 1;
        i += length;
    }
    return utf16;
}

// Byte count of the next utf16_count UTF-16 units starting at
// byte_start. A line break never splits a surrogate pair, so this
// lands on a character boundary.
utf16_count_to_byte_count :: (text: string, byte_start: s64, utf16_count: s64) -> s64 {
    utf16: s64 = 0;
    i := byte_start;
    while i < text.count && utf16 < utf16_count {
        length := utf8_sequence_length(text[i]);
        utf16 += ifx length == 4 then 2 else 1;
        i += length;
    }
    return i - byte_start;
}

utf8_sequence_length :: (first: u8) -> s64 {
    if first < 0x80 return 1;
    if first < 0xE0 return 2;
    if first < 0xF0 return 3;
    return 4;
}

Shaped_Glyph :: struct {
    font:     *void;
    x:        float;
    y:        float;
    glyph:    u16;
    is_color: bool;
    _padding: u8;
    _padding1: u32;
}

Glyph_Key :: struct {
    font:  *void;
    size:  float;
    glyph: u16;
}

compare_glyph_key :: (a: Glyph_Key, b: Glyph_Key) -> bool {
    return a.font == b.font && a.size == b.size && a.glyph == b.glyph;
}

hash_glyph_key :: (k: Glyph_Key) -> u32 {
    return cast,trunc(u32) fnv1a_hash(*k, size_of(Glyph_Key));
}

glyphs: Table(Glyph_Key, Glyph, given_hash_function = hash_glyph_key, given_compare_function = compare_glyph_key);

load_glyph :: (font: *void, glyph_index: u16, is_color: bool) -> Glyph {
    key := Glyph_Key.{font = font, size = coretext_current_size(), glyph = glyph_index};

    ok, glyph := table_find(*glyphs, key);
    if ok return glyph;
    generation := glyph_arena_generation;

    bitmap_offset: s32x2;
    extent: u32x2;
    coretext_glyph_bounds(font, glyph_index, *bitmap_offset, *extent);

    glyph = .{
        extent        = extent,
        bitmap_offset = bitmap_offset,
        is_color      = is_color,
    };

    if extent.x > 0 && extent.y > 0 {
        bytes_per_pixel := ifx is_color then 4 else 1;
        size := cast(s64) extent.x * cast(s64) extent.y * bytes_per_pixel;

        allocation := acquire_glyph_memory(size);

        coretext_rasterize_glyph(font, glyph_index, allocation.cpu, extent, bitmap_offset, is_color);
        glyph.data = allocation.gpu;
    }

    if generation != glyph_arena_generation table_reset(*glyphs);
    table_add(*glyphs, key, glyph);
    return glyph;
}

Coretext_Impl :: #library,no_dll "coretext_impl";
CoreText :: #library,system,link_always "CoreText";
CoreGraphics :: #library,system,link_always "CoreGraphics";

coretext_init :: (base_font_name: string, default_font_size: float, fallbacks: [] string) -> bool #c_call #foreign Coretext_Impl;
coretext_deinit :: () -> void #c_call #foreign Coretext_Impl;
coretext_set_size :: (font_size: float) -> void #c_call #foreign Coretext_Impl;
coretext_set_style :: (style: Font_Style) -> void #c_call #foreign Coretext_Impl;
coretext_current_size :: () -> float #c_call #foreign Coretext_Impl;
coretext_get_metrics :: (metrics: *Font_Metrics) -> void #c_call #foreign Coretext_Impl;
coretext_create_typesetter :: (text: string) -> *void #c_call #foreign Coretext_Impl;
coretext_destroy_typesetter :: (typesetter: *void) -> void #c_call #foreign Coretext_Impl;
coretext_suggest_line_break :: (typesetter: *void, start: s64, width: float) -> s64 #c_call #foreign Coretext_Impl;
coretext_create_line :: (typesetter: *void, start: s64, count: s64, width: *float) -> *void #c_call #foreign Coretext_Impl;
coretext_destroy_line :: (line: *void) -> void #c_call #foreign Coretext_Impl;
coretext_line_glyph_count :: (line: *void) -> s64 #c_call #foreign Coretext_Impl;
coretext_line_get_glyphs :: (line: *void, out: *Shaped_Glyph, capacity: s64) -> s64 #c_call #foreign Coretext_Impl;
coretext_glyph_bounds :: (font: *void, glyph: u16, bitmap_offset: *s32x2, extent: *u32x2) -> void #c_call #foreign Coretext_Impl;
coretext_rasterize_glyph :: (font: *void, glyph: u16, ptr: *void, extent: u32x2, bitmap_offset: s32x2, is_color: bool) -> void #c_call #foreign Coretext_Impl;

#import "Basic";
#import "Math";
#import "Hash_Table";
#import "Hash";
