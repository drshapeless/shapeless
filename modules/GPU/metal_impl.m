#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <AppKit/AppKit.h>
#include <common.h>

typedef struct Metal_Context {
    id<MTLDevice> device;
    id<MTLResidencySet> residency_set;
    id<MTL4CommandQueue> queue;
    id<MTL4ArgumentTable> argument_table;
    id<MTL4Compiler> compiler;
} Metal_Context;

typedef struct Metal_Swapchain {
    NSWindow     *window;
    CAMetalLayer *layer;
    u64          frames_on_flight;
} Metal_Swapchain;

Metal_Context metal_gpu_context;

typedef struct GPU_Allocation {
    void          *cpu;
    MTLGPUAddress gpu;
    u64           size;
    id<MTLBuffer> buffer;
    u64           offset;
    bool          is_root;
    bool          host_visible;
} GPU_Allocation;

bool metal_init() {

    if (metal_gpu_context.device == nil) {
        metal_gpu_context.device = MTLCreateSystemDefaultDevice();
    }

    NSError *error = nil;

    MTLResidencySetDescriptor *residency_set_descriptor =
        [MTLResidencySetDescriptor new];
    metal_gpu_context.residency_set = [metal_gpu_context.device
        newResidencySetWithDescriptor:residency_set_descriptor
                                error:&error];
    [residency_set_descriptor release];

    if (error != nil) {
        NSLog(@"Error creating residency set. %@", error);
        return false;
    }

    metal_gpu_context.queue = [metal_gpu_context.device newMTL4CommandQueue];
    [metal_gpu_context.queue addResidencySet:metal_gpu_context.residency_set];

    MTL4ArgumentTableDescriptor *arguemnt_table_descriptor =
        [MTL4ArgumentTableDescriptor new];
    arguemnt_table_descriptor.maxBufferBindCount = 3;
    metal_gpu_context.argument_table = [metal_gpu_context.device
        newArgumentTableWithDescriptor:arguemnt_table_descriptor
                                 error:&error];
    [arguemnt_table_descriptor release];
    if (error != nil) {
        NSLog(@"Error creating argument table. %@", error);
        return false;
    }

    MTL4CompilerDescriptor *compiler_descriptor =
        [MTL4CompilerDescriptor new];
    metal_gpu_context.compiler = [metal_gpu_context.device
        newCompilerWithDescriptor:compiler_descriptor
                            error:&error];
    [compiler_descriptor release];
    if (error != nil) {
        NSLog(@"Error creating compiler. %@", error);
        return false;
    }

    return true;
}

void metal_deinit() {
    if (metal_gpu_context.device != nil) {
        [metal_gpu_context.compiler release];
        [metal_gpu_context.argument_table release];
        [metal_gpu_context.queue release];
        [metal_gpu_context.residency_set release];
    }

    // We are not releasing the device here. Since the device may be
    // provided by the Window Framework.
}

void metal_swapchain_init(Metal_Swapchain *swapchain) {
    swapchain->layer = (CAMetalLayer*)swapchain->window.contentView.layer;

    [metal_gpu_context.queue addResidencySet:swapchain->layer.residencySet];

    swapchain->frames_on_flight = [swapchain->layer maximumDrawableCount];

}

void metal_swapchain_deinit(Metal_Swapchain *swapchain) {
    [metal_gpu_context.queue removeResidencySet:swapchain->layer.residencySet];
}

//// Private to this file
typedef NS_ENUM(u32, Format) {
    FORMAT_UNDEFINED = 0,

    FORMAT_R8_UNORM      = 9,
    FORMAT_R8_SNORM      = 10,
    FORMAT_R8_UINT       = 13,
    FORMAT_R8_SINT       = 14,

    FORMAT_RG8_UNORM     = 16,
    FORMAT_RG8_SNORM     = 17,
    FORMAT_RG8_UINT      = 20,
    FORMAT_RG8_SINT      = 21,

    FORMAT_RGBA8_UNORM   = 37,
    FORMAT_RGBA8_SRGB    = 43,
    FORMAT_RGBA8_SNORM   = 38,
    FORMAT_RGBA8_UINT    = 40,
    FORMAT_RGBA8_SINT    = 41,

    FORMAT_BGRA8_UNORM   = 44,
    FORMAT_BGRA8_SRGB    = 50,

    FORMAT_R16_FLOAT     = 76,
    FORMAT_R16_UNORM     = 70,
    FORMAT_R16_UINT      = 74,
    FORMAT_R16_SINT      = 75,

    FORMAT_RG16_FLOAT    = 83,
    FORMAT_RG16_UNORM    = 77,
    FORMAT_RG16_UINT     = 81,
    FORMAT_RG16_SINT     = 82,

    FORMAT_RGBA16_FLOAT  = 97,
    FORMAT_RGBA16_UNORM  = 91,
    FORMAT_RGBA16_UINT   = 95,
    FORMAT_RGBA16_SINT   = 96,

    FORMAT_R32_FLOAT     = 100,
    FORMAT_R32_UINT      = 98,
    FORMAT_R32_SINT      = 99,

    FORMAT_RG32_FLOAT    = 103,
    FORMAT_RG32_UINT     = 101,
    FORMAT_RG32_SINT     = 102,

    FORMAT_RGB32_FLOAT   = 106,
    FORMAT_RGB32_UINT    = 104,
    FORMAT_RGB32_SINT    = 105,

    FORMAT_RGBA32_FLOAT  = 109,
    FORMAT_RGBA32_UINT   = 107,
    FORMAT_RGBA32_SINT   = 108,

    FORMAT_RGB10A2_UNORM = 64,
    FORMAT_RGB10A2_UINT  = 67,
    FORMAT_RG11B10_FLOAT = 122,

    FORMAT_D16_UNORM     = 124,
    FORMAT_D32_FLOAT     = 126,
    FORMAT_S8_UINT       = 127,
    FORMAT_D32_S8_FLOAT  = 130,

    FORMAT_BC1_RGBA_UNORM = 131,
    FORMAT_BC1_RGBA_SRGB  = 132,
    FORMAT_BC2_UNORM      = 133,
    FORMAT_BC2_SRGB       = 134,
    FORMAT_BC3_UNORM      = 135,
    FORMAT_BC3_SRGB       = 136,
    FORMAT_BC4_UNORM      = 137,
    FORMAT_BC4_SNORM      = 138,
    FORMAT_BC5_UNORM      = 139,
    FORMAT_BC5_SNORM      = 140,
    FORMAT_BC6H_UFLOAT    = 141,
    FORMAT_BC6H_SFLOAT    = 142,
    FORMAT_BC7_UNORM      = 143,
    FORMAT_BC7_SRGB       = 144,

    FORMAT_ASTC_4X4_UNORM = 157,
    FORMAT_ASTC_4X4_SRGB  = 158,
    FORMAT_ASTC_8X8_UNORM = 185,
    FORMAT_ASTC_8X8_SRGB  = 186
};

static MTLPixelFormat to_metal_pixel_format(Format format) {
    switch (format) {
        case FORMAT_UNDEFINED:      return MTLPixelFormatInvalid;

        // 8-bit Normalized
        case FORMAT_R8_UNORM:       return MTLPixelFormatR8Unorm;
        case FORMAT_R8_SNORM:       return MTLPixelFormatR8Snorm;
        case FORMAT_R8_UINT:        return MTLPixelFormatR8Uint;
        case FORMAT_R8_SINT:        return MTLPixelFormatR8Sint;

        case FORMAT_RG8_UNORM:      return MTLPixelFormatRG8Unorm;
        case FORMAT_RG8_SNORM:      return MTLPixelFormatRG8Snorm;
        case FORMAT_RG8_UINT:       return MTLPixelFormatRG8Uint;
        case FORMAT_RG8_SINT:       return MTLPixelFormatRG8Sint;

        case FORMAT_RGBA8_UNORM:    return MTLPixelFormatRGBA8Unorm;
        case FORMAT_RGBA8_SRGB:     return MTLPixelFormatRGBA8Unorm_sRGB;
        case FORMAT_RGBA8_SNORM:    return MTLPixelFormatRGBA8Snorm;
        case FORMAT_RGBA8_UINT:     return MTLPixelFormatRGBA8Uint;
        case FORMAT_RGBA8_SINT:     return MTLPixelFormatRGBA8Sint;

        case FORMAT_BGRA8_UNORM:    return MTLPixelFormatBGRA8Unorm;
        case FORMAT_BGRA8_SRGB:     return MTLPixelFormatBGRA8Unorm_sRGB;

        // 16-bit Float & Integer
        case FORMAT_R16_FLOAT:      return MTLPixelFormatR16Float;
        case FORMAT_R16_UNORM:      return MTLPixelFormatR16Unorm;
        case FORMAT_R16_UINT:       return MTLPixelFormatR16Uint;
        case FORMAT_R16_SINT:       return MTLPixelFormatR16Sint;

        case FORMAT_RG16_FLOAT:     return MTLPixelFormatRG16Float;
        case FORMAT_RG16_UNORM:     return MTLPixelFormatRG16Unorm;
        case FORMAT_RG16_UINT:      return MTLPixelFormatRG16Uint;
        case FORMAT_RG16_SINT:      return MTLPixelFormatRG16Sint;

        case FORMAT_RGBA16_FLOAT:   return MTLPixelFormatRGBA16Float;
        case FORMAT_RGBA16_UNORM:   return MTLPixelFormatRGBA16Unorm;
        case FORMAT_RGBA16_UINT:    return MTLPixelFormatRGBA16Uint;
        case FORMAT_RGBA16_SINT:    return MTLPixelFormatRGBA16Sint;

        // 32-bit Float & Integer
        case FORMAT_R32_FLOAT:      return MTLPixelFormatR32Float;
        case FORMAT_R32_UINT:       return MTLPixelFormatR32Uint;
        case FORMAT_R32_SINT:       return MTLPixelFormatR32Sint;

        case FORMAT_RG32_FLOAT:     return MTLPixelFormatRG32Float;
        case FORMAT_RG32_UINT:      return MTLPixelFormatRG32Uint;
        case FORMAT_RG32_SINT:      return MTLPixelFormatRG32Sint;

        case FORMAT_RGB32_FLOAT:    return MTLPixelFormatInvalid; // Unsupported by Metal natively
        case FORMAT_RGB32_UINT:     return MTLPixelFormatInvalid;
        case FORMAT_RGB32_SINT:     return MTLPixelFormatInvalid;

        case FORMAT_RGBA32_FLOAT:   return MTLPixelFormatRGBA32Float;
        case FORMAT_RGBA32_UINT:    return MTLPixelFormatRGBA32Uint;
        case FORMAT_RGBA32_SINT:    return MTLPixelFormatRGBA32Sint;

        // Packed Formats
        case FORMAT_RGB10A2_UNORM:  return MTLPixelFormatRGB10A2Unorm;
        case FORMAT_RGB10A2_UINT:   return MTLPixelFormatRGB10A2Uint;
        case FORMAT_RG11B10_FLOAT:  return MTLPixelFormatRG11B10Float;

        // Depth & Stencil
        case FORMAT_D16_UNORM:      return MTLPixelFormatDepth16Unorm;
        case FORMAT_D32_FLOAT:      return MTLPixelFormatDepth32Float;
        case FORMAT_S8_UINT:        return MTLPixelFormatStencil8;
        case FORMAT_D32_S8_FLOAT:   return MTLPixelFormatDepth32Float_Stencil8;

        // BC (Block Compression - macOS / Apple Silicon Desktop)
        case FORMAT_BC1_RGBA_UNORM: return MTLPixelFormatBC1_RGBA;
        case FORMAT_BC1_RGBA_SRGB:  return MTLPixelFormatBC1_RGBA_sRGB;
        case FORMAT_BC2_UNORM:      return MTLPixelFormatBC2_RGBA;
        case FORMAT_BC2_SRGB:       return MTLPixelFormatBC2_RGBA_sRGB;
        case FORMAT_BC3_UNORM:      return MTLPixelFormatBC3_RGBA;
        case FORMAT_BC3_SRGB:       return MTLPixelFormatBC3_RGBA_sRGB;
        case FORMAT_BC4_UNORM:      return MTLPixelFormatBC4_RUnorm;
        case FORMAT_BC4_SNORM:      return MTLPixelFormatBC4_RSnorm;
        case FORMAT_BC5_UNORM:      return MTLPixelFormatBC5_RGUnorm;
        case FORMAT_BC5_SNORM:      return MTLPixelFormatBC5_RGSnorm;
        case FORMAT_BC6H_UFLOAT:    return MTLPixelFormatBC6H_RGBUfloat;
        case FORMAT_BC6H_SFLOAT:    return MTLPixelFormatBC6H_RGBFloat;
        case FORMAT_BC7_UNORM:      return MTLPixelFormatBC7_RGBAUnorm;
        case FORMAT_BC7_SRGB:       return MTLPixelFormatBC7_RGBAUnorm_sRGB;

        // ASTC Compression (iOS / Mobile)
        case FORMAT_ASTC_4X4_UNORM: return MTLPixelFormatASTC_4x4_LDR;
        case FORMAT_ASTC_4X4_SRGB:  return MTLPixelFormatASTC_4x4_sRGB;
        case FORMAT_ASTC_8X8_UNORM: return MTLPixelFormatASTC_8x8_LDR;
        case FORMAT_ASTC_8X8_SRGB:  return MTLPixelFormatASTC_8x8_sRGB;

        default:                    return MTLPixelFormatInvalid;
    }
}

static inline Format to_format(MTLPixelFormat pixelFormat) {
    switch (pixelFormat) {
        case MTLPixelFormatInvalid:              return FORMAT_UNDEFINED;

        // 8-bit single channel
        case MTLPixelFormatR8Unorm:               return FORMAT_R8_UNORM;
        case MTLPixelFormatR8Snorm:               return FORMAT_R8_SNORM;
        case MTLPixelFormatR8Uint:                return FORMAT_R8_UINT;
        case MTLPixelFormatR8Sint:                return FORMAT_R8_SINT;

        // 8-bit two channel
        case MTLPixelFormatRG8Unorm:              return FORMAT_RG8_UNORM;
        case MTLPixelFormatRG8Snorm:              return FORMAT_RG8_SNORM;
        case MTLPixelFormatRG8Uint:               return FORMAT_RG8_UINT;
        case MTLPixelFormatRG8Sint:               return FORMAT_RG8_SINT;

        // 8-bit four channel (RGBA)
        case MTLPixelFormatRGBA8Unorm:            return FORMAT_RGBA8_UNORM;
        case MTLPixelFormatRGBA8Unorm_sRGB:       return FORMAT_RGBA8_SRGB;
        case MTLPixelFormatRGBA8Snorm:            return FORMAT_RGBA8_SNORM;
        case MTLPixelFormatRGBA8Uint:             return FORMAT_RGBA8_UINT;
        case MTLPixelFormatRGBA8Sint:             return FORMAT_RGBA8_SINT;

        // 8-bit four channel (BGRA)
        case MTLPixelFormatBGRA8Unorm:            return FORMAT_BGRA8_UNORM;
        case MTLPixelFormatBGRA8Unorm_sRGB:       return FORMAT_BGRA8_SRGB;

        // 16-bit single channel
        case MTLPixelFormatR16Float:              return FORMAT_R16_FLOAT;
        case MTLPixelFormatR16Unorm:              return FORMAT_R16_UNORM;
        case MTLPixelFormatR16Uint:               return FORMAT_R16_UINT;
        case MTLPixelFormatR16Sint:               return FORMAT_R16_SINT;

        // 16-bit two channel
        case MTLPixelFormatRG16Float:             return FORMAT_RG16_FLOAT;
        case MTLPixelFormatRG16Unorm:             return FORMAT_RG16_UNORM;
        case MTLPixelFormatRG16Uint:              return FORMAT_RG16_UINT;
        case MTLPixelFormatRG16Sint:              return FORMAT_RG16_SINT;

        // 16-bit four channel
        case MTLPixelFormatRGBA16Float:           return FORMAT_RGBA16_FLOAT;
        case MTLPixelFormatRGBA16Unorm:           return FORMAT_RGBA16_UNORM;
        case MTLPixelFormatRGBA16Uint:            return FORMAT_RGBA16_UINT;
        case MTLPixelFormatRGBA16Sint:            return FORMAT_RGBA16_SINT;

        // 32-bit single channel
        case MTLPixelFormatR32Float:              return FORMAT_R32_FLOAT;
        case MTLPixelFormatR32Uint:               return FORMAT_R32_UINT;
        case MTLPixelFormatR32Sint:               return FORMAT_R32_SINT;

        // 32-bit two channel
        case MTLPixelFormatRG32Float:             return FORMAT_RG32_FLOAT;
        case MTLPixelFormatRG32Uint:              return FORMAT_RG32_UINT;
        case MTLPixelFormatRG32Sint:              return FORMAT_RG32_SINT;

        // 32-bit four channel
        case MTLPixelFormatRGBA32Float:           return FORMAT_RGBA32_FLOAT;
        case MTLPixelFormatRGBA32Uint:            return FORMAT_RGBA32_UINT;
        case MTLPixelFormatRGBA32Sint:            return FORMAT_RGBA32_SINT;

        // Packed formats
        case MTLPixelFormatRGB10A2Unorm:          return FORMAT_RGB10A2_UNORM;
        case MTLPixelFormatRGB10A2Uint:           return FORMAT_RGB10A2_UINT;
        case MTLPixelFormatRG11B10Float:          return FORMAT_RG11B10_FLOAT;

        // Depth / stencil
        case MTLPixelFormatDepth16Unorm:          return FORMAT_D16_UNORM;
        case MTLPixelFormatDepth32Float:          return FORMAT_D32_FLOAT;
        case MTLPixelFormatStencil8:              return FORMAT_S8_UINT;
        case MTLPixelFormatDepth32Float_Stencil8: return FORMAT_D32_S8_FLOAT;

        // BC compressed formats
        case MTLPixelFormatBC1_RGBA:              return FORMAT_BC1_RGBA_UNORM;
        case MTLPixelFormatBC1_RGBA_sRGB:         return FORMAT_BC1_RGBA_SRGB;
        case MTLPixelFormatBC2_RGBA:              return FORMAT_BC2_UNORM;
        case MTLPixelFormatBC2_RGBA_sRGB:         return FORMAT_BC2_SRGB;
        case MTLPixelFormatBC3_RGBA:              return FORMAT_BC3_UNORM;
        case MTLPixelFormatBC3_RGBA_sRGB:         return FORMAT_BC3_SRGB;
        case MTLPixelFormatBC4_RUnorm:            return FORMAT_BC4_UNORM;
        case MTLPixelFormatBC4_RSnorm:            return FORMAT_BC4_SNORM;
        case MTLPixelFormatBC5_RGUnorm:           return FORMAT_BC5_UNORM;
        case MTLPixelFormatBC5_RGSnorm:           return FORMAT_BC5_SNORM;
        case MTLPixelFormatBC6H_RGBUfloat:        return FORMAT_BC6H_UFLOAT;
        case MTLPixelFormatBC6H_RGBFloat:         return FORMAT_BC6H_SFLOAT;
        case MTLPixelFormatBC7_RGBAUnorm:         return FORMAT_BC7_UNORM;
        case MTLPixelFormatBC7_RGBAUnorm_sRGB:    return FORMAT_BC7_SRGB;

        // ASTC compressed formats
        case MTLPixelFormatASTC_4x4_LDR:          return FORMAT_ASTC_4X4_UNORM;
        case MTLPixelFormatASTC_4x4_sRGB:         return FORMAT_ASTC_4X4_SRGB;
        case MTLPixelFormatASTC_8x8_LDR:          return FORMAT_ASTC_8X8_UNORM;
        case MTLPixelFormatASTC_8x8_sRGB:         return FORMAT_ASTC_8X8_SRGB;

        default:                                  return FORMAT_UNDEFINED;
    }
}

typedef NS_OPTIONS(u64, Stage) {
    STAGE_NONE               = 0,
    STAGE_TRANSFER           = 1ULL << 0,
    STAGE_VERTEX             = 1ULL << 1,
    STAGE_FRAGMENT           = 1ULL << 2,
    STAGE_COMPUTE            = 1ULL << 3,
    STAGE_COLOR_OUTPUT        = 1ULL << 4,
    STAGE_HOST               = 1ULL << 5, // Barrier destination only, paired with host_read.
    STAGE_INDIRECT           = 1ULL << 6,
    STAGE_INDEX_INPUT         = 1ULL << 7,
    STAGE_DEPTH_STENCIL_TESTS  = 1ULL << 8,
    STAGE_MESH               = 1ULL << 9,
    STAGE_ALL_COMMANDS        = 1ULL << 10, // All GPU command stages; excludes host.
};

static inline MTLStages to_metal_stages(Stage stage) {
    if (stage & STAGE_ALL_COMMANDS) {
        return MTLStageAll;
    }

    MTLStages mtl_stages = 0;

    if (stage & STAGE_VERTEX) {
        mtl_stages |= MTLStageVertex;
    }
    if (stage & STAGE_FRAGMENT) {
        mtl_stages |= MTLStageFragment;
    }
    if (stage & STAGE_MESH) {
        mtl_stages |= MTLStageMesh;
    }
    if (stage & STAGE_COMPUTE) {
        mtl_stages |= MTLStageDispatch;
    }
    if (stage & STAGE_TRANSFER) {
        mtl_stages |= MTLStageBlit;
    }
    if (stage & STAGE_INDIRECT) {
        mtl_stages |= MTLStageObject;
    }

    return mtl_stages;
}

typedef NS_OPTIONS(u64, Access) {
    ACCESS_NONE             = 0,
    ACCESS_TRANSFER_READ     = 1ULL << 0,
    ACCESS_TRANSFER_WRITE    = 1ULL << 1,
    ACCESS_SHADER_READ       = 1ULL << 2,
    ACCESS_SHADER_WRITE      = 1ULL << 3,
    ACCESS_COLOR_READ        = 1ULL << 4,
    ACCESS_COLOR_WRITE       = 1ULL << 5,
    ACCESS_DEPTH_STENCIL_READ = 1ULL << 6,
    ACCESS_DEPTH_STENCIL_WRITE= 1ULL << 7,
    ACCESS_INDIRECT_READ     = 1ULL << 8,
    ACCESS_INDEX_READ        = 1ULL << 9,
    ACCESS_HOST_READ         = 1ULL << 10,
    ACCESS_DESCRIPTOR_READ   = 1ULL << 11,
};

static inline MTL4VisibilityOptions to_metal_visibility_options(Access before_access, Access after_access) {
    Access combined = before_access | after_access;

    // If no access flags are specified on either side, it is purely an execution barrier
    if (combined == ACCESS_NONE) {
        return MTL4VisibilityOptionNone;
    }

    MTL4VisibilityOptions options = MTL4VisibilityOptionDevice;

    // Host or memory alias synchronization
    if (combined & (ACCESS_HOST_READ | ACCESS_DESCRIPTOR_READ)) {
        options |= MTL4VisibilityOptionResourceAlias;
    }

    return options;
}

typedef NS_ENUM(u8, Texture_Type) {
    TEXTURE_TYPE_ONE_D,
    TEXTURE_TYPE_TWO_D,
    TEXTURE_TYPE_THREE_D,
    TEXTURE_TYPE_CUBE,
    TEXTURE_TYPE_TWO_D_ARRAY,
    TEXTURE_TYPE_CUBE_ARRAY,
};

typedef NS_OPTIONS(u8, Texture_Usage) {
    TEXTURE_USAGE_NONE                     = 0,
    TEXTURE_USAGE_SAMPLED                  = 1u << 0u,
    TEXTURE_USAGE_STORAGE                  = 1u << 1u,
    TEXTURE_USAGE_COLOR_ATTACHMENT         = 1u << 2u,
    TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT = 1u << 3u,
    TEXTURE_USAGE_TRANSFER_SOURCE          = 1u << 4u,
    TEXTURE_USAGE_TRANSFER_DESTINATION     = 1u << 5u,
};

typedef struct Texture_Desc {
    Format        format;
    u32x3         extent;
    u32           mip_levels;
    u32           layer_count;
    Texture_Type  type;
    bool          mutable_format;
    Texture_Usage usage;
    u8            _padding;
} Texture_Desc;

static MTLTextureType to_metal_texture_type(Texture_Type type, u32 layer_count) {
    switch (type) {
    case TEXTURE_TYPE_ONE_D:
        return MTLTextureType1D;
    case TEXTURE_TYPE_TWO_D:
        return (layer_count > 1) ? MTLTextureType2DArray : MTLTextureType2D;
    case TEXTURE_TYPE_THREE_D:
        return MTLTextureType3D;
    case TEXTURE_TYPE_CUBE:
        return (layer_count > 6) ? MTLTextureTypeCubeArray : MTLTextureTypeCube;
    case TEXTURE_TYPE_TWO_D_ARRAY:
        return MTLTextureType2DArray;
    case TEXTURE_TYPE_CUBE_ARRAY:
        return MTLTextureTypeCubeArray;
    default:
        return MTLTextureType2D;
    }
}

static inline Texture_Type to_texture_type(MTLTextureType type) {
    switch (type) {
    case MTLTextureType1D:        return TEXTURE_TYPE_ONE_D;
    case MTLTextureType2D:        return TEXTURE_TYPE_TWO_D;
    case MTLTextureType3D:        return TEXTURE_TYPE_THREE_D;
    case MTLTextureTypeCube:      return TEXTURE_TYPE_CUBE;
    case MTLTextureType2DArray:   return TEXTURE_TYPE_TWO_D_ARRAY;
    case MTLTextureTypeCubeArray: return TEXTURE_TYPE_CUBE_ARRAY;
    default:                      return TEXTURE_TYPE_TWO_D;
    }
}

static MTLTextureUsage to_metal_texture_usage(Texture_Usage usage) {
    MTLTextureUsage mtl_usage = MTLTextureUsageUnknown;

    if (usage & TEXTURE_USAGE_SAMPLED)                  mtl_usage |= MTLTextureUsageShaderRead;
    if (usage & TEXTURE_USAGE_STORAGE)                  mtl_usage |= MTLTextureUsageShaderWrite;
    if (usage & TEXTURE_USAGE_COLOR_ATTACHMENT)          mtl_usage |= MTLTextureUsageRenderTarget;
    if (usage & TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT)  mtl_usage |= MTLTextureUsageRenderTarget;

    return mtl_usage;
}

MTLTextureDescriptor *to_metal_texture_descriptor(Texture_Desc *desc, bool host_visible) {
    MTLTextureDescriptor *mtl_desc = [[MTLTextureDescriptor alloc] init];

    mtl_desc.textureType = to_metal_texture_type(desc->type, desc->layer_count);
    mtl_desc.pixelFormat = to_metal_pixel_format(desc->format);
    mtl_desc.width = desc->extent.x;
    mtl_desc.height = desc->extent.y;

    if (desc->type == TEXTURE_TYPE_THREE_D) {
        mtl_desc.depth = desc->extent.z;
        mtl_desc.arrayLength = 1;
    } else if (desc->type == TEXTURE_TYPE_CUBE || desc->type == TEXTURE_TYPE_CUBE_ARRAY) {
        mtl_desc.depth = 1;
        mtl_desc.arrayLength = desc->layer_count / 6;
        if (mtl_desc.arrayLength == 0) mtl_desc.arrayLength = 1;
    } else {
        mtl_desc.depth = 1;
        mtl_desc.arrayLength = desc->layer_count;
    }

    mtl_desc.mipmapLevelCount = desc->mip_levels;
    mtl_desc.usage = to_metal_texture_usage(desc->usage);

    if (desc->mutable_format) {
        mtl_desc.usage |= MTLTextureUsagePixelFormatView;
    }

    mtl_desc.resourceOptions = host_visible ? MTLResourceStorageModeShared : MTLResourceStorageModePrivate;

    return mtl_desc;
}

typedef NS_ENUM(u32, Texture_Aspect) {
    Texture_Aspect_Automatic = 0,
    Texture_Aspect_Color     = 1,
    Texture_Aspect_Depth     = 2,
    Texture_Aspect_Stencil   = 3,
};

typedef struct Texture_Descriptor_Desc {
    Format format;           // Format_Undefined inherits the texture format.
    Texture_Aspect aspect;   // Automatic selects color, or depth before stencil.
    u32 base_mip;
    u32 mip_count;      // Zero selects every remaining mip level.
    u32 base_layer;     // Vulkan array layer; cube faces are individual layers.
    u32 layer_count;    // Vulkan array layers; zero selects every remaining layer.
} Texture_Descriptor_Desc;

MTLTextureViewDescriptor *to_metal_texture_view_descriptor(id<MTLTexture> texture, Texture_Descriptor_Desc *desc) {
    MTLTextureViewDescriptor *texture_view_descriptor =
        [MTLTextureViewDescriptor new];
    texture_view_descriptor.textureType = texture.textureType;
    if (desc->format != FORMAT_UNDEFINED) {
        texture_view_descriptor.pixelFormat = to_metal_pixel_format(desc->format);
    } else {
        texture_view_descriptor.pixelFormat = texture.pixelFormat;
    }

    u64 max_mips = texture.mipmapLevelCount;
    u64 base_mip = desc->base_mip;
    u64 mip_count = desc->mip_count;

    if (mip_count == 0 || (base_mip + mip_count > max_mips)) {
        mip_count = max_mips > base_mip ? (max_mips - base_mip) : 1;
    }

    texture_view_descriptor.levelRange = NSMakeRange(base_mip, mip_count);

    u64 max_layers = texture.arrayLength;
    if (texture.textureType == MTLTextureTypeCube ||
        texture.textureType == MTLTextureTypeCubeArray) {
        max_layers *= 6;
    }

    NSUInteger base_layer = desc->base_layer;
    NSUInteger layer_count = desc->layer_count;

    if (layer_count == 0 || (base_layer + layer_count > max_layers)) {
        layer_count = max_layers > base_layer ? (max_layers - base_layer) : 1;
    }
    texture_view_descriptor.sliceRange = NSMakeRange(base_layer, layer_count);

    return texture_view_descriptor;
}

typedef NS_ENUM(u8, Filter) {
    FilterNearest = 0,
    FilterLinear  = 1,
};

typedef NS_ENUM(u8, Address_Mode) {
    AddressModeRepeat = 0,
    AddressModeMirroredRepeat = 1,
    AddressModeClampToEdge = 2,
};

typedef NS_ENUM(u8, Compare_Op) {
    CompareOpNever        = 0,
    CompareOpLess         = 1,
    CompareOpEqual        = 2,
    CompareOpLessEqual    = 3,
    CompareOpGreater      = 4,
    CompareOpNotEqual     = 5,
    CompareOpGreaterEqual = 6,
    CompareOpAlways       = 7,
};

typedef struct Sampler_Desc {
    Filter min_filter;
    Filter mag_filter;
    Filter mip_filter;
    Address_Mode address_u;
    Address_Mode address_v;
    Address_Mode address_w;
    bool anisotropic;               // Uses the API's fixed 4x profile.
    bool compare_enabled;
    Compare_Op compare;
} Sampler_Desc;

static inline MTLSamplerMinMagFilter convert_filter(Filter filter) {
    switch (filter) {
    case FilterNearest: return MTLSamplerMinMagFilterNearest;
    case FilterLinear:  return MTLSamplerMinMagFilterLinear;
    }
}

static inline MTLSamplerMipFilter convert_mip_filter(Filter filter) {
    switch (filter) {
    case FilterNearest: return MTLSamplerMipFilterNearest;
    case FilterLinear:  return MTLSamplerMipFilterLinear;
    }
}

static inline MTLSamplerAddressMode convert_address_mode(Address_Mode mode) {
    switch (mode) {
    case AddressModeRepeat:         return MTLSamplerAddressModeRepeat;
    case AddressModeMirroredRepeat: return MTLSamplerAddressModeMirrorRepeat;
    case AddressModeClampToEdge:    return MTLSamplerAddressModeClampToEdge;
    }
}

static inline MTLCompareFunction convert_compare_op(Compare_Op op) {
    switch (op) {
    case CompareOpNever:        return MTLCompareFunctionNever;
    case CompareOpLess:         return MTLCompareFunctionLess;
    case CompareOpEqual:        return MTLCompareFunctionEqual;
    case CompareOpLessEqual:    return MTLCompareFunctionLessEqual;
    case CompareOpGreater:      return MTLCompareFunctionGreater;
    case CompareOpNotEqual:     return MTLCompareFunctionNotEqual;
    case CompareOpGreaterEqual: return MTLCompareFunctionGreaterEqual;
    case CompareOpAlways:       return MTLCompareFunctionAlways;
    }
}

static MTLSamplerDescriptor *to_metal_sampler_descriptor(Sampler_Desc * desc) {
    MTLSamplerDescriptor *mtl_desc = [[MTLSamplerDescriptor alloc] init];

    mtl_desc.minFilter = convert_filter(desc->min_filter);
    mtl_desc.magFilter = convert_filter(desc->mag_filter);
    mtl_desc.mipFilter = convert_mip_filter(desc->mip_filter);

    mtl_desc.sAddressMode = convert_address_mode(desc->address_u);
    mtl_desc.tAddressMode = convert_address_mode(desc->address_v);
    mtl_desc.rAddressMode = convert_address_mode(desc->address_w);

    mtl_desc.maxAnisotropy = desc->anisotropic ? 4 : 1;

    if (desc->compare_enabled) {
        mtl_desc.compareFunction = convert_compare_op(desc->compare);
    } else {
        mtl_desc.compareFunction = MTLCompareFunctionNever;
    }

    mtl_desc.supportArgumentBuffers = YES;

    return mtl_desc;
}

typedef NS_ENUM(u8, Load_Op) {
    LOAD_OP_LOAD = 0,
    LOAD_OP_CLEAR,
    LOAD_OP_DISCARD,
};

typedef NS_ENUM(u8, Store_Op) {
    STORE_OP_STORE = 0,
    STORE_OP_DISCARD,
};

typedef struct Clear_Color {
    float x;
    float y;
    float z;
    float w;
} Clear_Color;

typedef struct Texture {
    Format         format;
    u32            width;
    u32            height;
    u32            depth;
    u32            layer_count;
    Texture_Type   type;
    u8             _padding0;
    u16            _padding1;
    id<MTLTexture> handle;
    MTLResourceID  resource_id;
} Texture;

typedef struct Render_View {
    id<MTLTexture> handle;
} Render_View;

typedef struct Color_Attachment {
    Render_View render_view;
    Clear_Color clear;
    Load_Op     load;
    Store_Op    store;
    u16         _padding0;
    u32         _padding1;
} Color_Attachment;

typedef struct Depth_Attachment {
    Render_View render_view;
    float    clear;
    Load_Op  load;
    Store_Op store;
    u16      _padding;
} Depth_Attachment;

typedef struct Stencil_Attachment {
    Render_View render_view;
    u8       clear;
    Load_Op  load;
    Store_Op store;
    u8       _padding0;
    u32      _padding1;
} Stencil_Attachment;

typedef struct Rendering_Desc {
    Color_Attachment       colors[8];
    Depth_Attachment       depth;
    Stencil_Attachment     stencil;
} Rendering_Desc;

// Order matches MTLPrimitiveType, so conversion is a cast.
typedef NS_ENUM(u8, Primitive_Type) {
    PRIMITIVE_TYPE_POINT          = 0,
    PRIMITIVE_TYPE_LINE           = 1,
    PRIMITIVE_TYPE_LINE_STRIP     = 2,
    PRIMITIVE_TYPE_TRIANGLE       = 3,
    PRIMITIVE_TYPE_TRIANGLE_STRIP = 4,
};

typedef NS_ENUM(u8, Index_Type) {
    INDEX_TYPE_U16 = 0,
    INDEX_TYPE_U32 = 1,
};

typedef NS_ENUM(u8, Cull_Mode) {
    CULL_MODE_NONE              = 0,
    CULL_MODE_CLOCKWISE         = 1,
    CULL_MODE_COUNTER_CLOCKWISE = 2,
};

typedef NS_ENUM(u8, Blend_Factor) {
    BLEND_FACTOR_ZERO                          = 0,
    BLEND_FACTOR_ONE                           = 1,
    BLEND_FACTOR_SOURCE_COLOR                  = 2,
    BLEND_FACTOR_ONE_MINUS_SOURCE_COLOR        = 3,
    BLEND_FACTOR_DESTINATION_COLOR             = 4,
    BLEND_FACTOR_ONE_MINUS_DESTINATION_COLOR   = 5,
    BLEND_FACTOR_SOURCE_ALPHA                  = 6,
    BLEND_FACTOR_ONE_MINUS_SOURCE_ALPHA        = 7,
    BLEND_FACTOR_DESTINATION_ALPHA             = 8,
    BLEND_FACTOR_ONE_MINUS_DESTINATION_ALPHA   = 9,
    BLEND_FACTOR_SOURCE_ALPHA_SATURATE         = 10,
};

typedef NS_ENUM(u8, Blend_Op) {
    BLEND_OP_ADD              = 0,
    BLEND_OP_SUBTRACT         = 1,
    BLEND_OP_REVERSE_SUBTRACT = 2,
    BLEND_OP_MINIMUM          = 3,
    BLEND_OP_MAXIMUM          = 4,
};

typedef struct Blend_Component_State {
    Blend_Factor source;
    Blend_Factor destination;
    Blend_Op     operation;
} Blend_Component_State;

typedef struct Blend_State {
    bool                  enabled;
    Blend_Component_State color;
    Blend_Component_State alpha;
} Blend_State;

typedef struct Color_Target_Desc {
    Format      format;     // FORMAT_UNDEFINED means no attachment at this index.
    Blend_State blend;
    u8          write_mask;
} Color_Target_Desc;

typedef struct Shader_Stage {
    Array_View code;        // [] u8 in Jai. Metallib bytecode.
    Array_View entry_point; // string in Jai. Not NUL-terminated, use .count.
    u32x3      threadgroup_size;
    u32        _padding;
} Shader_Stage;

typedef struct Graphics_PSO_Desc {
    Shader_Stage        vertex;
    Shader_Stage        fragment;
    Color_Target_Desc   color_targets[8];
    Format              depth_format;   // FORMAT_UNDEFINED means no depth attachment.
    Format              stencil_format; // FORMAT_UNDEFINED means no stencil attachment.
} Graphics_PSO_Desc;

typedef struct Viewport {
    float x;
    float y;
    float width;
    float height;
    float min_depth;
    float max_depth;
} Viewport;

typedef struct Scissor {
    s32 x;
    s32 y;
    u32 width;
    u32 height;
} Scissor;

// NOTE: Stencil_Op's order matches MTLStencilOperation, and
// Compare_Op's order matches MTLCompareFunction.
typedef NS_ENUM(u8, Stencil_Op) {
    STENCIL_OP_KEEP             = 0,
    STENCIL_OP_ZERO             = 1,
    STENCIL_OP_REPLACE          = 2,
    STENCIL_OP_INCREMENT_CLAMP  = 3,
    STENCIL_OP_DECREMENT_CLAMP  = 4,
    STENCIL_OP_INVERT           = 5,
    STENCIL_OP_INCREMENT_WRAP   = 6,
    STENCIL_OP_DECREMENT_WRAP   = 7,
};

typedef struct Stencil_Face_State {
    Compare_Op compare;
    Stencil_Op fail;
    Stencil_Op pass;
    Stencil_Op depth_fail;
} Stencil_Face_State;

typedef struct Depth_Stencil_Desc {
    bool               depth_test;
    bool               depth_write;
    Compare_Op         depth_compare;
    bool               stencil_test;
    u8                 stencil_read_mask;
    u8                 stencil_write_mask;
    Stencil_Face_State front;
    Stencil_Face_State back;
} Depth_Stencil_Desc;

// NOTE: Blend_Factor's order is NOT MTLBlendFactor's order (Metal puts
// SourceAlpha before DestinationColor), so this must stay a switch,
// never a cast.
static inline MTLBlendFactor to_metal_blend_factor(Blend_Factor factor) {
    switch (factor) {
        case BLEND_FACTOR_ZERO:                          return MTLBlendFactorZero;
        case BLEND_FACTOR_ONE:                           return MTLBlendFactorOne;
        case BLEND_FACTOR_SOURCE_COLOR:                  return MTLBlendFactorSourceColor;
        case BLEND_FACTOR_ONE_MINUS_SOURCE_COLOR:        return MTLBlendFactorOneMinusSourceColor;
        case BLEND_FACTOR_DESTINATION_COLOR:             return MTLBlendFactorDestinationColor;
        case BLEND_FACTOR_ONE_MINUS_DESTINATION_COLOR:   return MTLBlendFactorOneMinusDestinationColor;
        case BLEND_FACTOR_SOURCE_ALPHA:                  return MTLBlendFactorSourceAlpha;
        case BLEND_FACTOR_ONE_MINUS_SOURCE_ALPHA:        return MTLBlendFactorOneMinusSourceAlpha;
        case BLEND_FACTOR_DESTINATION_ALPHA:             return MTLBlendFactorDestinationAlpha;
        case BLEND_FACTOR_ONE_MINUS_DESTINATION_ALPHA:   return MTLBlendFactorOneMinusDestinationAlpha;
        case BLEND_FACTOR_SOURCE_ALPHA_SATURATE:         return MTLBlendFactorSourceAlphaSaturated;
        default:                                         return MTLBlendFactorOne;
    }
}

static inline MTLBlendOperation to_metal_blend_operation(Blend_Op op) {
    switch (op) {
        case BLEND_OP_ADD:              return MTLBlendOperationAdd;
        case BLEND_OP_SUBTRACT:         return MTLBlendOperationSubtract;
        case BLEND_OP_REVERSE_SUBTRACT: return MTLBlendOperationReverseSubtract;
        case BLEND_OP_MINIMUM:          return MTLBlendOperationMin;
        case BLEND_OP_MAXIMUM:          return MTLBlendOperationMax;
        default:                        return MTLBlendOperationAdd;
    }
}

// Assumes write_mask is R=1, G=2, B=4, A=8 (Vulkan/NoGraphicsAPI order).
// MTLColorWriteMask is the reverse: Red=8, Green=4, Blue=2, Alpha=1,
// so 0xf happens to agree but e.g. "red only" does not. If write_mask
// was already meant in Metal order, delete this conversion.
static inline MTLColorWriteMask to_metal_color_write_mask(u8 write_mask) {
    MTLColorWriteMask mask = MTLColorWriteMaskNone;
    if (write_mask & 0x1) mask |= MTLColorWriteMaskRed;
    if (write_mask & 0x2) mask |= MTLColorWriteMaskGreen;
    if (write_mask & 0x4) mask |= MTLColorWriteMaskBlue;
    if (write_mask & 0x8) mask |= MTLColorWriteMaskAlpha;
    return mask;
}

// code is metallib bytecode; entry_point is a Jai string, not
// NUL-terminated. Returns nil (and logs) on failure; caller owns the
// returned descriptor. An empty code slice means "no such stage".
static MTL4LibraryFunctionDescriptor *to_metal_function_descriptor(Shader_Stage *stage) {
    if (stage->code.count == 0) {
        return nil;
    }

    NSError *error = nil;
    dispatch_data_t data = dispatch_data_create(stage->code.data,
                                                stage->code.count,
                                                NULL,
                                                DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    id<MTLLibrary> library = [metal_gpu_context.device newLibraryWithData:data
                                                        error:&error];
    dispatch_release(data);
    if (library == nil) {
        NSLog(@"Error creating library from metallib data. %@", error);
        return nil;
    }

    NSString *name = [[NSString alloc] initWithBytes:stage->entry_point.data
                                              length:stage->entry_point.count
                                            encoding:NSUTF8StringEncoding];

    MTL4LibraryFunctionDescriptor *descriptor =
        [MTL4LibraryFunctionDescriptor new];
    descriptor.library = library;
    descriptor.name = name;

    [name release];
    [library release];
    return descriptor;
}

static inline MTLLoadAction to_metal_load_action(Load_Op op) {
    switch (op) {
        case LOAD_OP_LOAD:    return MTLLoadActionLoad;
        case LOAD_OP_CLEAR:   return MTLLoadActionClear;
        case LOAD_OP_DISCARD: return MTLLoadActionDontCare;
        default:              return MTLLoadActionDontCare;
    }
}

static inline MTLStoreAction to_metal_store_action(Store_Op op) {
    switch (op) {
        case STORE_OP_STORE:   return MTLStoreActionStore;
        case STORE_OP_DISCARD: return MTLStoreActionDontCare;
        default:               return MTLStoreActionDontCare;
    }
}

static inline MTLClearColor to_metal_clear_color(Clear_Color color) {
    return MTLClearColorMake(color.x, color.y, color.z, color.w);
}

//// Code exposed to Jai
void get_texture_size_align(Texture_Desc *desc, bool host_visible, u64 *size, u64 *align) {
    MTLTextureDescriptor *texture_descriptor =
        to_metal_texture_descriptor(desc, host_visible);

    MTLSizeAndAlign size_align =
        [metal_gpu_context.device heapTextureSizeAndAlignWithDescriptor:texture_descriptor];
    [texture_descriptor release];

    *size = size_align.size;
    *align = size_align.align;
}

void add_resident(id<MTLAllocation> allocation) {
    [metal_gpu_context.residency_set addAllocation:allocation];
    [metal_gpu_context.residency_set commit];
}

void remove_resident(id<MTLAllocation> allocation) {
    [metal_gpu_context.residency_set removeAllocation:allocation];
    [metal_gpu_context.residency_set commit];
}

id<MTLHeap> create_metal_heap(u64 size, bool host_visible) {
    MTLResourceOptions resource_options = host_visible ? MTLResourceStorageModeShared : MTLResourceStorageModePrivate;

    MTLHeapDescriptor *heap_descriptor = [MTLHeapDescriptor new];
    heap_descriptor.size = size;
    heap_descriptor.resourceOptions = resource_options;
    heap_descriptor.type = MTLHeapTypePlacement;

    MTLSizeAndAlign size_and_align = [metal_gpu_context.device
        heapBufferSizeAndAlignWithLength:size
                                 options:resource_options];
    heap_descriptor.size = size_and_align.size;

    id<MTLHeap> heap = [metal_gpu_context.device newHeapWithDescriptor:heap_descriptor];
    [heap_descriptor release];

    if (heap == nil) {
        NSLog(@"Cannot create metal heap");
        return nil;
    }

    return heap;
}

u64 heap_size(id<MTLHeap> heap) {
    return heap.size;
}

id<MTLBuffer> create_metal_buffer(u64 size, void **cpu, u64 *gpu) {
    id<MTLBuffer> buffer = [metal_gpu_context.device newBufferWithLength:size
                                                    options:MTLResourceStorageModeShared];

    *cpu = buffer.contents;
    *gpu = buffer.gpuAddress;

    return buffer;
}

id<MTLTextureViewPool> create_metal_texture_view_pool(u64 size, u64 *base_resource_id) {
    NSError *error = nil;

    MTLResourceViewPoolDescriptor *texture_view_pool_descriptor = [MTLResourceViewPoolDescriptor new];
    texture_view_pool_descriptor.resourceViewCount = size;

    id<MTLTextureViewPool> texture_view_pool = [metal_gpu_context.device newTextureViewPoolWithDescriptor:texture_view_pool_descriptor
                                            error:&error];
    if (error != nil) {
        NSLog(@"Cannot create texture view pool. %@", error);
        return nil;
    }
    [texture_view_pool_descriptor release];

    *base_resource_id = texture_view_pool.baseResourceID._impl;

    return texture_view_pool;
}

void write_metal_texture_view(id<MTLTextureViewPool> pool, u64 index, id<MTLTexture> texture, Texture_Descriptor_Desc *desc) {
    MTLTextureViewDescriptor *descriptor = to_metal_texture_view_descriptor(texture, desc);
    [pool setTextureView:texture
              descriptor:descriptor
                 atIndex:index];
    [descriptor release];
}

void copy_metal_texture_view(id<MTLTextureViewPool> source, u64 source_index, id<MTLTextureViewPool> destination, u64 destination_index, u64 count) {
    [destination copyResourceViewsFromPool:source
                               sourceRange:NSMakeRange(source_index, count)
                          destinationIndex:destination_index];
}

id<MTLSamplerState> create_metal_sampler_state(Sampler_Desc *desc, u64 *resource_id) {
    MTLSamplerDescriptor *descriptor = to_metal_sampler_descriptor(desc);
    id<MTLSamplerState> sampler_state = [metal_gpu_context.device newSamplerStateWithDescriptor:descriptor];
    [descriptor release];
    *resource_id = sampler_state.gpuResourceID._impl;
    return sampler_state;
}

id<MTLTexture> create_metal_texture(id<MTLHeap> texture_heap, u64 offset, bool host_visible, Texture_Desc *desc) {
    MTLTextureDescriptor *descriptor = to_metal_texture_descriptor(desc, host_visible);
    id<MTLTexture> texture = [texture_heap
        newTextureWithDescriptor:descriptor
                          offset:offset];
    [descriptor release];

    return texture;
}

u32x3 get_metal_texture_extent(id<MTLTexture> texture) {
    u32x3 extent = {};
    extent.x = texture.width;
    extent.y = texture.height;
    extent.z = texture.depth;

    return extent;
}

Format get_metal_texture_format(id<MTLTexture> texture) {
    return to_format(texture.pixelFormat);
}

u32 get_metal_texture_layer(id<MTLTexture> texture) {
    switch (texture.textureType) {
    case MTLTextureType1DArray:
    case MTLTextureType2DArray:
    case MTLTextureType2DMultisampleArray:
        return (u32)texture.arrayLength;

    case MTLTextureTypeCube:
        return 6;

    case MTLTextureTypeCubeArray:
        return (u32)(texture.arrayLength * 6);

    case MTLTextureType3D:
    case MTLTextureType1D:
    case MTLTextureType2D:
    case MTLTextureType2DMultisample:
    case MTLTextureTypeTextureBuffer:
    default:
        return 1;
    }
}

Texture_Type get_metal_texture_type(id<MTLTexture> texture) {
    return to_texture_type(texture.textureType);
}

u64 get_metal_texture_resource_id(id<MTLTexture> texture) {
    return texture.gpuResourceID._impl;
}

id<MTL4CommandAllocator> create_metal_command_allocator() {
    return [metal_gpu_context.device newCommandAllocator];
}

void reset_metal_command_allocator(id<MTL4CommandAllocator> command_allocator) {
    [command_allocator reset];
}

id<MTL4CommandBuffer> create_metal_command_buffer() {
    return [metal_gpu_context.device newCommandBuffer];
}

void begin_metal_command_buffer(id<MTL4CommandBuffer> command_buffer, id<MTL4CommandAllocator> command_allocator) {
    [command_buffer beginCommandBufferWithAllocator:command_allocator];
}

void end_metal_command_buffer(id<MTL4CommandBuffer> command_buffer) {
    [command_buffer endCommandBuffer];
}

id<MTLSharedEvent> create_metal_shared_event(u64 initial_value) {
    id<MTLSharedEvent> event = [metal_gpu_context.device newSharedEvent];
    event.signaledValue = initial_value;

    return event;
}

u64 get_metal_shared_event_value(id<MTLSharedEvent> shared_event) {
    return shared_event.signaledValue;
}

void wait_shared_event(id<MTLSharedEvent> shared_event, u64 value, u64 timeout) {
    [shared_event waitUntilSignaledValue:value timeoutMS:timeout];
}

void queue_wait_event(id<MTLEvent> event, u64 value) {
    [metal_gpu_context.queue waitForEvent:event value:value];
}

void queue_signal_event(id<MTLEvent> event, u64 value) {
    [metal_gpu_context.queue signalEvent:event value:value];
}

void commit_command_buffers(Array_View command_buffers) {
    [metal_gpu_context.queue commit:(id<MTL4CommandBuffer>*) command_buffers.data
                 count:command_buffers.count];
}

id<CAMetalDrawable> next_drawable(Metal_Swapchain *swapchain, id<MTLTexture> *texture) {
    id<CAMetalDrawable> drawable = [swapchain->layer nextDrawable];

    *texture = drawable.texture;

    return drawable;
}

void wait_drawable(id<CAMetalDrawable> drawable) {
    [metal_gpu_context.queue waitForDrawable:drawable];
}

void signal_drawable(id<CAMetalDrawable> drawable) {
    [metal_gpu_context.queue signalDrawable:drawable];
}

void present_drawable(id<CAMetalDrawable> drawable) {
    [drawable present];
}

id<MTL4RenderCommandEncoder> begin_metal_render_encoder(id<MTL4CommandBuffer> command_buffer, Rendering_Desc *desc) {
    // A fresh descriptor per pass: attachments come from desc, not from
    // the swapchain, so offscreen passes and interleaved recording work.
    MTL4RenderPassDescriptor *render_pass_descriptor = [MTL4RenderPassDescriptor new];
    for (s64 i = 0; i < 8; i++) {
        Color_Attachment *color = &desc->colors[i];

        MTLRenderPassColorAttachmentDescriptor *color_attachment = render_pass_descriptor.colorAttachments[i];
        if (color->render_view.handle != nil) {
            color_attachment.texture = color->render_view.handle;
            color_attachment.loadAction  = to_metal_load_action(color->load);
            color_attachment.storeAction = to_metal_store_action(color->store);
            color_attachment.clearColor  = to_metal_clear_color(color->clear);
        } else {
            color_attachment.texture     = nil;
            color_attachment.loadAction  = MTLLoadActionDontCare;
            color_attachment.storeAction = MTLStoreActionDontCare;
            color_attachment.clearColor  = MTLClearColorMake(0, 0, 0, 1.0);
        }
    }

    MTLRenderPassDepthAttachmentDescriptor *depth_attachment = render_pass_descriptor.depthAttachment;
    if (desc->depth.render_view.handle != nil) {
        depth_attachment.texture     = desc->depth.render_view.handle;
        depth_attachment.loadAction  = to_metal_load_action(desc->depth.load);
        depth_attachment.storeAction = to_metal_store_action(desc->depth.store);
        depth_attachment.clearDepth  = (double)desc->depth.clear;
    } else {
        depth_attachment.texture     = nil;
        depth_attachment.loadAction  = MTLLoadActionDontCare;
        depth_attachment.storeAction = MTLStoreActionDontCare;
        depth_attachment.clearDepth  = 1.0;
    }

    MTLRenderPassStencilAttachmentDescriptor *stencil_attachment = render_pass_descriptor.stencilAttachment;
    if (desc->stencil.render_view.handle != nil) {
        stencil_attachment.texture      = desc->stencil.render_view.handle;
        stencil_attachment.loadAction   = to_metal_load_action(desc->stencil.load);
        stencil_attachment.storeAction  = to_metal_store_action(desc->stencil.store);
        stencil_attachment.clearStencil = (uint32_t)desc->stencil.clear;
    } else {
        stencil_attachment.texture      = nil;
        stencil_attachment.loadAction   = MTLLoadActionDontCare;
        stencil_attachment.storeAction  = MTLStoreActionDontCare;
        stencil_attachment.clearStencil = 0;
    }

    id<MTL4RenderCommandEncoder> render_command_encoder = [command_buffer renderCommandEncoderWithDescriptor:render_pass_descriptor];
    [render_pass_descriptor release];
    return render_command_encoder;
}

void end_encoder(id<MTL4CommandEncoder> encoder) {
    [encoder endEncoding];
}

id<MTL4ComputeCommandEncoder> begin_compute_encoder(id<MTL4CommandBuffer> command_buffer) {
    id<MTL4ComputeCommandEncoder> encoder = [command_buffer computeCommandEncoder];

    return encoder;
}

id<MTLRenderPipelineState> create_metal_render_pipeline_state(Graphics_PSO_Desc *desc) {
    MTL4LibraryFunctionDescriptor *vertex =
        to_metal_function_descriptor(&desc->vertex);
    if (vertex == nil) {
        NSLog(@"Graphics_PSO_Desc has no usable vertex stage");
        return nil;
    }
    // Empty fragment code is allowed: depth-only / vertex-only PSO.
    MTL4LibraryFunctionDescriptor *fragment =
        to_metal_function_descriptor(&desc->fragment);

    MTL4RenderPipelineDescriptor *pipeline_descriptor =
        [MTL4RenderPipelineDescriptor new];
    pipeline_descriptor.vertexFunctionDescriptor = vertex;
    pipeline_descriptor.fragmentFunctionDescriptor = fragment;

    for (s64 i = 0; i < 8; i++) {
        Color_Target_Desc *target = &desc->color_targets[i];
        if (target->format == FORMAT_UNDEFINED) continue;
        MTL4RenderPipelineColorAttachmentDescriptor *attachment =
            pipeline_descriptor.colorAttachments[i];

        attachment.pixelFormat = to_metal_pixel_format(target->format);
        attachment.writeMask = to_metal_color_write_mask(target->write_mask);
        attachment.blendingState = target->blend.enabled
            ? MTL4BlendStateEnabled
            : MTL4BlendStateDisabled;
        attachment.sourceRGBBlendFactor =
            to_metal_blend_factor(target->blend.color.source);
        attachment.destinationRGBBlendFactor =
            to_metal_blend_factor(target->blend.color.destination);
        attachment.rgbBlendOperation =
            to_metal_blend_operation(target->blend.color.operation);
        attachment.sourceAlphaBlendFactor =
            to_metal_blend_factor(target->blend.alpha.source);
        attachment.destinationAlphaBlendFactor =
            to_metal_blend_factor(target->blend.alpha.destination);
        attachment.alphaBlendOperation =
            to_metal_blend_operation(target->blend.alpha.operation);
    }

    // Deliberately unused here:
    // - depth_format / stencil_format: MTL4RenderPipelineDescriptor has
    //   no depth/stencil attachment pixel formats; Metal 4 infers them
    //   from the render pass. Keep the fields for validation or for a
    //   future specialization pass, but they do not bake into the PSO.
    // - threadgroup_size: only meaningful for compute/mesh stages.

    NSError *error = nil;
    id<MTLRenderPipelineState> pipeline_state = [metal_gpu_context.compiler
        newRenderPipelineStateWithDescriptor:pipeline_descriptor
                        compilerTaskOptions:nil
                                      error:&error];

    [pipeline_descriptor release];
    [fragment release];
    [vertex release];

    if (pipeline_state == nil) {
        NSLog(@"Error creating graphics PSO. %@", error);
    }
    return pipeline_state;
}

id<MTLComputePipelineState> create_metal_compute_pipeline_state(Shader_Stage *stage) {
    MTL4LibraryFunctionDescriptor *compute =
        to_metal_function_descriptor(stage);
    if (compute == nil) {
        NSLog(@"Shader_Stage has no usable compute stage");
        return nil;
    }

    MTL4ComputePipelineDescriptor *pipeline_descriptor =
        [MTL4ComputePipelineDescriptor new];
    pipeline_descriptor.computeFunctionDescriptor = compute;
    pipeline_descriptor.requiredThreadsPerThreadgroup = MTLSizeMake(
        stage->threadgroup_size.x,
        stage->threadgroup_size.y,
        stage->threadgroup_size.z);

    NSError *error = nil;
    id<MTLComputePipelineState> pipeline_state = [metal_gpu_context.compiler
        newComputePipelineStateWithDescriptor:pipeline_descriptor
                         compilerTaskOptions:nil
                                       error:&error];

    [pipeline_descriptor release];
    [compute release];

    if (pipeline_state == nil) {
        NSLog(@"Error creating compute PSO. %@", error);
    }
    return pipeline_state;
}

void bind_metal_render_pipeline_state(id<MTL4RenderCommandEncoder> encoder,
                           id<MTLRenderPipelineState> pso) {
    [encoder setRenderPipelineState:pso];
}

void bind_metal_compute_pipeline_state(id<MTL4ComputeCommandEncoder> encoder,
                            id<MTLComputePipelineState> pso) {
    [encoder setComputePipelineState:pso];
}

// Front faces are counter-clockwise (Metal's default winding), so
// culling clockwise triangles means culling back faces.
void set_metal_cull_mode(id<MTL4RenderCommandEncoder> encoder, Cull_Mode cull) {
    [encoder setCullMode:cull == CULL_MODE_NONE ? MTLCullModeNone :
                         cull == CULL_MODE_CLOCKWISE ? MTLCullModeBack :
                                                       MTLCullModeFront];
}

void set_metal_depth_bias(id<MTL4RenderCommandEncoder> encoder,
                          float constant, float clamp, float slope) {
    [encoder setDepthBias:constant slopeScale:slope clamp:clamp];
}

void set_metal_viewport(id<MTL4RenderCommandEncoder> encoder, Viewport *viewport) {
    // The API viewport has a top-left origin (like Vulkan); Metal's
    // is bottom-left, so flip y and negate the height.
    [encoder setViewport:(MTLViewport){
        viewport->x,
        (double)viewport->y + viewport->height,
        viewport->width,
        -(double)viewport->height,
        viewport->min_depth,
        viewport->max_depth,
    }];
}

void set_metal_scissor(id<MTL4RenderCommandEncoder> encoder, Scissor *scissor) {
    [encoder setScissorRect:(MTLScissorRect){
        (NSUInteger)scissor->x,
        (NSUInteger)scissor->y,
        scissor->width,
        scissor->height,
    }];
}

static void to_metal_stencil_descriptor(MTLStencilDescriptor *desc,
                                        Stencil_Face_State *face,
                                        Depth_Stencil_Desc *state) {
    desc.stencilCompareFunction    = (MTLCompareFunction)face->compare;
    desc.stencilFailureOperation   = (MTLStencilOperation)face->fail;
    desc.depthFailureOperation     = (MTLStencilOperation)face->depth_fail;
    desc.depthStencilPassOperation = (MTLStencilOperation)face->pass;
    desc.readMask                  = state->stencil_read_mask;
    desc.writeMask                 = state->stencil_write_mask;
}

id<MTLDepthStencilState> create_metal_depth_stencil_state(Depth_Stencil_Desc *desc) {
    MTLDepthStencilDescriptor *descriptor = [MTLDepthStencilDescriptor new];
    descriptor.depthCompareFunction = desc->depth_test
        ? (MTLCompareFunction)desc->depth_compare
        : MTLCompareFunctionAlways;
    descriptor.depthWriteEnabled = desc->depth_write && desc->depth_test;
    if (desc->stencil_test) {
        MTLStencilDescriptor *front = [MTLStencilDescriptor new];
        MTLStencilDescriptor *back  = [MTLStencilDescriptor new];
        to_metal_stencil_descriptor(front, &desc->front, desc);
        to_metal_stencil_descriptor(back, &desc->back, desc);
        descriptor.frontFaceStencil = front;
        descriptor.backFaceStencil  = back;
        [front release];
        [back release];
    }
    id<MTLDepthStencilState> state =
        [metal_gpu_context.device newDepthStencilStateWithDescriptor:descriptor];
    [descriptor release];
    return state;
}

void set_metal_depth_stencil_state(id<MTL4RenderCommandEncoder> encoder,
                                   id<MTLDepthStencilState> state) {
    [encoder setDepthStencilState:state];
}

void set_metal_stencil_reference(id<MTL4RenderCommandEncoder> encoder,
                                 u8 front, u8 back) {
    [encoder setStencilFrontReferenceValue:front backReferenceValue:back];
}

static MTLStages metal_barrier_stages(Stage stages, bool source) {
    if (stages & STAGE_ALL_COMMANDS) return MTLStageAll;
    const MTLStages raster   = MTLStageFragment | MTLStageTile;
    const MTLStages geometry = MTLStageVertex | MTLStageObject | MTLStageMesh;
    MTLStages result = 0;
    // Preserve Vulkan's logical execution scopes without joining its
    // alternative graphics/compute branches: a before scope includes
    // logically earlier stages, an after scope logically later ones.
    if (stages & STAGE_INDIRECT)
        result |= geometry | MTLStageDispatch | (source ? 0 : raster);
    if (stages & (STAGE_INDEX_INPUT | STAGE_VERTEX))
        result |= MTLStageVertex | (source ? 0 : raster);
    if (stages & STAGE_MESH)
        result |= MTLStageMesh | (source ? MTLStageObject : raster);
    if (stages & (STAGE_DEPTH_STENCIL_TESTS | STAGE_FRAGMENT | STAGE_COLOR_OUTPUT))
        result |= raster | (source ? geometry : 0);
    if (stages & STAGE_COMPUTE)
        result |= MTLStageDispatch;
    if (stages & STAGE_TRANSFER)
        result |= MTLStageBlit;
    return result;
}

// Returns whether a barrier was encoded; a no-op barrier leaves
// the encoder open, like the reference.
bool metal_barrier(id<MTL4ComputeCommandEncoder> encoder,
                   Stage before, Access before_access,
                   Stage after, Access after_access) {
    (void)after_access;
    MTLStages source      = metal_barrier_stages(before, true);
    MTLStages destination = metal_barrier_stages(after, false);
    // A host-only destination blocks no future GPU stages; host
    // visibility comes from shared-event completion.
    if (!source || !destination) return false;
    const Access writes = ACCESS_TRANSFER_WRITE | ACCESS_SHADER_WRITE |
                          ACCESS_COLOR_WRITE | ACCESS_DEPTH_STENCIL_WRITE;
    MTL4VisibilityOptions visibility = (before_access & writes)
        ? MTL4VisibilityOptionDevice
        : MTL4VisibilityOptionNone;
    [encoder barrierAfterStages:source
            beforeQueueStages:destination
            visibilityOptions:visibility];
    return true;
}

GPU_Allocation metal_allocate(u64 bytes, bool host_visible) {
    GPU_Allocation allocation = {};
    allocation.buffer =
        [metal_gpu_context.device
            newBufferWithLength:bytes
            options: host_visible ? MTLResourceStorageModeShared : MTLResourceStorageModePrivate];
    allocation.cpu    = allocation.buffer.contents;
    allocation.gpu    = allocation.buffer.gpuAddress;
    allocation.size   = bytes;
    allocation.offset = 0;
    allocation.is_root = true;
    allocation.host_visible = host_visible;

    add_resident(allocation.buffer);

    return allocation;
}

void set_address_at_index(MTLGPUAddress gpu_pointer, NSUInteger index) {
    [metal_gpu_context.argument_table setAddress:gpu_pointer atIndex:index];
}

void set_render_argument_table(id<MTL4RenderCommandEncoder> encoder) {
    [encoder setArgumentTable:metal_gpu_context.argument_table
                     atStages:MTLRenderStageVertex | MTLRenderStageFragment];
}

void set_compute_argument_table(id<MTL4ComputeCommandEncoder> encoder) {
    [encoder setArgumentTable:metal_gpu_context.argument_table];
}

void metal_draw(id<MTL4RenderCommandEncoder> encoder, Primitive_Type primitive, u32 vertex_count, u32 instance_count, u32 first_vertex, u32 first_instance) {
    [encoder drawPrimitives:(MTLPrimitiveType)primitive
                vertexStart:(NSUInteger)first_vertex
                vertexCount:(NSUInteger)vertex_count
              instanceCount:(NSUInteger)instance_count
               baseInstance:(NSUInteger)first_instance];
}

void metal_draw_indexed(id<MTL4RenderCommandEncoder> encoder, Primitive_Type primitive, MTLGPUAddress indices, u64 indices_size, Index_Type index_type, u32 index_count, u32 instance_count, u32 first_index, s32 vertex_offset, u32 first_instance) {
    u64 offset = (u64)first_index * (index_type == INDEX_TYPE_U16 ? 2 : 4);
    [encoder drawIndexedPrimitives:(MTLPrimitiveType)primitive
                        indexCount:(NSUInteger)index_count
                         indexType:index_type == INDEX_TYPE_U16 ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32
                       indexBuffer:indices + offset
                 indexBufferLength:(NSUInteger)(indices_size - offset)
                     instanceCount:(NSUInteger)instance_count
                        baseVertex:(NSInteger)vertex_offset
                      baseInstance:(NSUInteger)first_instance];
}

void metal_draw_indirect(id<MTL4RenderCommandEncoder> encoder, Primitive_Type primitive, MTLGPUAddress arguments, u32 draw_count, u32 stride) {
    if (!stride) stride = sizeof(MTLDrawPrimitivesIndirectArguments);
    for (u32 i = 0; i < draw_count; i++) {
        [encoder drawPrimitives:(MTLPrimitiveType)primitive
                 indirectBuffer:arguments + (u64)i * stride];
    }
}

void metal_draw_indexed_indirect(id<MTL4RenderCommandEncoder> encoder, Primitive_Type primitive, MTLGPUAddress indices, u64 indices_size, Index_Type index_type, MTLGPUAddress arguments, u32 draw_count, u32 stride) {
    if (!stride) stride = sizeof(MTLDrawIndexedPrimitivesIndirectArguments);
    for (u32 i = 0; i < draw_count; i++) {
        [encoder drawIndexedPrimitives:(MTLPrimitiveType)primitive
                             indexType:index_type == INDEX_TYPE_U16 ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32
                           indexBuffer:indices
                     indexBufferLength:(NSUInteger)indices_size
                        indirectBuffer:arguments + (u64)i * stride];
    }
}

void metal_dispatch(id<MTL4ComputeCommandEncoder> encoder, u32x3 group_count, u64 threads_x, u64 threads_y, u64 threads_z) {
    [encoder dispatchThreadgroups:MTLSizeMake(group_count.x, group_count.y, group_count.z)
            threadsPerThreadgroup:MTLSizeMake(threads_x, threads_y, threads_z)];
}

void metal_dispatch_indirect(id<MTL4ComputeCommandEncoder> encoder, MTLGPUAddress arguments, u64 threads_x, u64 threads_y, u64 threads_z) {
    [encoder dispatchThreadgroupsWithIndirectBuffer:arguments
                              threadsPerThreadgroup:MTLSizeMake(threads_x, threads_y, threads_z)];
}

void metal_copy_memory(id<MTL4ComputeCommandEncoder> encoder, GPU_Allocation destination, GPU_Allocation source, u64 size) {
    [encoder copyFromBuffer:source.buffer
               sourceOffset:source.offset
                   toBuffer:destination.buffer
          destinationOffset:destination.offset
                       size:size];
}

void metal_copy_memory_to_texture(id<MTL4ComputeCommandEncoder> encoder, id<MTLTexture> texture, GPU_Allocation source, u64 row_pitch, u64 image_pitch, u64 slice_pitch, u32x3 extent, u32 base_slice, u32 slices, u32 mip_level, u32x3 origin) {
    for (u32 slice = 0; slice < slices; slice++) {
        [encoder copyFromBuffer:source.buffer
                   sourceOffset:(NSUInteger)(source.offset + (u64)slice * slice_pitch)
              sourceBytesPerRow:(NSUInteger)row_pitch
            sourceBytesPerImage:(NSUInteger)image_pitch
                     sourceSize:MTLSizeMake(extent.x, extent.y, extent.z)
                      toTexture:texture
               destinationSlice:base_slice + slice
               destinationLevel:mip_level
              destinationOrigin:MTLOriginMake(origin.x, origin.y, origin.z)];
    }
}

void metal_copy_texture_to_memory(id<MTL4ComputeCommandEncoder> encoder, GPU_Allocation destination, id<MTLTexture> texture, u64 row_pitch, u64 image_pitch, u64 slice_pitch, u32x3 extent, u32 base_slice, u32 slices, u32 mip_level, u32x3 origin) {
    for (u32 slice = 0; slice < slices; slice++) {
        [encoder copyFromTexture:texture
                     sourceSlice:base_slice + slice
                     sourceLevel:mip_level
                    sourceOrigin:MTLOriginMake(origin.x, origin.y, origin.z)
                      sourceSize:MTLSizeMake(extent.x, extent.y, extent.z)
                        toBuffer:destination.buffer
               destinationOffset:(NSUInteger)(destination.offset + (u64)slice * slice_pitch)
          destinationBytesPerRow:(NSUInteger)row_pitch
        destinationBytesPerImage:(NSUInteger)image_pitch];
    }
}

id<MTLTexture> create_metal_texture_view(id<MTLTexture> texture, Format format, Texture_Type type, u32 mip_level, u32 slice) {
    // A view restricted to one mip level and one slice, for use as a
    // render target. Array/cube textures become a single 2D slice.
    MTLTextureType view_type = to_metal_texture_type(type, 1);
    if (type == TEXTURE_TYPE_TWO_D_ARRAY || type == TEXTURE_TYPE_CUBE || type == TEXTURE_TYPE_CUBE_ARRAY) {
        view_type = MTLTextureType2D;
    }
    return [texture newTextureViewWithPixelFormat:to_metal_pixel_format(format)
                                      textureType:view_type
                                           levels:NSMakeRange(mip_level, 1)
                                           slices:NSMakeRange(slice, 1)];
}
