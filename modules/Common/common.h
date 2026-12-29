#pragma once

#include <stdint.h>

typedef int8_t s8;
typedef int16_t s16;
typedef int32_t s32;
typedef int64_t s64;

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;

typedef struct string {
    s64  count;
    char *data;
} string;

typedef struct Array_View {
    s64  count;
    void *data;
} Array_View;

typedef struct Vector2 {
    float x, y;
} Vector2;

typedef struct Vector4 {
    float x, y, z, w;
} Vector4;

typedef struct u32x2 {
    u32 x, y;
} u32x2;

typedef struct u32x3 {
    u32 x, y, z;
} u32x3;

typedef struct s32x2 {
    s32 x, y;
} s32x2;

typedef struct s32x3 {
    s32 x, y, z;
} s32x3;
