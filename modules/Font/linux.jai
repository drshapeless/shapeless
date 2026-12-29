// Linux backend: fontconfig for discovery/fallback, kb_text_shape
// for segmentation/shaping, stb_truetype for outline rasterization,
// stb_image + own CBDT reader for color emoji.

init_font :: (base_font_name := "Hack", default_font_size: float = 18, fallbacks: [] string = .[]) {
    // Pre-size the glyph cache here, under the heap context:
    // Table remembers the allocator on first resize, and later
    // load_glyph adds happen under temp (get_draws). Without
    // this the cache would live in temp and dangle.
    table_resize(*glyphs, 4096);
    init_glyph_arena();
    assert(FcInit() != 0, "Failed to init fontconfig");
    fc_config = FcInitLoadConfigAndFonts();
    font_size = default_font_size;
    font_style = 0;

    for style_index: 0..3 {
        style: Font_Style = xx style_index;
        base_faces[style_index] = load_face(base_font_name, style);
    }
    for fallbacks {
        face := load_face(it, 0);
        if face array_add(*fallback_faces, face);
    }
    emoji_face = load_face("Noto Color Emoji", 0);
    rebuild_shape_context();
}

deinit_font :: () {
    if shape_context kbts_DestroyShapeContext(shape_context);
    deinit_glyph_arena();
}

set_font_size :: (size: float) {
    font_size = size;
}

set_font_style :: (style: Font_Style) {
    if style == font_style return;
    font_style = style;
    rebuild_shape_context();
}

font_metrics :: () -> Font_Metrics {
    face := base_faces[cast(s64) font_style];
    scale := stbtt_ScaleForMappingEmToPixels(*face.stb, font_size);
    ascent, descent, line_gap: s32;
    stbtt_GetFontVMetrics(*face.stb, *ascent, *descent, *line_gap);
    metrics: Font_Metrics;
    metrics.ascent = xx ascent * scale;
    metrics.descent = xx -descent * scale;
    metrics.leading = xx line_gap * scale;
    advance, bearing: s32;
    stbtt_GetCodepointHMetrics(*face.stb, 77, *advance, *bearing);
    metrics.monospace_advance = xx advance * scale;
    return metrics;
}

get_visual_lines :: (text: string, target_width: u32, start_location := 0) -> [] Line {
    lines: [..] Line;
    if start_location >= text.count return lines;

    segment := string.{count = text.count - start_location,
                        data = text.data + start_location};

    // Soft line-break opportunities from kb's UAX #14 breaker:
    // flags[byte] has LINE_SOFT where a new line may start
    // (after a space, hyphen, slash, ...). Run flags alone are
    // not enough; a whole line is usually one run.
    break_flags: [..] kbts_break_flags;
    break_flags.allocator = temp;
    array_resize(*break_flags, segment.count + 1);
    break_count: s32;
    flag_count: s32;
    kbts_BreakEntireStringUtf8(
        xx kbts_direction_enum.DONT_KNOW,
        xx kbts_japanese_line_break_style_enum.NORMAL, 0,
        segment.data, xx segment.count,
        null, 0, *break_count,
        break_flags.data, xx break_flags.count, *flag_count);

    kbts_ShapeBegin(shape_context, xx kbts_direction_enum.DONT_KNOW, xx kbts_language_enum.DONT_KNOW);
    kbts_ShapeUtf8(shape_context, segment.data, xx segment.count,
                   xx kbts_user_id_generation_mode_enum.CODEPOINT_INDEX);
    kbts_ShapeEnd(shape_context);

    // Glyphs carry a codepoint index; map it to byte offsets
    // so Line start/count are bytes into the original text.
    // count excludes the newline of a hard break.
    byte_offsets: [..] s64;
    byte_offsets.allocator = temp;
    for 0..segment.count - 1 {
        if segment.data[it] & 0xC0 != 0x80 array_add(*byte_offsets, it);
    }
    array_add(*byte_offsets, segment.count);

    // Collect every glyph first; wrapping is a second pass so
    // a soft break can move the tail to the next line.
    Collected :: struct {
        face: *Face;
        glyph: u16;
        offset_x: float;
        offset_y: float;
        advance: float;
        byte: s64;      // into original text
        next: s64;
        codepoint: u32;
        soft_before: bool;
    }
    collected: [..] Collected;
    collected.allocator = temp;
    run: kbts_run;
    while kbts_ShapeRun(shape_context, *run) != 0 {
        face := cast(*Face) run.Font.UserData;
        scale := font_size / xx face.upem;
        glyph: *kbts_glyph;
        while kbts_GlyphIteratorNext(*run.Glyphs, *glyph) != 0 {
            segment_byte := byte_offsets[glyph.UserIdOrCodepointIndex];
            array_add(*collected, Collected.{
                face = face, glyph = glyph.Id,
                offset_x = xx glyph.OffsetX * scale,
                offset_y = xx glyph.OffsetY * scale,
                advance = xx glyph.AdvanceX * scale,
                byte = start_location + segment_byte,
                next = start_location
                    + byte_offsets[glyph.UserIdOrCodepointIndex + 1],
                codepoint = glyph.Codepoint,
                soft_before = segment_byte < break_flags.count &&
                    break_flags[segment_byte]
                        & xx kbts_break_flags_enum.LINE_SOFT != 0,
            });
        }
    }

    shaped := New(Shaped_Line);
    x: float = 0;
    trimmed_x: float = 0; // x without trailing spaces
    line_start := start_location;
    line_end := start_location; // byte after last non-newline glyph

    // Last soft-break opportunity in the current line: glyph
    // index where the next line would start, its byte and x,
    // and the width trimmed of the trailing space. The space
    // stays in count (CoreText breaks after it) but not width.
    opp_index := -1;
    opp_byte: s64;
    opp_x: float;
    opp_width: float;


    for collected {
        if it.soft_before && shaped.glyphs.count > 0 &&
           trimmed_x > 0 {
            opp_index = shaped.glyphs.count;
            opp_byte = it.byte;
            opp_x = x;
            opp_width = trimmed_x;
        }
        // Overflow: prefer the last soft break; a long word
        // with no opportunity breaks anywhere.
        // A trailing space never triggers the wrap; it stays
        // in count, out of width, and the next word breaks.
        while target_width > 0 && x > 0 &&
              it.codepoint != #char " " &&
              it.codepoint != #char "\t" &&
              x + it.advance > xx target_width {
            x_before := x;
            if opp_index > 0 {
                tail: [..] Shaped_Glyph;
                for opp_index..shaped.glyphs.count - 1 {
                    tail_glyph := shaped.glyphs[it];
                    tail_glyph.x -= opp_x;
                    array_add(*tail, tail_glyph);
                }
                shaped.glyphs.count = opp_index;
                shaped.advance = opp_x;
                tail_end := line_end;
                line_end = opp_byte;
                array_add(*lines, Line.{handle = shaped,
                    start = line_start, count = line_end - line_start,
                    width = opp_width});
                shaped = New(Shaped_Line);
                x = 0;
                trimmed_x = 0;
                opp_index = -1;
                shaped.glyphs = tail;
                x = x_before - opp_x;
                trimmed_x = x;
                line_start = opp_byte;
                line_end = tail_end;
                // Opportunities inside the tail: rescan is not
                // possible without byte info, so the next soft
                // break comes from glyphs still to come. A tail
                // longer than the width breaks anywhere.
                opp_index = -1;
            } else {
                shaped.advance = x_before;
                array_add(*lines, Line.{handle = shaped,
                    start = line_start, count = line_end - line_start,
                    width = trimmed_x});
                shaped = New(Shaped_Line);
                x = 0;
                trimmed_x = 0;
                opp_index = -1;
                line_start = it.byte;
                line_end = it.byte;
            }
        }
        array_add(*shaped.glyphs, Shaped_Glyph.{
            face = it.face, glyph = it.glyph,
            x = x + it.offset_x, y = it.offset_y});
        x += it.advance;
        if it.codepoint != #char " " && it.codepoint != #char "\t" {
            trimmed_x = x;
        }
        if it.codepoint != #char "\n" && it.codepoint != #char "\r" {
            line_end = it.next;
        }
        if it.codepoint == #char "\n" {
            shaped.advance = x;
            array_add(*lines, Line.{handle = shaped,
                start = line_start, count = line_end - line_start,
                width = x});
            shaped = New(Shaped_Line);
            x = 0;
            trimmed_x = 0;
            opp_index = -1;
            line_start = it.next;
            line_end = it.next;
        }
    }
    if shaped.glyphs.count > 0 || lines.count == 0 {
        shaped.advance = x;
        array_add(*lines, Line.{handle = shaped,
            start = line_start, count = line_end - line_start,
            width = trimmed_x});
    } else {
        free(shaped);
    }
    return lines;
}
destroy_line :: (line: Line) {
    shaped := cast(*Shaped_Line) line.handle;
    array_free(shaped.glyphs);
    free(shaped);
}

get_draws :: (line: Line, origin: s32x2) -> [] Glyph_Draw, advance: s32x2 {
    draws: [..] Glyph_Draw;
    metrics := font_metrics();
    cursor := origin;
    cursor.y += xx ceil(metrics.ascent);

    shaped := cast(*Shaped_Line) line.handle;
    for shaped_glyph: shaped.glyphs {
        glyph := load_glyph(shaped_glyph.face, shaped_glyph.glyph);
        if !glyph.data continue;
        draw: Glyph_Draw;
        draw.data = glyph.data;
        draw.extent = glyph.extent;
        draw.is_color = glyph.is_color;
        draw.origin.x = cursor.x + cast(s32) floor(shaped_glyph.x)
                        + glyph.bitmap_offset.x;
        draw.origin.y = cursor.y - cast(s32) floor(shaped_glyph.y)
                        - glyph.bitmap_offset.y;
        array_add(*draws, draw);
    }

    advance := s32x2.{
        x = cast(s32) ceil(shaped.advance),
        y = cast(s32) ceil(metrics.ascent + metrics.descent
                           + metrics.leading),
    };
    return draws, advance;
}

#scope_module

Face :: struct {
    data: string; // font file bytes, kept alive
    stb: stbtt_fontinfo;
    upem: s32;
    is_color: bool; // has CBDT color bitmaps
}

Shaped_Glyph :: struct {
    face: *Face;
    glyph: u16;
    x: float;
    y: float;
}

Shaped_Line :: struct {
    glyphs: [..] Shaped_Glyph;
    // Untrimmed advance including trailing spaces. Line.width
    // is trimmed for wrapping; cursor measurement needs this.
    advance: float;
}

fc_config: *FcConfig;
shape_context: *kbts_shape_context;
base_faces: [4] *Face;
fallback_faces: [..] *Face;
emoji_face: *Face;
font_size: float;
font_style: Font_Style;

rebuild_shape_context :: () {
    if shape_context kbts_DestroyShapeContext(shape_context);
    // kb font priority is later-pushed wins by default, which
    // would let the emoji face steal space/# /digits it covers.
    // Bottom-to-top: base first, fallbacks, emoji last resort.
    shape_context = kbts_CreateShapeContext2(null, null,
        xx kbts_shape_context_flags_enum.FONT_PRIORITY_BOTTOM_TO_TOP);
    push_face(base_faces[cast(s64) font_style]);
    for fallback_faces push_face(it);
    if emoji_face push_face(emoji_face);
}

push_face :: (face: *Face) {
    if !face return;
    kb_font := kbts_ShapePushFontFromMemory(
        shape_context, face.data.data, xx face.data.count, 0);
    if kb_font kb_font.UserData = face;
}

// fontconfig match by family + style, load file bytes.
load_face :: (name: string, style: Font_Style) -> *Face {
    auto_release_temp();
    pattern := FcNameParse(temp_c_string(name));
    if style & .BOLD FcPatternAddInteger(pattern, FC_WEIGHT, 200);
    if style & .ITALIC FcPatternAddInteger(pattern, FC_SLANT, 100);
    FcConfigSubstitute(fc_config, pattern, .Pattern);
    FcDefaultSubstitute(pattern);
    result: FcResult;
    match := FcFontMatch(fc_config, pattern, *result);
    FcPatternDestroy(pattern);
    if !match || result != .Match {
        log("Cannot find font %\n", name);
        return null;
    }
    filename: *FcChar8;
    FcPatternGetString(match, FC_FILE, 0, *filename);
    path := copy_string(string.{count = c_style_strlen(filename), data = filename},, temp);
    data, ok := read_entire_file(path);
    FcPatternDestroy(match);
    if !ok {
        log("Cannot read font file %\n", path);
        return null;
    }
    face := New(Face);
    face.data = data;
    face.is_color = find_table(data, "CBDT") >= 0;
    head := find_table(data, "head");
    if head >= 0 face.upem = xx be16(data, head + 18);
    if stbtt_InitFont(*face.stb, data.data, 0) == 0 && !face.is_color {
        log("stbtt cannot parse %\n", path);
        return null;
    }
    return face;
}

Glyph_Key :: struct {
    font: *void;
    size: float;
    glyph: u16;
}

compare_glyph_key :: (a: Glyph_Key, b: Glyph_Key) -> bool {
    return a.font == b.font && a.size == b.size && a.glyph == b.glyph;
}

hash_glyph_key :: (k: Glyph_Key) -> u32 {
    return cast,trunc(u32) fnv1a_hash(*k, size_of(Glyph_Key));
}

glyphs: Table(Glyph_Key, Glyph, given_hash_function = hash_glyph_key,
              given_compare_function = compare_glyph_key);

load_glyph :: (face: *Face, glyph_index: u16) -> Glyph {
    key := Glyph_Key.{font = face, size = font_size, glyph = glyph_index};
    ok, glyph := table_find(*glyphs, key);
    if ok return glyph;
    generation := glyph_arena_generation;

    if face.is_color {
        glyph = load_color_glyph(face, glyph_index);
    } else {
        scale := stbtt_ScaleForMappingEmToPixels(*face.stb, font_size);
        ix0, iy0, ix1, iy1: s32;
        stbtt_GetGlyphBitmapBox(*face.stb, xx glyph_index, scale, scale,
                                *ix0, *iy0, *ix1, *iy1);
        glyph.extent = .{xx (ix1 - ix0), xx (iy1 - iy0)};
        glyph.bitmap_offset = .{ix0, -iy0};
        if glyph.extent.x > 0 && glyph.extent.y > 0 {
            allocation := acquire_glyph_memory(
                cast(s64) glyph.extent.x * cast(s64) glyph.extent.y);
            stbtt_MakeGlyphBitmap(*face.stb, allocation.cpu,
                xx glyph.extent.x, xx glyph.extent.y,
                xx glyph.extent.x, scale, scale, xx glyph_index);
            glyph.data = allocation.gpu;
        }
    }
    if generation != glyph_arena_generation table_reset(*glyphs);
    table_add(*glyphs, key, glyph);
    return glyph;
}

// CBDT/CBLC color bitmap: pick strike, decode PNG, scale to
// font_size, premultiply into BGRA8.
load_color_glyph :: (face: *Face, glyph_index: u16) -> Glyph {
    glyph: Glyph;
    glyph.is_color = true;
    png := cbdt_png(face.data, glyph_index, font_size);
    if !png.count return glyph;
    w, h, channels: s32;
    pixels := stbi_load_from_memory(png.data, xx png.count,
                                    *w, *h, *channels, 4);
    if !pixels return glyph;
    defer stbi_image_free(pixels);

    extent := cast(s32) ceil(font_size);
    glyph.extent = .{xx extent, xx extent};
    glyph.bitmap_offset = .{0, cast(s32) ceil(font_size * 0.85)};
    allocation := acquire_glyph_memory(cast(s64) extent * extent * 4);
    out := cast(*u8) allocation.cpu;
    for y: 0..extent - 1 {
        for x: 0..extent - 1 {
            sx := x * w / extent;
            sy := y * h / extent;
            src := pixels + (sy * w + sx) * 4;
            dst := out + (y * extent + x) * 4;
            a: s32 = xx src[3];
            b: s32 = xx src[2];
            g: s32 = xx src[1];
            r: s32 = xx src[0];
            dst[0] = xx (b * a / 255);
            dst[1] = xx (g * a / 255);
            dst[2] = xx (r * a / 255);
            dst[3] = src[3];
        }
    }
    glyph.data = allocation.gpu;
    return glyph;
}

be16 :: (data: string, offset: s64) -> s64 {
    a: s64 = xx data[offset];
    b: s64 = xx data[offset + 1];
    return (a << 8) | b;
}

be32 :: (data: string, offset: s64) -> s64 {
    a: s64 = xx data[offset];
    b: s64 = xx data[offset + 1];
    c: s64 = xx data[offset + 2];
    d: s64 = xx data[offset + 3];
    return (a << 24) | (b << 16) | (c << 8) | d;
}

find_table :: (data: string, tag: string) -> s64 {
    count := be16(data, 4);
    for i: 0..count - 1 {
        offset := 12 + i * 16;
        if string.{count = 4, data = data.data + offset} == tag
            return be32(data, offset + 8);
    }
    return -1;
}

// PNG bytes for glyph from the smallest strike >= size, else largest.
cbdt_png :: (data: string, glyph_index: u16, size: float) -> string {
    cblc := find_table(data, "CBLC");
    cbdt := find_table(data, "CBDT");
    if cblc < 0 || cbdt < 0 return "";
    num_sizes := be32(data, cblc + 4);
    best: s64 = -1;
    best_ppem: s64 = 0;
    for i: 0..num_sizes - 1 {
        record := cblc + 8 + i * 48;
        ppem := xx data[record + 44];
        if best < 0 || (ppem >= cast(s64) size
                        && (best_ppem < cast(s64) size
                            || ppem < best_ppem))
                    || (best_ppem < cast(s64) size && ppem > best_ppem) {
            best = record;
            best_ppem = ppem;
        }
    }
    if best < 0 return "";
    index_offset := be32(data, best);
    num_subtables := be32(data, best + 8);
    for i: 0..num_subtables - 1 {
        sub := cblc + index_offset + i * 8;
        first := be16(data, sub);
        last := be16(data, sub + 2);
        if xx glyph_index < first || xx glyph_index > last continue;
        sub_offset := cblc + index_offset + be32(data, sub + 4);
        format := be16(data, sub_offset);
        image_format := be16(data, sub_offset + 2);
        image_offset := be32(data, sub_offset + 4);
        if image_format != 17 && image_format != 18 && image_format != 19
            return "";
        glyph_offset: s64;
        if format == 1 {
            glyph_offset = be32(data, sub_offset + 8
                                + (xx glyph_index - first) * 4);
            next_offset := be32(data, sub_offset + 8
                                + (xx glyph_index - first + 1) * 4);
            if next_offset <= glyph_offset return "";
        } else if format == 2 {
            image_size := be32(data, sub_offset + 12);
            glyph_offset = (xx glyph_index - first) * image_size;
        } else {
            return "";
        }
        at := cbdt + image_offset + glyph_offset;
        // SmallGlyphMetrics (5 bytes) + u32 png length for fmt 17;
        // BigGlyphMetrics (8 bytes) for 18; none for 19.
        header: s64 = 0;
        if image_format == 17 header = 5;
        if image_format == 18 header = 8;
        png_length := be32(data, at + header);
        return string.{count = png_length,
                       data = data.data + at + header + 4};
    }
    return "";
}

#import "Basic";
#import "Math";
#import "Hash_Table";
#import "Hash";
#import "File";
#import "fontconfig";
#import "kb_text_shape";
#import "stb_truetype";
#import "stb_image";
