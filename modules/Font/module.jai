#if OS == .MACOS {
    #load "macos.jai";
} else #if OS == .LINUX {
    #load "linux.jai";
}

// Cross-platform font interface. Backends: CoreText on macOS,
// kb + stb_truetype + fontconfig on Linux (own CBDT reader for
// color emoji). Everything above this file sees only shaped
// glyphs and rasterized bitmaps in GPU memory.

// One rasterized glyph, cached. Text glyphs are 8-bit alpha;
// color glyphs (emoji) are premultiplied BGRA8. Both live in the
// glyph arena, addressed by GPU pointer, rasterized at exact size.
Glyph :: struct {
    data:          GPU_Pointer; // null for empty glyphs (space)
    extent:        u32x2;       // bitmap size in pixels
    bitmap_offset: s32x2;       // from pen position to bitmap top-left, y down
    is_color:      bool;
}

// One glyph instance to draw this frame. The compute shader reads
// the bitmap through the pointer; origin is where its top-left goes.
// color tints alpha glyphs (pack_unorm4x8); color glyphs ignore it.
Glyph_Draw :: struct {
    data:     GPU_Pointer;
    origin:   s32x2;
    extent:   u32x2;
    is_color: bool;
    _padding: u8;
    _padding1: u16;
    color:    u32;
}

// Face variants of the base font. Combined flags select the
// bold-italic face; a variant the font does not have falls back
// to the closest face the backend can find.
Font_Style :: enum_flags u8 {
    NONE   :: 0;
    ITALIC :: 1 << 0;
    BOLD   :: 1 << 1;
}

// Font metrics at the current size, in pixels.
Font_Metrics :: struct {
    ascent:  float;
    descent: float; // positive, below baseline
    leading: float;
    // Monospace advance if the font has one, else 0. Editors care.
    monospace_advance: float;
}

// A shaped, laid-out line. Backend owns the shaping state behind
// `handle`; destroy_line releases it. start/count are byte
// offsets into the source text, for mapping glyphs back to
// buffer positions (cursor, selection).
Line :: struct {
    handle: *void;
    start:  s64;
    count:  s64;
    width:  float; // typographic advance of the whole line
}

// init_font :: (base_font_name := "Hack", default_font_size: float = 18, fallbacks: [] string = .[])
// deinit_font :: ()
// set_font_size :: (font_size: float)
// set_font_style :: (style: Font_Style)
// font_metrics :: () -> Font_Metrics
// get_visual_lines :: (text: string, target_width: u32, start_location := 0) -> [] Line
// destroy_line :: (line: Line)
// get_draws :: (line: Line, origin: s32x2) -> (draws: [] Glyph_Draw, advance: s32x2)

#import "GPU";
#import "Common";

// Glyph bitmaps live in two host-visible GPU arenas, shared by
// both backends: current and retired, ping-ponging. Rasterizers
// write through the CPU pointer; the compute shader reads
// through the GPU pointer. When current fills, retired resets
// and becomes current -- glyphs drawn from the old current stay
// valid until the next fill. Reuse bumps
// glyph_arena_generation; backends reset their glyph cache when
// it changes, since cached glyphs may point into the reused
// arena.
glyph_arena: GPU_Arena;
retired_glyph_arena: GPU_Arena;
glyph_arena_generation: s64;

init_glyph_arena :: (size: s64 = 32 * 1024 * 1024) {
    init(*glyph_arena, gpu_alloc(size));
    init(*retired_glyph_arena, gpu_alloc(size));
}

deinit_glyph_arena :: () {
    gpu_free(glyph_arena.allocation);
    gpu_free(retired_glyph_arena.allocation);
}

acquire_glyph_memory :: (size: s64) -> GPU_Allocation {
    allocation := get(*glyph_arena, size, 16);
    if allocation.cpu return allocation;

    reset(*retired_glyph_arena);
    glyph_arena, retired_glyph_arena = retired_glyph_arena, glyph_arena;
    glyph_arena_generation += 1;

    allocation = get(*glyph_arena, size, 16);
    assert(allocation.cpu != null, "glyph does not fit in the glyph arena");
    return allocation;
}
