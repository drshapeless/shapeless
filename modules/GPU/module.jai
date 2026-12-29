// version 4.0.0
// GPU module is an abstration layer above different graphics
// API. Metal on macOS, Vulkan on others.

// It is heavily inspired by No Graphics API. But add a lot of
// opinionated decision to make such API much easier to use in Jai.

// There is only one queue in this API. Push everything into the same queue.

Format :: enum u32 {
    UNDEFINED :: 0;

    R8_UNORM      :: 9;
    R8_SNORM      :: 10;
    R8_UINT       :: 13;
    R8_SINT       :: 14;

    RG8_UNORM     :: 16;
    RG8_SNORM     :: 17;
    RG8_UINT      :: 20;
    RG8_SINT      :: 21;

    RGBA8_UNORM   :: 37;
    RGBA8_SRGB    :: 43;
    RGBA8_SNORM   :: 38;
    RGBA8_UINT    :: 40;
    RGBA8_SINT    :: 41;

    BGRA8_UNORM   :: 44;
    BGRA8_SRGB    :: 50;

    R16_FLOAT     :: 76;
    R16_UNORM     :: 70;
    R16_UINT      :: 74;
    R16_SINT      :: 75;

    RG16_FLOAT    :: 83;
    RG16_UNORM    :: 77;
    RG16_UINT     :: 81;
    RG16_SINT     :: 82;

    RGBA16_FLOAT  :: 97;
    RGBA16_UNORM  :: 91;
    RGBA16_UINT   :: 95;
    RGBA16_SINT   :: 96;

    R32_FLOAT     :: 100;
    R32_UINT      :: 98;
    R32_SINT      :: 99;

    RG32_FLOAT    :: 103;
    RG32_UINT     :: 101;
    RG32_SINT     :: 102;

    RGB32_FLOAT   :: 106;
    RGB32_UINT    :: 104;
    RGB32_SINT    :: 105;

    RGBA32_FLOAT  :: 109;
    RGBA32_UINT   :: 107;
    RGBA32_SINT   :: 108;

    RGB10A2_UNORM :: 64;
    RGB10A2_UINT  :: 67;
    RG11B10_FLOAT :: 122;

    D16_UNORM     :: 124;
    D32_FLOAT     :: 126;
    S8_UINT       :: 127;
    D32_S8_FLOAT  :: 130;

    BC1_RGBA_UNORM :: 131;
    BC1_RGBA_SRGB  :: 132;
    BC2_UNORM      :: 133;
    BC2_SRGB       :: 134;
    BC3_UNORM      :: 135;
    BC3_SRGB       :: 136;
    BC4_UNORM      :: 137;
    BC4_SNORM      :: 138;
    BC5_UNORM      :: 139;
    BC5_SNORM      :: 140;
    BC6H_UFLOAT    :: 141;
    BC6H_SFLOAT    :: 142;
    BC7_UNORM      :: 143;
    BC7_SRGB       :: 144;

    ASTC_4x4_UNORM :: 157;
    ASTC_4x4_SRGB  :: 158;
    ASTC_8x8_UNORM :: 185;
    ASTC_8x8_SRGB  :: 186;
}

Texture_Type :: enum u8 {
    ONE_D;
    TWO_D;
    THREE_D;
    CUBE;
    TWO_D_ARRAY;
    CUBE_ARRAY;
}

Texture_Usage :: enum_flags u8 {
    NONE                     :: 0;
    SAMPLED                  :: 1 << 0;
    STORAGE                  :: 1 << 1;
    COLOR_ATTACHMENT         :: 1 << 2;
    DEPTH_STENCIL_ATTACHMENT :: 1 << 3;
    TRANSFER_SOURCE          :: 1 << 4;
    TRANSFER_DESTINATION     :: 1 << 5;
}

Texture_Descriptor_Type :: enum u8 {
    SAMPLED;
    STORAGE;
}

Texture_Aspect :: enum u32 {
    AUTOMATIC;
    COLOR;
    DEPTH;
    STENCIL;
}

Filter :: enum u8 {
    NEAREST;
    LINEAR;
}

Address_Mode :: enum u8 {
    REPEAT;
    MIRRORED_REPEAT;
    CLAMP_TO_EDGE;
}

Compare_Op :: enum u8 {
    NEVER;
    LESS;
    EQUAL;
    LESS_EQUAL;
    GREATER;
    NOT_EQUAL;
    GREATER_EQUAL;
    ALWAYS;
}

Cull_Mode :: enum u8 {
    NONE;
    CLOCKWISE;
    COUNTER_CLOCKWISE;
}

Blend_Factor :: enum u8 {
    ZERO;
    ONE;
    SOURCE_COLOR;
    ONE_MINUS_SOURCE_COLOR;
    DESTINATION_COLOR;
    ONE_MINUS_DESTINATION_COLOR;
    SOURCE_ALPHA;
    ONE_MINUS_SOURCE_ALPHA;
    DESTINATION_ALPHA;
    ONE_MINUS_DESTINATION_ALPHA;
    SOURCE_ALPHA_SATURATE;
}

Blend_Op :: enum u8 {
    ADD;
    SUBTRACT;
    REVERSE_SUBTRACT;
    MINIMUM;
    MAXIMUM;
}

Load_Op :: enum u8 {
    LOAD;
    CLEAR;
    DISCARD;
}

Store_Op :: enum u8 {
    STORE;
    DISCARD;
}

Stencil_Op :: enum u8 {
    KEEP;
    ZERO;
    REPLACE;
    INCREMENT_CLAMP;
    DECREMENT_CLAMP;
    INVERT;
    INCREMENT_WRAP;
    DECREMENT_WRAP;
}

// Order matches MTLPrimitiveType, so the Metal side is a cast.
// Vulkan's VkPrimitiveTopology order differs; convert there.
Primitive_Type :: enum u8 {
    POINT;
    LINE;
    LINE_STRIP;
    TRIANGLE;
    TRIANGLE_STRIP;
}

Index_Type :: enum u8 {
    U16;
    U32;
}

Stage :: enum_flags u64 {
    NONE                :: 0;
    INDIRECT            :: 1 << 6;
    INDEX_INPUT         :: 1 << 7;
    VERTEX              :: 1 << 1;
    MESH                :: 1 << 9;
    DEPTH_STENCIL_TESTS :: 1 << 8;
    FRAGMENT            :: 1 << 2;
    COLOR_OUTPUT        :: 1 << 4;
    COMPUTE             :: 1 << 3;
    TRANSFER            :: 1 << 0;
    HOST                :: 1 << 5; // Barrier destination only, paired with host_read.
    ALL_COMMANDS        :: 1 << 10; // All GPU command stages; excludes host.
}

Access :: enum_flags u64 {
    NONE                :: 0;
    TRANSFER_READ       :: 1 << 0;
    TRANSFER_WRITE      :: 1 << 1;
    SHADER_READ         :: 1 << 2;
    SHADER_WRITE        :: 1 << 3;
    COLOR_READ          :: 1 << 4;
    COLOR_WRITE         :: 1 << 5;
    DEPTH_STENCIL_READ  :: 1 << 6;
    DEPTH_STENCIL_WRITE :: 1 << 7;
    INDIRECT_READ       :: 1 << 8;
    INDEX_READ          :: 1 << 9;
    HOST_READ           :: 1 << 10;
    DESCRIPTOR_READ     :: 1 << 11;
}

Texture_Desc :: struct {
    format:         Format = .RGBA8_UNORM;
    extent:         u32x3 = .{x = 1, y = 1, z = 1};
    mip_levels:     u32 = 1;
    layer_count:    u32 = 1; // Vulkan array layers; cube faces are individual layers.
    type:           Texture_Type = .TWO_D;
    mutable_format: bool = false; // Allow format-compatible descriptor views, but could lose DCC.
    usage:          Texture_Usage = .SAMPLED;
    _padding:       u8;
}

Render_View_Desc :: struct {
    mip_level: u32 = 0;
    slice: u32 = 0; // Physical array slice; cube faces are individual slices.
}

Texture_Descriptor_Desc :: struct {
    format:      Format = .UNDEFINED; // Undefined inherits the texture format.
    aspect:      Texture_Aspect = .AUTOMATIC; // Automatic selects color, or depth before stencil.
    base_mip:    u32 = 0;
    mip_count:   u32 = 0; // Zero selects every remaining mip level.
    base_layer:  u32 = 0; // Vulkan array layer; cube faces are individual layers.
    layer_count: u32 = 0; // Vulkan array layers; zero selects every remaining layer.
}

format_block_info :: (format: Format) -> bytes_per_block: u64, block_width: u32, block_height: u32 {
    if format == .BC1_RGBA_UNORM || format == .BC1_RGBA_SRGB || format == .BC4_UNORM || format == .BC4_SNORM {
        return 8, 4, 4;
    }
    if format >= .BC2_UNORM && format <= .BC7_SRGB {
        return 16, 4, 4;
    }
    if format == .ASTC_4x4_UNORM || format == .ASTC_4x4_SRGB {
        return 16, 4, 4;
    }
    if format == .ASTC_8x8_UNORM || format == .ASTC_8x8_SRGB {
        return 16, 8, 8;
    }
    if format == .R8_UNORM || format == .R8_SNORM || format == .R8_UINT || format == .R8_SINT || format == .S8_UINT {
        return 1, 1, 1;
    }
    if format == .RG8_UNORM || format == .RG8_SNORM || format == .RG8_UINT || format == .RG8_SINT ||
       format == .R16_FLOAT || format == .R16_UNORM || format == .R16_UINT || format == .R16_SINT ||
       format == .D16_UNORM {
        return 2, 1, 1;
    }
    if format == .RG16_FLOAT || format == .RG16_UNORM || format == .RG16_UINT || format == .RG16_SINT ||
       format == .D32_S8_FLOAT ||
       format == .RGBA16_FLOAT || format == .RGBA16_UNORM || format == .RGBA16_UINT || format == .RGBA16_SINT ||
       format == .RG32_FLOAT || format == .RG32_UINT || format == .RG32_SINT {
        return 8, 1, 1;
    }
    if format == .RGB32_FLOAT || format == .RGB32_UINT || format == .RGB32_SINT {
        return 12, 1, 1;
    }
    if format == .RGBA32_FLOAT || format == .RGBA32_UINT || format == .RGBA32_SINT {
        return 16, 1, 1;
    }
    // RGBA8/BGRA8 variants, R32 variants, RGB10A2, RG11B10, D32.
    return 4, 1, 1;
}

Texture_Copy_Desc :: struct {
    mip_level:         u32 = 0;
    base_slice:        u32 = 0; // Physical array slice; cube faces are individual slices.
    slice_count:       u32 = 0; // Zero selects every remaining physical slice.
    offset:            u32x3;
    extent:            u32x3; // Zero components select the remaining mip extent.
    row_pitch_bytes:   u64 = 0;   // Zero is tightly packed.
    slice_pitch_bytes: u64 = 0; // Zero is tightly packed.
}

Sampler_Desc :: struct {
    min_filter:      Filter = .LINEAR;
    mag_filter:      Filter = .LINEAR;
    mip_filter:      Filter = .LINEAR;
    address_u:       Address_Mode = .REPEAT;
    address_v:       Address_Mode = .REPEAT;
    address_w:       Address_Mode = .REPEAT;
    anisotropic:     bool = false; // Uses the API's fixed 4x profile.
    compare_enabled: bool = false;
    compare:         Compare_Op = .LESS_EQUAL;
}

Blend_Component_State :: struct {
    source:      Blend_Factor = .ONE;
    destination: Blend_Factor = .ZERO;
    operation:   Blend_Op = .ADD;
}

Blend_State :: struct {
    enabled: bool = false;
    color:   Blend_Component_State;
    alpha:   Blend_Component_State;
}

Color_Target_Desc :: struct {
    format:     Format = .UNDEFINED;
    blend:      Blend_State;
    write_mask: u8 = 0xf;
}

Viewport :: struct {
    x:         float = 0.0;
    y:         float = 0.0;
    width:     float = 1.0;
    height:    float = 1.0;
    min_depth: float = 0.0;
    max_depth: float = 1.0;
}

Scissor :: struct {
    x:      s32 = 0;
    y:      s32 = 0;
    width:  u32 = 1;
    height: u32 = 1;
}

Stencil_Face_State :: struct {
    compare:    Compare_Op = .ALWAYS;
    fail:       Stencil_Op = .KEEP;
    pass:       Stencil_Op = .KEEP;
    depth_fail: Stencil_Op = .KEEP;
}

Depth_Stencil_Desc :: struct {
    depth_test:         bool = false;
    depth_write:        bool = false;
    depth_compare:      Compare_Op = .LESS_EQUAL;
    stencil_test:       bool = false;
    stencil_read_mask:  u8 = 0xff;
    stencil_write_mask: u8 = 0xff;
    front:              Stencil_Face_State;
    back:               Stencil_Face_State;
}

Color_Attachment :: struct {
    render_view: Render_View;
    clear:       Clear_Color;
    load:        Load_Op = .LOAD;
    store:       Store_Op = .STORE;
    _padding0:   u16;
    _padding1:   u32;
}

Depth_Attachment :: struct {
    render_view: Render_View;
    clear:       float = 1.0;
    load:        Load_Op = .LOAD;
    store:       Store_Op = .STORE;
    _padding:    u16;
}

Stencil_Attachment :: struct {
    render_view: Render_View;
    clear:       u8 = 0;
    load:        Load_Op = .LOAD;
    store:       Store_Op = .STORE;
    _padding0:   u8;
    _padding1:   u32;
}

Rendering_Desc :: struct {
    // There is a maximum of 8 color attachments.
    colors:  [8] Color_Attachment;
    depth:   Depth_Attachment;
    stencil: Stencil_Attachment;
}

// This is the same name as NoGraphicsAPI
Timeline_Point :: struct {
    semaphore: Timeline_Semaphore;
    value:     u64;
}

Clear_Color :: Vector4;

Shader_Stage :: struct {
    code:             [] u8;
    entry_point:      string = "main";
    threadgroup_size: u32x3 = {1, 1, 1};
    _padding:         u32;
}

Graphics_PSO_Desc :: struct {
    vertex:         Shader_Stage;
    fragment:       Shader_Stage;
    color_targets:  [8] Color_Target_Desc;
    depth_format:   Format = .UNDEFINED;
    stencil_format: Format = .UNDEFINED;
}

// It is guarentee that a valid GPU_Pointer is non-zero.
GPU_Pointer :: u64;

// Indirect argument layouts match both Metal's
// MTLDrawPrimitivesIndirectArguments /
// MTLDrawIndexedPrimitivesIndirectArguments /
// MTLDispatchThreadgroupsIndirectArguments and Vulkan's
// VkDrawIndirectCommand / VkDrawIndexedIndirectCommand /
// VkDispatchIndirectCommand, so one struct serves both backends.
Draw_Indirect_Arguments :: struct {
    vertex_count:   u32;
    instance_count: u32;
    first_vertex:   u32;
    first_instance: u32;
}

Draw_Indexed_Indirect_Arguments :: struct {
    index_count:    u32;
    instance_count: u32;
    first_index:    u32;
    vertex_offset:  s32;
    first_instance: u32;
}

Dispatch_Indirect_Arguments :: struct {
    group_count_x: u32;
    group_count_y: u32;
    group_count_z: u32;
}

// We reuse built-in Allocator_Mode and Allocator_Caps.
// For new allocation, only fill in the size of the allocation.
GPU_Allocator_Proc :: #type (mode: Allocator_Mode, allocation: GPU_Allocation, allocator_data: *void) -> GPU_Allocation;
GPU_Allocator :: struct {
    proc: GPU_Allocator_Proc;
    data: *void;
}
#add_context gpu_allocator: GPU_Allocator;

gpu_alloc :: (size: s64, $host_visible := true) -> GPU_Allocation {
    a := context.gpu_allocator;

    result := a.proc(.ALLOCATE, .{size = xx size, host_visible = host_visible}, a.data);

    return result;
}

gpu_free :: (allocation: GPU_Allocation) {
    a := context.gpu_allocator;

    a.proc(.FREE, allocation, a.data);
}

gpu_new :: ($T: Type, $initialized := true) -> *T, GPU_Allocation {
    allocation := gpu_alloc(size_of(T));

    #if initialized {
        ini :: initializer_of(T);

        if allocation.host_visible {
            #if ini inline ini(allocation.cpu);
            else    memset(allocation.cpu, 0, size_of(T));
        }
    }

    return cast(*T) allocation.cpu, allocation;
}

gpu_new_array :: (count: s64, $T: Type, $initialized := true, alignment: s32 = -1) -> (result: [] T, aligned_allocation: GPU_Allocation, unaligned_allocation:GPU_Allocation) {
    if !count return .[], {}, {};

    extra: s32 = 0;
    if alignment > 0 {
        extra = alignment;
    }

    original_allocation := gpu_alloc(size_of(T) * count + extra);

    if original_allocation.host_visible {
        memory: *void;
        if alignment > 0 {
            memory = cast(*void) align_forward(cast(s64) original_allocation.cpu, alignment);
        } else {
            memory = original_allocation.cpu;
        }

        result: [] T = ---;
        result.count = count;
        result.data  = memory;
        aligned_memory := memory;

        #if initialized {
            ini :: initializer_of(T);


            #if ini {
                for 0..count-1 {
                    inline ini(memory);
                    memory += size_of(T);
                }
            } else {
                memset(memory, 0, count * size_of(T));
            }
        }
        aligned_allocation: GPU_Allocation = original_allocation;
        aligned_allocation.size = cast(u64) (size_of(T) * count);
        aligned_allocation.cpu = aligned_memory;
        aligned_allocation.offset += cast(u64) (aligned_memory - original_allocation.cpu);
        aligned_allocation.gpu += cast(u64) (aligned_memory - original_allocation.cpu);
        aligned_allocation.is_root = false;

        return result, aligned_allocation, original_allocation;
    } else {
        gpu_memory: GPU_Pointer;
        if alignment > 0 {
            gpu_memory = cast(GPU_Pointer) align_forward(cast(s64) original_allocation.gpu, alignment);
        } else {
            gpu_memory = original_allocation.gpu;
        }
        aligned_allocation: GPU_Allocation = original_allocation;
        aligned_allocation.size = cast(u64) (size_of(T) * count);
        aligned_allocation.gpu  = gpu_memory;
        aligned_allocation.offset += gpu_memory - original_allocation.gpu;
        aligned_allocation.is_root = false;

        return .[], aligned_allocation, original_allocation;
    }
}

gpu_array_copy :: (array: [] $T) -> [] T, GPU_Allocation {
    if !array.count return .[], {};
    dest, aligned_allocation := gpu_new_array(array.count, T, initialized = false);
    assert(dest.count > 0, "You cannot use gpu_array_copy on non host_visible memory");
    memcpy(dest.data, array.data, array.count * size_of(T));

    return dest, aligned_allocation;
}

gpu_push_allocator :: (allocator: GPU_Allocator, caller := #scope_caller) #expand #no_debug {
    old_allocator     := context.gpu_allocator;
    context.gpu_allocator  = allocator;

    defer,scope(caller) context.gpu_allocator = old_allocator;
}

gpu_push_allocator :: (proc: GPU_Allocator_Proc, data: *void, caller := #scope_caller) #expand #no_debug {
    old_allocator     := context.gpu_allocator;

    context.gpu_allocator.proc = proc;
    context.gpu_allocator.data = data;

    defer,scope(caller) context.gpu_allocator = old_allocator;
}

gpu_sub_allocation :: (allocation: GPU_Allocation, offset: s64, size: s64) -> GPU_Allocation {
    assert(allocation.size >= cast(u64) (offset + size));
    assert(allocation.host_visible);

    a := allocation;

    a.offset += xx offset;
    a.cpu    += offset;
    a.gpu    += xx offset;
    a.is_root = false;
    a.size    = xx size;

    return a;
}

// I do not recommend to use the following functions, they are slow.
to_gpu_pointer :: (ptr: *void) -> GPU_Pointer {
    ok, allocation := to_allocation(ptr);
    if !ok return 0;

    offset := ptr - allocation.cpu;

    return allocation.gpu + offset;
}

to_allocation :: (ptr: *void) -> bool, GPU_Allocation {
    for all_gpu_allocations {
        if ptr >= it.cpu && ptr < it.cpu + it.size {
            return true, it;
        }
    }

    return false, {};
}

to_allocation :: (ptr: GPU_Pointer) -> bool, GPU_Allocation {
    for all_gpu_allocations {
        if ptr >= it.gpu && ptr < it.gpu + it.size {
            return true, it;
        }
    }

    return false, {};
}

// Resolves the zero-means-default fields of Texture_Copy_Desc into
// concrete extent/pitches, following sabbi's texture_copy. Shared
// by both backends; Texture fields it reads exist in both.
texture_copy_layout :: (texture: Texture, copy: Texture_Copy_Desc) -> extent: u32x3, slices: u32, row_pitch: u64, image_pitch: u64, slice_pitch: u64 {
    extent: u32x3;
    slices: u32;
    row_pitch, image_pitch, slice_pitch: u64;

    mip_width  := max(texture.width  >> copy.mip_level, 1);
    mip_height := max(texture.height >> copy.mip_level, 1);
    mip_depth  := max(texture.depth  >> copy.mip_level, 1);

    extent.x = ifx copy.extent.x != 0 then copy.extent.x else mip_width  - copy.offset.x;
    extent.y = ifx copy.extent.y != 0 then copy.extent.y else mip_height - copy.offset.y;
    extent.z = ifx copy.extent.z != 0 then copy.extent.z else mip_depth  - copy.offset.z;
    slices = ifx copy.slice_count != 0 then copy.slice_count else texture.layer_count - copy.base_slice;

    bytes_per_block, block_width, block_height := format_block_info(texture.format);
    row_bytes := cast(u64) ((extent.x + block_width - 1) / block_width) * bytes_per_block;
    rows := cast(u64) ((extent.y + block_height - 1) / block_height);

    row_pitch = ifx copy.row_pitch_bytes != 0 then copy.row_pitch_bytes else row_bytes;
    image_pitch = row_pitch * rows;
    slice_pitch = ifx copy.slice_pitch_bytes != 0 then copy.slice_pitch_bytes else image_pitch * extent.z;
    if texture.type == .THREE_D && copy.slice_pitch_bytes != 0 {
        image_pitch = copy.slice_pitch_bytes;
    }

    return extent, slices, row_pitch, image_pitch, slice_pitch;
}

#if OS == .MACOS {
    #load "metal.jai";
} else {
    #load "vulkan.jai";
}

#load "arena.jai";

#scope_module
#import "Window_Framework";
Align :: inline (n: $T, alignment: u64) -> T {
    return (n + alignment-1) & ~(alignment-1);
}

// I used to put the allocations into a hash table, but in reality,
// you should just have a handful of allocations only. Searching the
// array one by one is probably even faster.
all_gpu_allocations: [..] GPU_Allocation;

#import "Math";
#import "Common";
#import "Basic";
