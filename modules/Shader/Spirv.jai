// SPIR-V emission. Model matches the Vulkan backend:
// root address arrives as push data (one u64) and converts to
// a PhysicalStorageBuffer pointer; descriptor heaps are
// binding-emulated (set 0 binding 0 = image array, binding 1 =
// sampler array) through EXT_descriptor_heap mappings.

Spv_Module :: struct {
    next_id: u32 = 1;
    capabilities: [..] u32;
    extensions: [..] u32;
    ext_imports: [..] u32;
    entry_points: [..] u32;
    execution_modes: [..] u32;
    annotations: [..] u32;
    types: [..] u32;      // types, constants, global variables
    functions: [..] u32;
    type_cache: [..] Spv_Cache_Entry;
    const_cache: [..] Spv_Cache_Entry;
    glsl_ext: u32;
    root_var: u32;
    texture_heap_var: u32;
    sampler_heap_var: u32;
    storage_image_heap_var: u32;
}

Spv_Cache_Entry :: struct {
    key: string;
    id: u32;
}

spv: Spv_Module;
// Current function body under construction.
spv_body: [..] u32;
spv_locals: [..] u32; // OpVariable Function, hoisted
spv_local_vars: [..] Spv_Local;
spv_interface: [..] u32;
spv_entry_stage: string;
spv_root_ptr: u32;    // converted root pointer in current fn
spv_return_outputs: [..] Spv_Output;
spv_arg_struct: *Type_Info; // fragment input struct type
spv_arg_fields: [..] Spv_Output;
spv_loop_merge: [..] u32;
spv_loop_continue: [..] u32;
spv_helper_ids: [..] Spv_Cache_Entry;
spv_threadgroup_vars: [..] Spv_Local;
spv_in_helper: bool;
spv_value_mode: bool;
spv_global_vars: [..] u32;
spv_used_float_atomic: bool;
spv_used_demote: bool;
spv_used_quad: bool;
spv_struct_sizes: [..] Spv_Cache_Entry;
spv_opaque_locals: [..] Spv_Local;

Spv_Local :: struct {
    decl: *Code_Declaration;
    var_id: u32;
    type: *Type_Info;
}

Spv_Output :: struct {
    name: string;
    var_id: u32;
    type: *Type_Info;
    type_id: u32;
}

spv_id :: () -> u32 {
    id := spv.next_id;
    spv.next_id += 1;
    return id;
}

spv_emit :: (section: *[..] u32, opcode: u32, operands: .. u32) {
    array_add(section, ((cast(u32) operands.count + 1) << 16) | opcode);
    for operands array_add(section, it);
}

spv_emit_string :: (section: *[..] u32, opcode: u32,
                    before: [] u32, text: string, after: [] u32) {
    words := (text.count + 4) / 4;
    total := 1 + before.count + words + after.count;
    array_add(section, (cast(u32) total << 16) | opcode);
    for before array_add(section, it);
    for i: 0..words-1 {
        word: u32 = 0;
        for j: 0..3 {
            index := i * 4 + j;
            if index < text.count {
                ch := cast(u32) text[index];
                word |= ch << cast(u32) (j * 8);
            }
        }
        array_add(section, word);
    }
    for after array_add(section, it);
}

spv_cache_get :: (cache: [..] Spv_Cache_Entry, key: string) -> u32 {
    for cache if it.key == key return it.id;
    return 0;
}

// Storage classes
SPV_UNIFORM_CONSTANT :: cast(u32) 0;
SPV_INPUT :: cast(u32) 1;
SPV_UNIFORM :: cast(u32) 2;
SPV_OUTPUT :: cast(u32) 3;
SPV_WORKGROUP :: cast(u32) 4;
SPV_FUNCTION :: cast(u32) 7;
SPV_PUSH_CONSTANT :: cast(u32) 9;
SPV_PHYSICAL_STORAGE_BUFFER :: cast(u32) 5349;

spv_void_type :: () -> u32 {
    id := spv_cache_get(spv.type_cache, "void");
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{"void", id});
    spv_emit(*spv.types, 19, id); // OpTypeVoid
    return id;
}

spv_bool_type :: () -> u32 {
    id := spv_cache_get(spv.type_cache, "bool");
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{"bool", id});
    spv_emit(*spv.types, 20, id); // OpTypeBool
    return id;
}

spv_int_type :: (bits: u32, signed: bool) -> u32 {
    key := tprint("int%_%", bits, signed);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 21, id, bits, ifx signed then cast(u32) 1 else cast(u32) 0);
    return id;
}

spv_float_type :: (bits: u32) -> u32 {
    key := tprint("float%", bits);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 22, id, bits);
    return id;
}

spv_vector_type :: (component: u32, count: u32) -> u32 {
    key := tprint("vec%_%", component, count);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 23, id, component, count);
    return id;
}

spv_matrix_type :: (column_type: u32, columns: u32) -> u32 {
    key := tprint("mat%_%", column_type, columns);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 24, id, column_type, columns);
    return id;
}

spv_pointer_type :: (storage: u32, pointee: u32) -> u32 {
    key := tprint("ptr%_%", storage, pointee);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 32, id, storage, pointee);
    if storage == SPV_PHYSICAL_STORAGE_BUFFER {
        size := spv_cache_get(spv_struct_sizes, tprint("%", pointee));
        if !size {
            // Cache-only lookups; creating types here would
            // emit unused 64-bit types.
            if pointee == spv_cache_get(spv.type_cache, "int8_false") ||
               pointee == spv_cache_get(spv.type_cache, "int8_true")
                size = 1;
            if pointee == spv_cache_get(spv.type_cache, "int16_false") ||
               pointee == spv_cache_get(spv.type_cache, "int16_true") ||
               pointee == spv_cache_get(spv.type_cache, "float16")
                size = 2;
            if pointee == spv_cache_get(spv.type_cache, "int32_false") ||
               pointee == spv_cache_get(spv.type_cache, "int32_true") ||
               pointee == spv_cache_get(spv.type_cache, "float32")
                size = 4;
            if pointee == spv_cache_get(spv.type_cache, "int64_false") ||
               pointee == spv_cache_get(spv.type_cache, "int64_true") ||
               pointee == spv_cache_get(spv.type_cache, "float64")
                size = 8;
        }
        if size
            spv_emit(*spv.annotations, 71, id, 6, size);
    }
    return id;
}

spv_runtime_array_type :: (element: u32) -> u32 {
    key := tprint("rtarr%", element);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 29, id, element); // OpTypeRuntimeArray
    return id;
}

spv_array_type :: (element: u32, count: u32) -> u32 {
    key := tprint("arr%_%", element, count);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    length := spv_const_int(spv_int_type(32, false), count);
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    spv_emit(*spv.types, 28, id, element, length); // OpTypeArray
    return id;
}

// Image type: sampled=1 sampled image, 2 storage image.
spv_image_type :: (sampled: u32) -> u32 {
    key := tprint("image%", sampled);
    id := spv_cache_get(spv.type_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{key, id});
    // OpTypeImage float, Dim 2D=1, depth 0, arrayed 0, ms 0,
    // sampled, format Unknown=0
    spv_emit(*spv.types, 25, id, spv_float_type(32), 1, 0, 0, 0,
             sampled, 0);
    return id;
}

spv_sampler_type :: () -> u32 {
    id := spv_cache_get(spv.type_cache, "sampler");
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{"sampler", id});
    spv_emit(*spv.types, 26, id); // OpTypeSampler
    return id;
}

spv_sampled_image_type :: () -> u32 {
    id := spv_cache_get(spv.type_cache, "sampled_image");
    if id return id;
    id = spv_id();
    array_add(*spv.type_cache, .{"sampled_image", id});
    spv_emit(*spv.types, 27, id, spv_image_type(1));
    return id;
}

spv_const_int :: (type_id: u32, value: u64) -> u32 {
    key := tprint("const%_%", type_id, value);
    id := spv_cache_get(spv.const_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.const_cache, .{key, id});
    // Bits from the type key is overkill; caller passes 64-bit
    // types rarely. Encode two words when value needs it or
    // type is the 64-bit int type.
    if value > 0xFFFF_FFFF || type_id == spv_int_type(64, false) ||
       type_id == spv_int_type(64, true) {
        spv_emit(*spv.types, 43, type_id, id,
                 cast(u32) value, cast(u32) (value >> 32));
    } else {
        spv_emit(*spv.types, 43, type_id, id, cast(u32) value);
    }
    return id;
}

spv_const_float :: (value: float32) -> u32 {
    bits: u32 = (cast(*u32) *value).*;
    key := tprint("constf%", bits);
    id := spv_cache_get(spv.const_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.const_cache, .{key, id});
    spv_emit(*spv.types, 43, spv_float_type(32), id, bits);
    return id;
}

spv_const_bool :: (value: bool) -> u32 {
    key := tprint("constb%", value);
    id := spv_cache_get(spv.const_cache, key);
    if id return id;
    id = spv_id();
    array_add(*spv.const_cache, .{key, id});
    spv_emit(*spv.types, ifx value then cast(u32) 41 else cast(u32) 42,
             spv_bool_type(), id);
    return id;
}

// Vector/matrix shape by struct name: component count and
// scalar kind. Returns count 0 for non-vector structs.
spv_vector_shape :: (name: string) -> (count: u32, kind: string) {
    count: u32 = 0;
    kind: string = "";
    if name == "Vector2" { count = 2; kind = "float"; }
    if name == "Vector3" { count = 3; kind = "float"; }
    if name == "Vector4" || name == "Quaternion" {
        count = 4; kind = "float";
    }
    if name == "u32x2" { count = 2; kind = "u32"; }
    if name == "u32x3" { count = 3; kind = "u32"; }
    if name == "u32x4" { count = 4; kind = "u32"; }
    if name == "s32x2" { count = 2; kind = "s32"; }
    if name == "s32x3" { count = 3; kind = "s32"; }
    if name == "s32x4" { count = 4; kind = "s32"; }
    if name == "float16x2" { count = 2; kind = "f16"; }
    if name == "float16x3" { count = 3; kind = "f16"; }
    if name == "float16x4" { count = 4; kind = "f16"; }
    return count, kind;
}

spv_scalar_type :: (kind: string) -> u32 {
    if kind == "float" return spv_float_type(32);
    if kind == "f16" return spv_float_type(16);
    if kind == "s32" return spv_int_type(32, true);
    return spv_int_type(32, false);
}

// SPIR-V type for a Jai type. Structs get Block + Offset
// decorations (scalar layout matching Jai).
spv_type :: (type: *Type_Info) -> u32 {
    if !type return spv_void_type();
    if type.type == {
      case .FLOAT;
        info := cast(*Type_Info_Float) type;
        return spv_float_type(cast(u32) info.runtime_size * 8);
      case .INTEGER;
        info := cast(*Type_Info_Integer) type;
        return spv_int_type(cast(u32) info.runtime_size * 8,
                            info.signed);
      case .BOOL;
        return spv_bool_type();
      case .ENUM;
        info := cast(*Type_Info_Enum) type;
        return spv_type(info.internal_type);
      case .VARIANT;
        info := cast(*Type_Info_Variant) type;
        if info.name == "float16" return spv_float_type(16);
        return spv_type(info.variant_of);
      case .POINTER;
        info := cast(*Type_Info_Pointer) type;
        return spv_pointer_type(SPV_PHYSICAL_STORAGE_BUFFER,
                                spv_type(info.pointer_to));
      case .ARRAY;
        info := cast(*Type_Info_Array) type;
        return spv_array_type(spv_type(info.element_type),
                              cast(u32) info.array_count);
      case .STRUCT;
        info := cast(*Type_Info_Struct) type;
        count, kind := spv_vector_shape(info.name);
        if count
            return spv_vector_type(spv_scalar_type(kind), count);
        if info.name == "Matrix2"
            return spv_matrix_type(spv_vector_type(spv_float_type(32), 2), 2);
        if info.name == "Matrix3"
            return spv_matrix_type(spv_vector_type(spv_float_type(32), 3), 3);
        if info.name == "Matrix4"
            return spv_matrix_type(spv_vector_type(spv_float_type(32), 4), 4);
        if info.name == "Matrix4x3"
            return spv_matrix_type(spv_vector_type(spv_float_type(32), 4), 3);
        if info.name == "Texture_2D"
            return spv_image_type(ifx texture_is_read_write(type) then cast(u32) 2 else cast(u32) 1);
        if info.name == "Sampler" return spv_sampler_type();
        if wrapper_space(type).count {
            elem := wrapper_element_type(type);
            storage := SPV_FUNCTION;
            if wrapper_space(type) == "threadgroup"
                storage = SPV_WORKGROUP;
            return spv_pointer_type(storage, spv_type(elem));
        }
        key := tprint("struct%_%", cast(u64) cast(*void) type,
                      spv_value_mode);
        id := spv_cache_get(spv.type_cache, key);
        if id return id;
        id = spv_id();
        array_add(*spv.type_cache, .{key, id});
        member_types: [..] u32;
        for info.members {
            if it.flags & .OVERLAY continue;
            // bool in buffer storage is one byte in Jai layout
            if it.type && it.type.type == .BOOL && !spv_value_mode
                array_add(*member_types, spv_int_type(8, false));
            else if it.type && it.type.type == .POINTER &&
                    !spv_value_mode
                array_add(*member_types, spv_int_type(64, false));
            else
                array_add(*member_types, spv_type(it.type));
        }
        operands: [..] u32;
        array_add(*operands, id);
        for member_types array_add(*operands, it);
        spv_emit(*spv.types, 30, ..operands); // OpTypeStruct
        if !spv_value_mode {
            spv_emit(*spv.annotations, 71, id, 2); // Block
            array_add(*spv_struct_sizes,
                      .{tprint("%", id),
                        cast(u32) type.runtime_size});
            index := 0;
            for info.members {
                if it.flags & .OVERLAY continue;
                spv_emit(*spv.annotations, 72, id, cast(u32) index,
                         35, cast(u32) it.offset_in_bytes); // Offset
                index += 1;
            }
        }
        return id;
    }
    report_error("unsupported type in SPIR-V emission");
    return spv_void_type();
}

spv_is_float :: (type: *Type_Info) -> bool {
    if !type return false;
    if type.type == .FLOAT return true;
    if type.type == .VARIANT {
        info := cast(*Type_Info_Variant) type;
        if info.name == "float16" return true;
        return spv_is_float(info.variant_of);
    }
    if type.type == .STRUCT {
        count, kind := spv_vector_shape(
            (cast(*Type_Info_Struct) type).name);
        if count return kind == "float" || kind == "f16";
        name := (cast(*Type_Info_Struct) type).name;
        return name == "Matrix2" || name == "Matrix3" ||
               name == "Matrix4" || name == "Matrix4x3";
    }
    return false;
}

spv_is_signed :: (type: *Type_Info) -> bool {
    if !type return false;
    if type.type == .INTEGER
        return (cast(*Type_Info_Integer) type).signed;
    if type.type == .ENUM
        return spv_is_signed(
            (cast(*Type_Info_Enum) type).internal_type);
    if type.type == .STRUCT {
        _, kind := spv_vector_shape(
            (cast(*Type_Info_Struct) type).name);
        return kind == "s32";
    }
    return false;
}

// Root pointer in the current function: load the pushed
// u64, convert to PhysicalStorageBuffer pointer.
spv_root_pointer :: () -> u32 {
    if spv_root_ptr return spv_root_ptr;
    root_type := cast(*Type_Info_Pointer) root_decl.type;
    // Load the pushed address out of the PushConstant block and
    // convert it to a PhysicalStorageBuffer pointer.
    member_ptr_type := spv_pointer_type(SPV_PUSH_CONSTANT,
                                        spv_int_type(64, false));
    member_ptr := spv_id();
    const_index := spv_const_int(spv_int_type(32, true), 0);
    spv_emit(*spv_body, 65, member_ptr_type, member_ptr,
             spv.root_var, const_index); // OpAccessChain
    address := spv_id();
    spv_emit(*spv_body, 61, spv_int_type(64, false), address,
             member_ptr); // OpLoad
    ptr_type := spv_pointer_type(SPV_PHYSICAL_STORAGE_BUFFER,
                                 spv_type(root_type.pointer_to));
    spv_root_ptr = spv_id();
    spv_emit(*spv_body, 120, ptr_type, spv_root_ptr,
             address); // OpConvertUToPtr
    return spv_root_ptr;
}

spv_find_local :: (decl: *Code_Declaration) -> *Spv_Local {
    for *spv_local_vars if it.decl == decl return it;
    return null;
}

spv_make_local :: (decl: *Code_Declaration) -> u32 {
    type_id := spv_value_type(decl.type);
    ptr_type := spv_pointer_type(SPV_FUNCTION, type_id);
    var_id := spv_id();
    spv_emit(*spv_locals, 59, ptr_type, var_id, SPV_FUNCTION);
    array_add(*spv_local_vars, .{decl, var_id, decl.type});
    return var_id;
}

// Field index in a user struct, skipping overlays. -1 if none.
spv_field_index :: (type: *Type_Info, name: string) -> s32 {
    if !type || type.type != .STRUCT return -1;
    info := cast(*Type_Info_Struct) type;
    index := 0;
    for info.members {
        if it.flags & .OVERLAY continue;
        if it.name == name return cast(s32) index;
        index += 1;
    }
    return -1;
}

spv_field_type :: (type: *Type_Info, name: string) -> *Type_Info {
    if !type || type.type != .STRUCT return null;
    info := cast(*Type_Info_Struct) type;
    for info.members if it.name == name return it.type;
    return null;
}

// Address of an lvalue: pointer id + storage class.
spv_address :: (node: *Code_Node) -> (ptr: u32, storage: u32) {
    ptr: u32 = 0;
    storage: u32 = SPV_FUNCTION;
    if node.kind == .IDENT {
        ident := cast(*Code_Ident) node;
        scope := find_using_scope(ident);
        if scope {
            // Bare field: base.field
            base_ptr, base_storage := spv_base_address(scope);
            base_type := spv_base_type(scope);
            index := spv_field_index(base_type, ident.name);
            if index < 0 {
                report_error(tprint("SPIR-V: no field %", ident.name));
                return 0, storage;
            }
            field_type := spv_field_type(base_type, ident.name);
            field_spv := spv_type(field_type);
            if field_type && field_type.type == .BOOL &&
               spv_is_buffer(base_storage)
                field_spv = spv_int_type(8, false);
            if field_type && field_type.type == .POINTER &&
               spv_is_buffer(base_storage)
                field_spv = spv_int_type(64, false);
            ptr_type := spv_pointer_type(base_storage, field_spv);
            ptr = spv_id();
            const_index := spv_const_int(spv_int_type(32, true),
                                         cast(u64) index);
            spv_emit(*spv_body, 65, ptr_type, ptr, base_ptr,
                     const_index); // OpAccessChain
            return ptr, base_storage;
        }
        if root_decl && ident.resolved_declaration == root_decl
            return spv_root_pointer(), SPV_PHYSICAL_STORAGE_BUFFER;
        local := spv_find_local(ident.resolved_declaration);
        if local return local.var_id, SPV_FUNCTION;
        for decl: threadgroup_decls {
            if decl == ident.resolved_declaration
                return spv_threadgroup_var(decl), SPV_WORKGROUP;
        }
        report_error(tprint("SPIR-V: unknown variable %", ident.name));
        return 0, storage;
    }
    if node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        code := cast(s32) op.operator_type;
        if code == 46 { // member .
            left_type := op.left.type;
            if left_type && left_type.type == .POINTER {
                base := spv_expr(op.left);
                pointee := (cast(*Type_Info_Pointer) left_type).pointer_to;
                name := (cast(*Code_Ident) op.right).name;
                index := spv_field_index(pointee, name);
                field_type := spv_field_type(pointee, name);
                field_spv := spv_type(field_type);
                if field_type && field_type.type == .BOOL
                    field_spv = spv_int_type(8, false);
                if field_type && field_type.type == .POINTER
                    field_spv = spv_int_type(64, false);
                base_storage := SPV_PHYSICAL_STORAGE_BUFFER;
                ptr_type := spv_pointer_type(base_storage, field_spv);
                ptr = spv_id();
                const_index := spv_const_int(spv_int_type(32, true),
                                             cast(u64) index);
                spv_emit(*spv_body, 65, ptr_type, ptr, base,
                         const_index);
                return ptr, base_storage;
            }
            base_ptr, base_storage := spv_address(op.left);
            name := (cast(*Code_Ident) op.right).name;
            index := spv_field_index(left_type, name);
            field_type := spv_field_type(left_type, name);
            ptr_type := spv_pointer_type(base_storage,
                                         spv_type(field_type));
            ptr = spv_id();
            const_index := spv_const_int(spv_int_type(32, true),
                                         cast(u64) index);
            spv_emit(*spv_body, 65, ptr_type, ptr, base_ptr,
                     const_index);
            return ptr, base_storage;
        }
        if code == 500 { // index []
            left_type := op.left.type;
            index := spv_expr(op.right);
            if left_type && left_type.type == .POINTER {
                base := spv_expr(op.left);
                pointee := (cast(*Type_Info_Pointer) left_type).pointer_to;
                ptr_type := spv_pointer_type(
                    SPV_PHYSICAL_STORAGE_BUFFER, spv_type(pointee));
                // Address arithmetic: base + index * stride
                addr := spv_id();
                spv_emit(*spv_body, 117, spv_int_type(64, false),
                         addr, base);
                index64 := index;
                if op.right.type && op.right.type.runtime_size < 8 {
                    index64 = spv_id();
                    spv_emit(*spv_body, 113, spv_int_type(64, false),
                             index64, index);
                }
                stride := spv_const_int(spv_int_type(64, false),
                                        cast(u64) pointee.runtime_size);
                offset := spv_id();
                spv_emit(*spv_body, 132, spv_int_type(64, false),
                         offset, index64, stride);
                sum := spv_id();
                spv_emit(*spv_body, 128, spv_int_type(64, false),
                         sum, addr, offset);
                ptr = spv_id();
                spv_emit(*spv_body, 120, ptr_type, ptr, sum);
                return ptr, SPV_PHYSICAL_STORAGE_BUFFER;
            }
            base_ptr, base_storage := spv_address(op.left);
            elem_type: *Type_Info = null;
            if left_type && left_type.type == .ARRAY
                elem_type = (cast(*Type_Info_Array) left_type).element_type;
            ptr_type := spv_pointer_type(base_storage,
                                         spv_type(elem_type));
            ptr = spv_id();
            spv_emit(*spv_body, 65, ptr_type, ptr, base_ptr, index);
            return ptr, base_storage;
        }
    }
    if node.kind == .UNARY_OPERATOR {
        unary := cast(*Code_Unary_Operator) node;
        code := cast(s32) unary.operator_type;
        if code == 168 || code == 169 // .*
            return spv_expr(unary.subexpression),
                   SPV_PHYSICAL_STORAGE_BUFFER;
    }
    if node.kind == .CAST {
        cast_node := cast(*Code_Cast) node;
        if cast_node.cast_flags & .IS_POINTER_DEREFERENCE
            return spv_expr(cast_node.expression),
                   SPV_PHYSICAL_STORAGE_BUFFER;
    }
    report_error("SPIR-V: unsupported lvalue");
    return 0, storage;
}

spv_base_type :: (scope: *Using_Scope) -> *Type_Info {
    type: *Type_Info = null;
    if scope.base_decl type = scope.base_decl.type;
    else if scope.base_expr type = scope.base_expr.type;
    if type && type.type == .POINTER
        type = (cast(*Type_Info_Pointer) type).pointer_to;
    return type;
}

spv_base_address :: (scope: *Using_Scope) -> (ptr: u32, storage: u32) {
    if scope.base_decl {
        if scope.base_decl == root_decl
            return spv_root_pointer(), SPV_PHYSICAL_STORAGE_BUFFER;
        local := spv_find_local(scope.base_decl);
        if local return local.var_id, SPV_FUNCTION;
    }
    if scope.base_expr {
        if scope.base_expr.type &&
           scope.base_expr.type.type == .POINTER
            return spv_expr(scope.base_expr),
                   SPV_PHYSICAL_STORAGE_BUFFER;
        base_ptr, base_storage := spv_address(scope.base_expr);
        return base_ptr, base_storage;
    }
    report_error("SPIR-V: unsupported using base");
    return 0, SPV_FUNCTION;
}

spv_load :: (ptr: u32, type: *Type_Info,
             storage: u32 = SPV_FUNCTION) -> u32 {
    if type && type.type == .BOOL &&
       spv_is_buffer(storage) {
        byte := spv_id();
        spv_emit(*spv_body, 61, spv_int_type(8, false), byte, ptr, 2, 1);
        zero := spv_const_int(spv_int_type(8, false), 0);
        id := spv_id();
        spv_emit(*spv_body, 171, spv_bool_type(), id, byte, zero);
        return id;
    }
    if type && type.type == .POINTER &&
       spv_is_buffer(storage) {
        addr := spv_id();
        spv_emit(*spv_body, 61, spv_int_type(64, false), addr,
                 ptr, 2, 8);
        id := spv_id();
        spv_emit(*spv_body, 120, spv_type(type), id, addr);
        return id;
    }
    if type && type.type == .STRUCT &&
       spv_is_buffer(storage) {
        count, _ := spv_vector_shape(
            (cast(*Type_Info_Struct) type).name);
        if !count {
            storage_value := spv_id();
            spv_emit(*spv_body, 61, spv_type(type), storage_value,
                     ptr, 2, spv_alignment(type));
            info := cast(*Type_Info_Struct) type;
            operands: [..] u32;
            array_add(*operands, spv_value_type(type));
            result := spv_id();
            array_add(*operands, result);
            index := 0;
            for info.members {
                if it.flags & .OVERLAY continue;
                member_spv := spv_type(it.type);
                if it.type && it.type.type == .BOOL
                    member_spv = spv_int_type(8, false);
                if it.type && it.type.type == .POINTER
                    member_spv = spv_int_type(64, false);
                field := spv_id();
                spv_emit(*spv_body, 81, member_spv, field,
                         storage_value, cast(u32) index);
                if it.type && it.type.type == .BOOL {
                    zero := spv_const_int(spv_int_type(8, false), 0);
                    converted := spv_id();
                    spv_emit(*spv_body, 171, spv_bool_type(),
                             converted, field, zero);
                    field = converted;
                }
                if it.type && it.type.type == .POINTER {
                    converted := spv_id();
                    spv_emit(*spv_body, 120, spv_type(it.type),
                             converted, field);
                    field = converted;
                }
                array_add(*operands, field);
                index += 1;
            }
            spv_emit(*spv_body, 80, ..operands);
            return result;
        }
    }
    id := spv_id();
    if storage == SPV_PHYSICAL_STORAGE_BUFFER {
        // MemoryAccess Aligned = 0x2 (scalar layout)
        spv_emit(*spv_body, 61, spv_value_type(type), id, ptr, 2,
                 spv_alignment(type));
    } else {
        spv_emit(*spv_body, 61, spv_value_type(type), id, ptr);
    }
    return id;
}

spv_store :: (ptr: u32, value: u32,
              storage: u32 = SPV_FUNCTION) {
    if storage == SPV_PHYSICAL_STORAGE_BUFFER
        spv_emit(*spv_body, 62, ptr, value, 2, 8);
    else
        spv_emit(*spv_body, 62, ptr, value); // OpStore
}

// Stage input variable, created on first use in this entry.
spv_stage_input :: (name: string) -> u32 {
    for spv_arg_fields if it.name == name {
        if spv_in_helper return it.var_id;
        if it.type_id {
            id := spv_id();
            spv_emit(*spv_body, 61, it.type_id, id, it.var_id);
            return id;
        }
        return spv_load(it.var_id, it.type);
    }
    // Builtin inputs
    builtin := -1;
    type: *Type_Info = null;
    if name == "vertex_id" || name == "instance_id" ||
       name == "primitive_id" {
        builtin = ifx name == "vertex_id" then 42
                  else ifx name == "instance_id" then 43 else 7;
        // u32 type via a literal-shaped Type_Info is awkward;
        // emit directly below.
        var_type := spv_int_type(32, false);
        ptr_type := spv_pointer_type(SPV_INPUT, var_type);
        var_id := spv_id();
        spv_emit(*spv.types, 59, ptr_type, var_id, SPV_INPUT);
        spv_emit(*spv.annotations, 71, var_id, 11,
                 cast(u32) builtin); // BuiltIn
        if name == "primitive_id"
            spv_emit(*spv.annotations, 71, var_id, 14); // Flat
        array_add(*spv_interface, var_id);
        array_add(*spv_arg_fields, .{name, var_id, null, var_type});
        id := spv_id();
        spv_emit(*spv_body, 61, var_type, id, var_id);
        return id;
    }
    if name == "frag_coord" {
        var_type := spv_vector_type(spv_float_type(32), 4);
        ptr_type := spv_pointer_type(SPV_INPUT, var_type);
        var_id := spv_id();
        spv_emit(*spv.types, 59, ptr_type, var_id, SPV_INPUT);
        spv_emit(*spv.annotations, 71, var_id, 11, 15); // FragCoord
        array_add(*spv_interface, var_id);
        array_add(*spv_arg_fields, .{name, var_id, null, var_type});
        id := spv_id();
        spv_emit(*spv_body, 61, var_type, id, var_id);
        return id;
    }
    if name == "dispatch_thread_id" || name == "workgroup_thread_id" ||
       name == "workgroup_id" || name == "workgroup_count" {
        builtin = ifx name == "dispatch_thread_id" then 28
                  else ifx name == "workgroup_thread_id" then 27
                  else ifx name == "workgroup_id" then 26 else 24;
        var_type := spv_vector_type(spv_int_type(32, false), 3);
        ptr_type := spv_pointer_type(SPV_INPUT, var_type);
        var_id := spv_id();
        spv_emit(*spv.types, 59, ptr_type, var_id, SPV_INPUT);
        spv_emit(*spv.annotations, 71, var_id, 11,
                 cast(u32) builtin);
        array_add(*spv_interface, var_id);
        array_add(*spv_arg_fields, .{name, var_id, null, var_type});
        id := spv_id();
        spv_emit(*spv_body, 61, var_type, id, var_id);
        return id;
    }
    if name == "front_facing" {
        var_type := spv_bool_type();
        ptr_type := spv_pointer_type(SPV_INPUT, var_type);
        var_id := spv_id();
        spv_emit(*spv.types, 59, ptr_type, var_id, SPV_INPUT);
        spv_emit(*spv.annotations, 71, var_id, 11, 16);
        array_add(*spv_interface, var_id);
        array_add(*spv_arg_fields, .{name, var_id, null, var_type});
        id := spv_id();
        spv_emit(*spv_body, 61, var_type, id, var_id);
        return id;
    }
    report_error(tprint("SPIR-V: unsupported stage input %", name));
    return spv_const_int(spv_int_type(32, false), 0);
}

spv_binary_opcode :: (code: s32, type: *Type_Info) -> u32 {
    is_float := spv_is_float(type);
    signed := spv_is_signed(type);
    if code == 43 {
        return cast(u32) (ifx is_float then 129 else 128);
    }
    if code == 45 return cast(u32) (ifx is_float then 131 else 130); // FSub/ISub
    if code == 42 return cast(u32) (ifx is_float then 133 else 132); // FMul/IMul
    if code == 47 { // /
        if is_float return 136; // FDiv
        return cast(u32) (ifx signed then 135 else 134); // SDiv/UDiv
    }
    if code == 37 { // %
        if is_float return 140; // FRem
        return cast(u32) (ifx signed then 138 else 137); // SRem/UMod
    }
    if code == 38 return 199; // BitwiseAnd
    if code == 124 return 197; // BitwiseOr
    if code == 94 return 198; // BitwiseXor
    if code == 137 return 196; // ShiftLeftLogical
    if code == 138 return cast(u32) (ifx signed then 195 else 194); // >> 
    if code == 131 return cast(u32) (ifx is_float then 180 else 170); // ==
    if code == 132 return cast(u32) (ifx is_float then 182 else 171); // !=
    if code == 60 { // <
        if is_float return 184;
        return cast(u32) (ifx signed then 177 else 176);
    }
    if code == 62 { // >
        if is_float return 186;
        return cast(u32) (ifx signed then 173 else 172);
    }
    if code == 135 { // <=
        if is_float return 188;
        return cast(u32) (ifx signed then 179 else 178);
    }
    if code == 136 { // >=
        if is_float return 190;
        return cast(u32) (ifx signed then 175 else 174);
    }
    if code == 133 return 167; // LogicalAnd
    if code == 134 return 166; // LogicalOr
    return 0;
}

spv_expr :: (node: *Code_Node) -> u32 {
    if !node return 0;
    if node.kind == {
      case .LITERAL;
        lit := cast(*Code_Literal) node;
        if lit.value_type == .STRUCT {
            info := lit.struct_literal_info;
            if wrapper_space(node.type).count {
                if info.arguments.count
                    return spv_expr(info.arguments[0]);
                return 0;
            }
            type_id := spv_value_type(node.type);
            operands: [..] u32;
            array_add(*operands, type_id);
            id := spv_id();
            array_add(*operands, id);
            // Convert arguments to component/field types
            // (Vector4.{x, y, 0, 1.0} mixes int and float).
            vec_count, vec_kind := spv_vector_shape(
                (cast(*Type_Info_Struct) node.type).name);
            for arg, arg_index: info.arguments {
                value := spv_expr(arg);
                if vec_count {
                    scalar := spv_scalar_type(vec_kind);
                    if spv_type(arg.type) != scalar {
                        converted := spv_id();
                        opcode: u32 = 124;
                        if spv_is_float(arg.type) &&
                           vec_kind != "float" && vec_kind != "f16"
                            opcode = 110;
                        if !spv_is_float(arg.type) &&
                           (vec_kind == "float" || vec_kind == "f16")
                            opcode = cast(u32) (ifx spv_is_signed(arg.type)
                                                then 111 else 112);
                        spv_emit(*spv_body, opcode, scalar,
                                 converted, value);
                        value = converted;
                    }
                }
                array_add(*operands, value);
            }
            spv_emit(*spv_body, 80, ..operands); // OpCompositeConstruct
            return id;
        }
        if lit.value_type == .POINTER {
            return spv_const_int(spv_int_type(64, false), 0);
        }
        if lit.value_type == .ARRAY {
            type_id := spv_value_type(node.type);
            operands: [..] u32;
            array_add(*operands, type_id);
            id := spv_id();
            array_add(*operands, id);
            for lit.array_literal_info.array_members
                array_add(*operands, spv_expr(it));
            spv_emit(*spv_body, 80, ..operands);
            return id;
        }
        if lit.value_flags & .FLOAT {
            if node.type && node.type.runtime_size == 8 {
                // float64 constant: two words
                value := lit._float64;
                bits: u64 = (cast(*u64) *value).*;
                key := tprint("constd%", bits);
                id := spv_cache_get(spv.const_cache, key);
                if id return id;
                id = spv_id();
                array_add(*spv.const_cache, .{key, id});
                spv_emit(*spv.types, 43, spv_float_type(64), id,
                         cast(u32) bits, cast(u32) (bits >> 32));
                return id;
            }
            return spv_const_float(cast(float32) lit._float64);
        }
        if node.type && node.type.type == .BOOL
            return spv_const_bool(lit._s64 != 0);
        return spv_const_int(spv_type(node.type),
                             cast(u64) lit._s64);
      case .IDENT;
        ident := cast(*Code_Ident) node;
        if root_decl && ident.resolved_declaration == root_decl
            return spv_root_pointer();
        // Enum member
        if node.type && node.type.type == .ENUM {
            info := cast(*Type_Info_Enum) node.type;
            for info.names {
                if it == ident.name
                    return spv_const_int(spv_type(node.type),
                        cast(u64) info.values[it_index]);
            }
        }
        for opaque: spv_opaque_locals
            if opaque.decl == ident.resolved_declaration
                return opaque.var_id;
        ptr, storage := spv_address(node);
        return spv_load(ptr, node.type, storage);
      case .CAST;
        cast_node := cast(*Code_Cast) node;
        if cast_node.cast_flags & .IS_POINTER_DEREFERENCE {
            ptr, storage := spv_address(node);
            return spv_load(ptr, node.type, storage);
        }
        value := spv_expr(cast_node.expression);
        return spv_convert(value, cast_node.expression.type,
                           node.type);
      case .UNARY_OPERATOR;
        unary := cast(*Code_Unary_Operator) node;
        code := cast(s32) unary.operator_type;
        if code == 42 { // address-of
            ptr, _ := spv_address(unary.subexpression);
            return ptr;
        }
        if code == 168 || code == 169 { // .*
            ptr, storage := spv_address(node);
            return spv_load(ptr, node.type, storage);
        }
        value := spv_expr(unary.subexpression);
        type_id := spv_type(node.type);
        id := spv_id();
        if code == 45 { // - OpFNegate 127, OpSNegate 126
            opcode: u32 = cast(u32) (ifx spv_is_float(node.type) then 127 else 126);
            spv_emit(*spv_body, opcode, type_id, id, value);
            return id;
        }
        if code == 33 { // !
            if node.type && node.type.type == .BOOL
                spv_emit(*spv_body, 168, type_id, id, value);
            else
                spv_emit(*spv_body, 200, type_id, id, value); // Not
            return id;
        }
        if code == 126 { // ~
            spv_emit(*spv_body, 200, type_id, id, value);
            return id;
        }
        if code == 43 return value; // unary +
        report_error("SPIR-V: unsupported unary operator");
        return value;
      case .BINARY_OPERATOR;
        op := cast(*Code_Binary_Operator) node;
        code := cast(s32) op.operator_type;
        if code == 46 { // member
            name := (cast(*Code_Ident) op.right).name;
            // Swizzle on vector value
            count, _ := spv_vector_shape(
                ifx op.left.type && op.left.type.type == .STRUCT
                then (cast(*Type_Info_Struct) op.left.type).name
                else "");
            if count {
                base := spv_expr(op.left);
                return spv_swizzle(base, op.left.type, name,
                                   node.type);
            }
            ptr, storage := spv_address(node);
            return spv_load(ptr, node.type, storage);
        }
        if code == 500 { // index
            count, _ := spv_vector_shape(
                ifx op.left.type && op.left.type.type == .STRUCT
                then (cast(*Type_Info_Struct) op.left.type).name
                else "");
            if count && !(op.left.type.type == .POINTER) {
                base := spv_expr(op.left);
                index := spv_expr(op.right);
                id := spv_id();
                spv_emit(*spv_body, 77, spv_type(node.type), id,
                         base, index); // OpVectorExtractDynamic
                return id;
            }
            ptr, storage := spv_address(node);
            return spv_load(ptr, node.type, storage);
        }
        if code == 61 || (code >= 145 && code <= 158) {
            // Assignment as expression: do it, yield stored value
            spv_assign(node);
            ptr, _ := spv_address(op.left);
            return spv_load(ptr, node.type);
        }
        left := spv_expr(op.left);
        right := spv_expr(op.right);
        // Pointer arithmetic: ptr + int
        if op.left.type && op.left.type.type == .POINTER &&
           (code == 43 || code == 45) {
            pointee := (cast(*Type_Info_Pointer) op.left.type).pointer_to;
            ptr_type := spv_pointer_type(
                SPV_PHYSICAL_STORAGE_BUFFER, spv_type(pointee));
            // Address arithmetic; OpPtrAccessChain renders black
            // on RADV (same as pointer indexing).
            addr := spv_id();
            spv_emit(*spv_body, 117, spv_int_type(64, false),
                     addr, left);
            index64 := right;
            if op.right.type && op.right.type.runtime_size < 8 {
                index64 = spv_id();
                convert: u32 = 113; // OpUConvert
                if op.right.type.type == .INTEGER &&
                   (cast(*Type_Info_Integer) op.right.type).signed
                    convert = 114; // OpSConvert
                spv_emit(*spv_body, convert, spv_int_type(64, false),
                         index64, right);
            }
            stride := spv_const_int(spv_int_type(64, false),
                                    cast(u64) pointee.runtime_size);
            offset := spv_id();
            spv_emit(*spv_body, 132, spv_int_type(64, false),
                     offset, index64, stride);
            id_addr := spv_id();
            spv_emit(*spv_body, cast(u32) (ifx code == 45 then 130 else 128),
                     spv_int_type(64, false), id_addr, addr, offset);
            id := spv_id();
            spv_emit(*spv_body, 120, ptr_type, id, id_addr);
            return id;
        }
        // Scalar-vector: splat the scalar.
        left_count, _ := spv_vector_shape(
            ifx op.left.type && op.left.type.type == .STRUCT
            then (cast(*Type_Info_Struct) op.left.type).name else "");
        right_count, _ := spv_vector_shape(
            ifx op.right.type && op.right.type.type == .STRUCT
            then (cast(*Type_Info_Struct) op.right.type).name else "");
        if left_count && !right_count
            right = spv_splat(right, op.right.type, left_count);
        if right_count && !left_count
            left = spv_splat(left, op.left.type, right_count);
        opcode := spv_binary_opcode(code, op.left.type);
        if !opcode {
            report_error("SPIR-V: unsupported binary operator");
            return left;
        }
        result_type := node.type;
        if code == 131 || code == 132 || code == 60 || code == 62 ||
           code == 135 || code == 136 {
            // Comparison result bool (vector compare -> bool vec;
            // Jai equality on vectors returns scalar bool, handled
            // by all/any lowering below if needed)
            count, _ := spv_vector_shape(
                ifx op.left.type && op.left.type.type == .STRUCT
                then (cast(*Type_Info_Struct) op.left.type).name
                else "");
            if count {
                bool_vec := spv_vector_type(spv_bool_type(), count);
                cmp := spv_id();
                spv_emit(*spv_body, opcode, bool_vec, cmp, left, right);
                // Reduce to scalar bool
                id := spv_id();
                reduce: u32 = cast(u32) (ifx code == 132 then 154 else 155);
                // OpAny 154, OpAll 155
                spv_emit(*spv_body, reduce, spv_bool_type(), id, cmp);
                return id;
            }
            result_type = null;
            id := spv_id();
            spv_emit(*spv_body, opcode, spv_bool_type(), id,
                     left, right);
            return id;
        }
        id := spv_id();
        spv_emit(*spv_body, opcode, spv_type(result_type), id,
                 left, right);
        return id;
      case .IF;
        if_node := cast(*Code_If) node;
        cond := spv_expr(if_node.condition);
        then_value: u32 = 0;
        else_value: u32 = 0;
        if if_node.then_block && if_node.then_block.statements.count
            then_value = spv_expr(if_node.then_block.statements[0]);
        if if_node.else_block && if_node.else_block.statements.count
            else_value = spv_expr(if_node.else_block.statements[0]);
        // OpSelect needs vector condition for vector result
        count, _ := spv_vector_shape(
            ifx node.type && node.type.type == .STRUCT
            then (cast(*Type_Info_Struct) node.type).name else "");
        if count {
            bool_vec := spv_vector_type(spv_bool_type(), count);
            splat := spv_id();
            operands: [..] u32;
            array_add(*operands, bool_vec);
            array_add(*operands, splat);
            for 0..cast(s64) count - 1 array_add(*operands, cond);
            spv_emit(*spv_body, 80, ..operands);
            cond = splat;
        }
        id := spv_id();
        spv_emit(*spv_body, 169, spv_type(node.type), id, cond,
                 then_value, else_value); // OpSelect
        return id;
      case .PROCEDURE_CALL;
        return spv_call(cast(*Code_Procedure_Call) node);
    }
    report_error("SPIR-V: unsupported expression");
    return spv_const_int(spv_int_type(32, false), 0);
}

spv_swizzle :: (base: u32, base_type: *Type_Info, name: string,
                result_type: *Type_Info) -> u32 {
    indices: [..] u32;
    for i: 0..name.count - 1 {
        ch := name[i];
        index: u32 = 0;
        if ch == 121 index = 1;      // y
        if ch == 122 index = 2;      // z
        if ch == 119 index = 3;      // w
        if ch == 103 index = 1;      // g
        if ch == 98 index = 2;       // b
        if ch == 97 index = 3;       // a
        array_add(*indices, index);
    }
    if indices.count == 1 {
        id := spv_id();
        spv_emit(*spv_body, 81, spv_type(result_type), id, base,
                 indices[0]); // OpCompositeExtract
        return id;
    }
    operands: [..] u32;
    array_add(*operands, spv_type(result_type));
    id := spv_id();
    array_add(*operands, id);
    array_add(*operands, base);
    array_add(*operands, base);
    for indices array_add(*operands, it);
    spv_emit(*spv_body, 79, ..operands); // OpVectorShuffle
    return id;
}

spv_convert :: (value: u32, from: *Type_Info, to: *Type_Info) -> u32 {
    if !from || !to return value;
    if cast(*void) from == cast(*void) to return value;
    to_id := spv_type(to);
    // Pointer conversions
    if to.type == .POINTER {
        if from.type == .POINTER {
            id := spv_id();
            spv_emit(*spv_body, 124, to_id, id, value); // OpBitcast
            return id;
        }
        id := spv_id();
        spv_emit(*spv_body, 120, to_id, id, value); // ConvertUToPtr
        return id;
    }
    if from.type == .POINTER {
        id := spv_id();
        spv_emit(*spv_body, 117, to_id, id, value); // OpConvertPtrToU
        return id;
    }
    from_float := spv_is_float(from);
    to_float := spv_is_float(to);
    id := spv_id();
    if from_float && to_float {
        if from.runtime_size == to.runtime_size return value;
        spv_emit(*spv_body, 115, to_id, id, value); // OpFConvert
        return id;
    }
    if from_float && !to_float {
        opcode: u32 = cast(u32) (ifx spv_is_signed(to) then 110 else 109); // ConvertFToS/U
        spv_emit(*spv_body, opcode, to_id, id, value);
        return id;
    }
    if !from_float && to_float {
        opcode: u32 = cast(u32) (ifx spv_is_signed(from) then 111 else 112); // ConvertSToF/UToF
        spv_emit(*spv_body, opcode, to_id, id, value);
        return id;
    }
    // int -> int
    if from.runtime_size == to.runtime_size {
        if spv_is_signed(from) == spv_is_signed(to) return value;
        spv_emit(*spv_body, 124, to_id, id, value); // Bitcast
        return id;
    }
    opcode: u32 = cast(u32) (ifx spv_is_signed(from) then 114 else 113); // SConvert/UConvert
    spv_emit(*spv_body, opcode, to_id, id, value);
    return id;
}

spv_heap_var :: (storage_image: bool, sampler: bool) -> u32 {
    if sampler {
        if spv.sampler_heap_var return spv.sampler_heap_var;
        array_type := spv_runtime_array_type(spv_sampler_type());
        ptr_type := spv_pointer_type(SPV_UNIFORM_CONSTANT, array_type);
        spv.sampler_heap_var = spv_id();
        spv_emit(*spv.types, 59, ptr_type, spv.sampler_heap_var,
                 SPV_UNIFORM_CONSTANT);
        array_add(*spv_global_vars, spv.sampler_heap_var);
        spv_emit(*spv.annotations, 71, spv.sampler_heap_var, 34, 0);
        spv_emit(*spv.annotations, 71, spv.sampler_heap_var, 33, 1);
        return spv.sampler_heap_var;
    }
    if storage_image {
        if spv.storage_image_heap_var return spv.storage_image_heap_var;
        array_type := spv_runtime_array_type(spv_image_type(2));
        ptr_type := spv_pointer_type(SPV_UNIFORM_CONSTANT, array_type);
        spv.storage_image_heap_var = spv_id();
        spv_emit(*spv.types, 59, ptr_type,
                 spv.storage_image_heap_var, SPV_UNIFORM_CONSTANT);
        array_add(*spv_global_vars, spv.storage_image_heap_var);
        spv_emit(*spv.annotations, 71, spv.storage_image_heap_var,
                 34, 0); // DescriptorSet 0
        spv_emit(*spv.annotations, 71, spv.storage_image_heap_var,
                 33, 0); // Binding 0
        return spv.storage_image_heap_var;
    }
    if spv.texture_heap_var return spv.texture_heap_var;
    array_type := spv_runtime_array_type(spv_image_type(1));
    ptr_type := spv_pointer_type(SPV_UNIFORM_CONSTANT, array_type);
    spv.texture_heap_var = spv_id();
    spv_emit(*spv.types, 59, ptr_type, spv.texture_heap_var,
             SPV_UNIFORM_CONSTANT);
    array_add(*spv_global_vars, spv.texture_heap_var);
    spv_emit(*spv.annotations, 71, spv.texture_heap_var, 34, 0);
    spv_emit(*spv.annotations, 71, spv.texture_heap_var, 33, 0);
    return spv.texture_heap_var;
}

spv_call :: (call: *Code_Procedure_Call) -> u32 {
    callee := "";
    if call.procedure_expression &&
       call.procedure_expression.kind == .IDENT
        callee = (cast(*Code_Ident) call.procedure_expression).name;
    if find_stage_input(callee)
        return spv_stage_input(callee);
    if callee == "gpu_texture" || callee == "gpu_sampler" {
        index := spv_expr(call.arguments_sorted[0]);
        is_sampler := callee == "gpu_sampler";
        read_write := texture_is_read_write(call.type);
        heap := spv_heap_var(read_write, is_sampler);
        elem_type := spv_type(call.type);
        ptr_type := spv_pointer_type(SPV_UNIFORM_CONSTANT, elem_type);
        elem_ptr := spv_id();
        spv_emit(*spv_body, 65, ptr_type, elem_ptr, heap, index);
        id := spv_id();
        spv_emit(*spv_body, 61, elem_type, id, elem_ptr);
        return id;
    }
    if callee == "texel_fetch" {
        image := spv_expr(call.arguments_sorted[0]);
        coord := spv_expr(call.arguments_sorted[1]);
        id := spv_id();
        if call.arguments_sorted.count >= 3 {
            lod := spv_expr(call.arguments_sorted[2]);
            // OpImageFetch, ImageOperands Lod = 0x2
            spv_emit(*spv_body, 95, spv_type(call.type), id, image,
                     coord, 2, lod);
        } else {
            // Storage image read: OpImageRead
            spv_emit(*spv_body, 98, spv_type(call.type), id, image,
                     coord);
        }
        return id;
    }
    if callee == "texture_size" {
        image := spv_expr(call.arguments_sorted[0]);
        id := spv_id();
        // OpImageQuerySize returns ivec2; convert to uvec2
        ivec2 := spv_vector_type(spv_int_type(32, true), 2);
        spv_emit(*spv_body, 104, ivec2, id, image);
        result := spv_id();
        spv_emit(*spv_body, 124, spv_type(call.type), result, id);
        return result;
    }
    if callee == "sample" || callee == "sample_lod" ||
       callee == "sample_bias" {
        image := spv_expr(call.arguments_sorted[0]);
        sampler := spv_expr(call.arguments_sorted[1]);
        uv := spv_expr(call.arguments_sorted[2]);
        sampled := spv_id();
        spv_emit(*spv_body, 86, spv_sampled_image_type(), sampled,
                 image, sampler); // OpSampledImage
        id := spv_id();
        if callee == "sample" {
            spv_emit(*spv_body, 87, spv_type(call.type), id,
                     sampled, uv);
        } else if callee == "sample_lod" {
            lod := spv_expr(call.arguments_sorted[3]);
            spv_emit(*spv_body, 88, spv_type(call.type), id,
                     sampled, uv, 2, lod);
        } else {
            bias := spv_expr(call.arguments_sorted[3]);
            spv_emit(*spv_body, 87, spv_type(call.type), id,
                     sampled, uv, 1, bias);
        }
        return id;
    }
    if callee == "texture_store" {
        image := spv_expr(call.arguments_sorted[0]);
        coord := spv_expr(call.arguments_sorted[1]);
        value := spv_expr(call.arguments_sorted[2]);
        spv_emit(*spv_body, 99, image, coord, value); // OpImageWrite
        return 0;
    }
    if callee == "unpack_unorm4x8" || callee == "pack_unorm4x8" {
        value := spv_expr(call.arguments_sorted[0]);
        id := spv_id();
        // GLSL.std.450 UnpackUnorm4x8 = 64, PackUnorm4x8 = 55
        ext_op: u32 = cast(u32) (ifx callee == "unpack_unorm4x8" then cast(u32) 64 else cast(u32) 55);
        spv_emit(*spv_body, 12, spv_type(call.type), id,
                 spv.glsl_ext, ext_op, value); // OpExtInst
        return id;
    }

    if callee == "workgroup_barrier" ||
       callee == "memory_barrier_storage" ||
       callee == "memory_barrier_workgroup" {
        // Scope: Device=1, Workgroup=2. Semantics: AcquireRelease=8,
        // WorkgroupMemory=256, CrossWorkgroupMemory=512.
        u32_type := spv_int_type(32, false);
        if callee == "workgroup_barrier" {
            scope := spv_const_int(u32_type, 2);
            semantics := spv_const_int(u32_type, 8 | 256);
            // OpControlBarrier execution, memory, semantics
            spv_emit(*spv_body, 224, scope, scope, semantics);
        } else if callee == "memory_barrier_storage" {
            scope := spv_const_int(u32_type, 1);
            semantics := spv_const_int(u32_type, 8 | 64);
            spv_emit(*spv_body, 225, scope, semantics);
        } else {
            scope := spv_const_int(u32_type, 2);
            semantics := spv_const_int(u32_type, 8 | 256);
            spv_emit(*spv_body, 225, scope, semantics);
        }
        return 0;
    }
    if callee == "simd_sum" || callee == "simd_min" ||
       callee == "simd_max" || callee == "simd_ballot" ||
       callee == "simd_broadcast" ||
       callee == "simd_broadcast_first" {
        u32_type := spv_int_type(32, false);
        subgroup := spv_const_int(u32_type, 3); // Scope Subgroup
        value := spv_expr(call.arguments_sorted[0]);
        id := spv_id();
        if callee == "simd_ballot" {
            // OpGroupNonUniformBallot
            spv_emit(*spv_body, 339, spv_type(call.type), id,
                     subgroup, value);
        } else if callee == "simd_broadcast" {
            lane := spv_expr(call.arguments_sorted[1]);
            // OpGroupNonUniformBroadcast
            spv_emit(*spv_body, 337, spv_type(call.type), id,
                     subgroup, value, lane);
        } else if callee == "simd_broadcast_first" {
            // OpGroupNonUniformBroadcastFirst
            spv_emit(*spv_body, 338, spv_type(call.type), id,
                     subgroup, value);
        } else {
            is_float := call.type && call.type.type == .FLOAT;
            opcode: u32 = 349; // OpGroupNonUniformIAdd
            if callee == "simd_sum" && is_float opcode = 350;
            if callee == "simd_min" opcode = 353; // UMin
            if callee == "simd_max" opcode = 356; // UMax
            spv_emit(*spv_body, opcode, spv_type(call.type), id,
                     subgroup, 0, value); // Reduce
        }
        return id;
    }
    if callee == "atomic_add" || callee == "atomic_min" ||
       callee == "atomic_max" || callee == "atomic_and" ||
       callee == "atomic_or" || callee == "atomic_xor" ||
       callee == "atomic_exchange" {
        arg := call.arguments_sorted[0];
        ptr := spv_expr(arg);
        // Threadgroup_Pointer wrapper value is already the
        // Workgroup pointer (spv_type maps wrapper to pointer).
        scope_value: u64 = 1; // Device
        if arg.type && arg.type.type == .STRUCT &&
           wrapper_space(arg.type) == "threadgroup"
            scope_value = 2; // Workgroup
        u32_type := spv_int_type(32, false);
        scope := spv_const_int(u32_type, scope_value);
        semantics := spv_const_int(u32_type, 0); // relaxed
        value := spv_expr(call.arguments_sorted[1]);
        opcode: u32 = 234; // OpAtomicIAdd
        if callee == "atomic_min" opcode = 237; // UMin
        if callee == "atomic_max" opcode = 239; // UMax
        if callee == "atomic_and" opcode = 240;
        if callee == "atomic_or" opcode = 241;
        if callee == "atomic_xor" opcode = 242;
        if callee == "atomic_exchange" opcode = 229;
        if callee == "atomic_add" && call.type &&
           call.type.type == .FLOAT {
            if !spv_used_float_atomic {
                spv_used_float_atomic = true;
                // AtomicFloat32AddEXT
                spv_emit(*spv.capabilities, 17, 6033);
                spv_emit_string(*spv.extensions, 10, .[],
                    "SPV_EXT_shader_atomic_float_add", .[]);
            }
            opcode = 6035; // OpAtomicFAddEXT
        }
        id := spv_id();
        spv_emit(*spv_body, opcode, spv_type(call.type), id, ptr,
                 scope, semantics, value);
        return id;
    }

    if callee == "discard" {
        spv_emit(*spv_body, 252); // OpKill
        return 0;
    }
    if callee == "demote" {
        if !spv_used_demote {
            spv_used_demote = true;
            // DemoteToHelperInvocationEXT
            spv_emit(*spv.capabilities, 17, 5379);
            spv_emit_string(*spv.extensions, 10, .[],
                "SPV_EXT_demote_to_helper_invocation", .[]);
        }
        spv_emit(*spv_body, 5380); // OpDemoteToHelperInvocationEXT
        return 0;
    }
    if callee == "quad_shuffle_x" || callee == "quad_shuffle_y" {
        if !spv_used_quad {
            spv_used_quad = true;
            // GroupNonUniformQuad
            spv_emit(*spv.capabilities, 17, 68);
        }
        u32_type := spv_int_type(32, false);
        subgroup := spv_const_int(u32_type, 3);
        value := spv_expr(call.arguments_sorted[0]);
        direction := spv_const_int(u32_type,
            cast(u64) (ifx callee == "quad_shuffle_y" then 1 else 0));
        id := spv_id();
        // OpGroupNonUniformQuadSwap
        spv_emit(*spv_body, 366, spv_type(call.type), id,
                 subgroup, value, direction);
        return id;
    }
    ext_op := spv_glsl_ext_op(callee, call.type);
    if ext_op {
        operands: [..] u32;
        array_add(*operands, spv_type(call.type));
        id := spv_id();
        array_add(*operands, id);
        array_add(*operands, spv.glsl_ext);
        array_add(*operands, ext_op);
        for call.arguments_sorted
            array_add(*operands, spv_expr(it));
        spv_emit(*spv_body, 12, ..operands); // OpExtInst
        return id;
    }
    helper := find_helper(callee);
    if helper return spv_helper_call(helper, call);
    report_error(tprint("SPIR-V: unsupported call %", callee));
    return spv_const_int(spv_int_type(32, false), 0);
}

spv_assign :: (node: *Code_Node) {
    op := cast(*Code_Binary_Operator) node;
    code := cast(s32) op.operator_type;
    ptr, storage := spv_address(op.left);
    if code == 61 {
        value := spv_expr(op.right);
        spv_store(ptr, value, storage);
        return;
    }
    // Compound: load, binary op, store. Map += to + etc.
    base_code := code;
    if code == 145 base_code = 43;
    if code == 146 base_code = 45;
    if code == 147 base_code = 42;
    if code == 148 base_code = 47;
    if code == 149 base_code = 37;
    if code == 150 base_code = 137;
    if code == 151 base_code = 138;
    if code == 154 base_code = 38;
    if code == 155 base_code = 124;
    if code == 156 base_code = 94;
    current := spv_load(ptr, op.left.type, storage);
    right := spv_expr(op.right);
    opcode := spv_binary_opcode(base_code, op.left.type);
    id := spv_id();
    spv_emit(*spv_body, opcode, spv_type(op.left.type), id,
             current, right);
    spv_store(ptr, id, storage);
}

spv_statement :: (node: *Code_Node) {
    if !node return;
    if node.kind == {
      case .DECLARATION;
        decl := cast(*Code_Declaration) node;
        if decl.type && decl.type.type == .STRUCT {
            name := (cast(*Type_Info_Struct) decl.type).name;
            if name == "Texture_2D" || name == "Texture_Cube" ||
               name == "Sampler" {
                value := spv_expr(decl.expression);
                array_add(*spv_opaque_locals,
                          .{decl, value, decl.type});
                return;
            }
        }
        var_id := spv_make_local(decl);
        if decl.expression {
            value := spv_expr(decl.expression);
            spv_store(var_id, value);
        }
      case .BLOCK;
        block := cast(*Code_Block) node;
        push_scope_depth();
        for block.statements spv_statement(it);
        pop_scope_depth();
      case .USING;
        register_using(cast(*Code_Using) node, false);
      case .RETURN;
        ret := cast(*Code_Return) node;
        spv_return(ret);
      case .BINARY_OPERATOR;
        op := cast(*Code_Binary_Operator) node;
        code := cast(s32) op.operator_type;
        if code == 61 || (code >= 145 && code <= 158)
            spv_assign(node);
        else
            spv_expr(node);
      case .PROCEDURE_CALL;
        spv_expr(node);
      case .IF;
        spv_if_statement(cast(*Code_If) node);
      case .WHILE;
        spv_while_statement(cast(*Code_While) node);
      case .FOR;
        spv_for_statement(cast(*Code_For) node);
      case .LOOP_CONTROL;
        control := cast(*Code_Loop_Control) node;
        if control.control_type == .BREAK {
            spv_emit(*spv_body, 249,
                     spv_loop_merge[spv_loop_merge.count - 1]);
        } else {
            spv_emit(*spv_body, 249,
                     spv_loop_continue[spv_loop_continue.count - 1]);
        }
    }
}

spv_return :: (ret: *Code_Return) {
    if spv_in_helper {
        if ret.arguments_sorted.count == 1 {
            value := spv_expr(ret.arguments_sorted[0]);
            spv_emit(*spv_body, 254, value); // OpReturnValue
        } else {
            spv_emit(*spv_body, 253);
        }
        return;
    }
    // Store return value(s) into output variables.
    if ret.arguments_sorted.count == 1 {
        value_node := ret.arguments_sorted[0];
        is_struct := false;
        if value_node.type && value_node.type.type == .STRUCT {
            count, _ := spv_vector_shape(
                (cast(*Type_Info_Struct) value_node.type).name);
            is_struct = count == 0;
        }
        if spv_return_outputs.count == 1 && !is_struct {
            value := spv_expr(value_node);
            spv_store(spv_return_outputs[0].var_id, value);
        } else {
            // Struct return: extract fields by name.
            value := spv_expr(value_node);
            for output: spv_return_outputs {
                index := spv_field_index(value_node.type, output.name);
                field := spv_id();
                spv_emit(*spv_body, 81, spv_type(output.type), field,
                         value, cast(u32) index);
                spv_store(output.var_id, field);
            }
        }
    } else {
        for value_node, i: ret.arguments_sorted {
            value := spv_expr(value_node);
            if i < spv_return_outputs.count
                spv_store(spv_return_outputs[i].var_id, value);
        }
    }
    spv_emit(*spv_body, 253); // OpReturn
}

// Output variable for a field/return.
spv_make_output :: (name: string, type: *Type_Info,
                    location: s32, builtin: s32) -> u32 {
    type_id := spv_type(type);
    ptr_type := spv_pointer_type(SPV_OUTPUT, type_id);
    var_id := spv_id();
    spv_emit(*spv.types, 59, ptr_type, var_id, SPV_OUTPUT);
    if builtin >= 0 {
        spv_emit(*spv.annotations, 71, var_id, 11,
                 cast(u32) builtin); // BuiltIn
    } else {
        spv_emit(*spv.annotations, 71, var_id, 30,
                 cast(u32) location); // Location
    }
    array_add(*spv_interface, var_id);
    return var_id;
}

spv_make_input :: (name: string, type: *Type_Info,
                   location: s32, flat: bool) -> u32 {
    type_id := spv_type(type);
    ptr_type := spv_pointer_type(SPV_INPUT, type_id);
    var_id := spv_id();
    spv_emit(*spv.types, 59, ptr_type, var_id, SPV_INPUT);
    spv_emit(*spv.annotations, 71, var_id, 30,
             cast(u32) location);
    if flat spv_emit(*spv.annotations, 71, var_id, 14); // Flat
    array_add(*spv_interface, var_id);
    return var_id;
}

spv_emit_entry :: (entry: *Entry) {
    header := entry.header;
    spv_entry_stage = entry.stage;
    spv_body.count = 0;
    spv_locals.count = 0;
    spv_local_vars.count = 0;
    spv_interface.count = 0;
    spv_return_outputs.count = 0;
    spv_arg_fields.count = 0;
    spv_root_ptr = 0;
    current_stage = entry.stage;
    current_has_root = root_decl != null;
    current_stage_inputs = entry_stage_inputs(entry);

    // Argument struct (fragment input / vertex input struct):
    // fields become Location inputs; the parameter is a local
    // struct assembled at entry.
    arg_local: u32 = 0;
    arg_type: *Type_Info = null;
    if header.arguments.count == 1 {
        arg := header.arguments[0];
        arg_type = arg.type;
        if arg_type && arg_type.type == .STRUCT {
            info := cast(*Type_Info_Struct) arg_type;
            count, _ := spv_vector_shape(info.name);
            if !count {
                location := 0;
                for info.members {
                    if it.flags & .OVERLAY continue;
                    if has_note_code(it.notes, "position") continue;
                    flat := has_note_code(it.notes, "flat") ||
                            !spv_is_float(it.type);
                    var_id := spv_make_input(it.name, it.type,
                                             cast(s32) location, flat);
                    array_add(*spv_arg_fields,
                              .{it.name, var_id, it.type, 0});
                    location += 1;
                }
                arg_local = spv_make_local(arg);
            }
        }
    }

    // Outputs from returns.
    if header.returns.count == 1 {
        ret := header.returns[0];
        if ret.type && ret.type.type == .STRUCT {
            info := cast(*Type_Info_Struct) ret.type;
            count, _ := spv_vector_shape(info.name);
            if count {
                var_id := spv_make_output(ret.name, ret.type, 0, -1);
                array_add(*spv_return_outputs,
                          .{ret.name, var_id, ret.type, 0});
            } else {
                location := 0;
                for info.members {
                    if it.flags & .OVERLAY continue;
                    if has_note_code(it.notes, "position") {
                        var_id := spv_make_output(it.name, it.type,
                                                  -1, 0); // Position
                        array_add(*spv_return_outputs,
                                  .{it.name, var_id, it.type, 0});
                    } else {
                        var_id := spv_make_output(it.name, it.type,
                            cast(s32) location, -1);
                        array_add(*spv_return_outputs,
                                  .{it.name, var_id, it.type, 0});
                        location += 1;
                    }
                }
            }
        } else if ret.type {
            var_id := spv_make_output(ret.name, ret.type, 0, -1);
            array_add(*spv_return_outputs, .{ret.name, var_id, ret.type, 0});
        }
    } else {
        location := 0;
        for ret: header.returns {
            if ret.name == "depth" {
                var_id := spv_make_output(ret.name, ret.type, -1, 22);
                array_add(*spv_return_outputs,
                          .{ret.name, var_id, ret.type, 0});
            } else {
                var_id := spv_make_output(ret.name, ret.type,
                    cast(s32) location, -1);
                array_add(*spv_return_outputs,
                          .{ret.name, var_id, ret.type, 0});
                location += 1;
            }
        }
    }

    // Function body.
    using_scopes.count = file_scope_count;
    scope_depth = 0;
    push_scope_depth();
    register_parameter_usings(header, false);
    if arg_local {
        // Assemble argument struct from inputs.
        operands: [..] u32;
        array_add(*operands, spv_value_type(arg_type));
        composite := spv_id();
        array_add(*operands, composite);
        info := cast(*Type_Info_Struct) arg_type;
        for info.members {
            if it.flags & .OVERLAY continue;
            if has_note_code(it.notes, "position") {
                // Position input not available in fragment;
                // zero-fill (frag_coord covers the need).
                zero_ops: [..] u32;
                array_add(*zero_ops, spv_value_type(it.type));
                zero_id := spv_id();
                array_add(*zero_ops, zero_id);
                for 0..3 array_add(*zero_ops, spv_const_float(0));
                spv_emit(*spv_body, 80, ..zero_ops);
                array_add(*operands, zero_id);
                continue;
            }
            found := false;
            for field: spv_arg_fields {
                if field.name == it.name {
                    array_add(*operands,
                              spv_load(field.var_id, field.type));
                    found = true;
                }
            }
            if !found array_add(*operands, spv_const_float(0));
        }
        spv_emit(*spv_body, 80, ..operands);
        spv_store(arg_local, composite);
    }
    if entry.body && entry.body.block
        for entry.body.block.statements spv_statement(it);
    pop_scope_depth();
    // Fallthrough return if body did not return.
    if spv_body.count == 0 ||
       spv_body[spv_body.count - 1] != ((1 << 16) | 253)
        spv_emit(*spv_body, 253);

    // Assemble function into spv.functions.
    fn_type_key := "fn_void";
    fn_type := spv_cache_get(spv.type_cache, fn_type_key);
    if !fn_type {
        fn_type = spv_id();
        array_add(*spv.type_cache, .{fn_type_key, fn_type});
        spv_emit(*spv.types, 33, fn_type, spv_void_type());
    }
    fn_id := spv_id();
    spv_emit(*spv.functions, 54, spv_void_type(), fn_id, 0, fn_type);
    label := spv_id();
    spv_emit(*spv.functions, 248, label); // OpLabel
    for spv_locals array_add(*spv.functions, it);
    for spv_body array_add(*spv.functions, it);
    spv_emit(*spv.functions, 56); // OpFunctionEnd

    // Entry point declaration.
    model: u32 = 0; // Vertex
    if entry.stage == "fragment" model = 4;
    if entry.stage == "compute" model = 5;
    for global_var: spv_global_vars {
        found := false;
        for spv_interface if it == global_var found = true;
        if !found array_add(*spv_interface, global_var);
    }
    before: [..] u32;
    array_add(*before, model);
    array_add(*before, fn_id);
    spv_emit_string(*spv.entry_points, 15, before, header.name,
                    spv_interface);
    if entry.stage == "fragment"
        spv_emit(*spv.execution_modes, 16, fn_id, 7); // OriginUpperLeft
    if entry.stage == "compute" {
        size := find_threadgroup_size(header.name);
        x: u32 = 1; y: u32 = 1; z: u32 = 1;
        if size {
            x = cast(u32) size.x;
            y = cast(u32) size.y;
            z = cast(u32) size.z;
        }
        spv_emit(*spv.execution_modes, 16, fn_id, 17, x, y, z);
    }
}

has_note_code :: (notes: [] string, text: string) -> bool {
    for notes if it == text return true;
    return false;
}

emit_spirv :: (out_filename: string) {
    spv = .{};
    spv_global_vars.count = 0;
    spv_used_float_atomic = false;
    spv_used_demote = false;
    spv_used_quad = false;
    spv_helper_ids.count = 0;
    spv_threadgroup_vars.count = 0;
    spv_opaque_locals.count = 0;
    spv_struct_sizes.count = 0;
    compute_entry_heap_needs();
    // Capabilities: Shader=1, PhysicalStorageBufferAddresses=5347,
    // Int64=11, Float16? added on demand is complex; declare the
    // common set up front.
    spv_emit(*spv.capabilities, 17, 1);    // Shader
    spv_emit(*spv.capabilities, 17, 5347); // PhysicalStorageBufferAddresses
    spv_emit(*spv.capabilities, 17, 11);   // Int64
    spv_emit(*spv.capabilities, 17, 5302); // RuntimeDescriptorArray
    spv_emit(*spv.capabilities, 17, 50);   // ImageQuery
    spv_emit(*spv.capabilities, 17, 39);   // Int8
    spv_emit(*spv.capabilities, 17, 22);   // Int16
    spv_emit(*spv.capabilities, 17, 9);    // Float16
    spv_emit(*spv.capabilities, 17, 61);   // GroupNonUniform
    spv_emit(*spv.capabilities, 17, 62);   // GroupNonUniformVote
    spv_emit(*spv.capabilities, 17, 63);   // GroupNonUniformArithmetic
    spv_emit(*spv.capabilities, 17, 64);   // GroupNonUniformBallot
    spv_emit(*spv.capabilities, 17, 55);   // StorageImageReadWithoutFormat
    spv_emit(*spv.capabilities, 17, 56);   // StorageImageWriteWithoutFormat
    spv_emit_string(*spv.extensions, 10, .[], 
                    "SPV_KHR_physical_storage_buffer", .[]);
    spv.glsl_ext = spv_id();
    spv_emit_string(*spv.ext_imports, 11, .[spv.glsl_ext],
                    "GLSL.std.450", .[]);
    // Root address block { u64 address } in PushConstant
    // storage; push data supplies the address per draw/dispatch.
    if root_decl {
        block_type := spv_id();
        spv_emit(*spv.types, 30, block_type,
                 spv_int_type(64, false)); // OpTypeStruct
        spv_emit(*spv.annotations, 71, block_type, 2); // Block
        spv_emit(*spv.annotations, 72, block_type, 0, 35, 0);
        // MemberDecorate Offset 0
        ptr_type := spv_pointer_type(SPV_PUSH_CONSTANT, block_type);
        spv.root_var = spv_id();
        spv_emit(*spv.types, 59, ptr_type, spv.root_var,
                 SPV_PUSH_CONSTANT);
        array_add(*spv_global_vars, spv.root_var);
    }
    for *helpers {
        if it.body
            array_add(*spv_helper_ids, .{it.header.name, spv_id()});
    }
    for *helpers if it.body spv_emit_helper(it);
    for *entries spv_emit_entry(it);
    if error_count > 0 {
        print("error: % error(s), not writing %\n",
              error_count, out_filename);
        return;
    }
    words: [..] u32;
    array_add(*words, 0x07230203); // magic
    array_add(*words, 0x00010600); // SPIR-V 1.6
    array_add(*words, 0);          // generator
    array_add(*words, spv.next_id); // bound
    array_add(*words, 0);          // schema
    for spv.capabilities array_add(*words, it);
    for spv.extensions array_add(*words, it);
    for spv.ext_imports array_add(*words, it);
    // OpMemoryModel PhysicalStorageBuffer=5348, GLSL450=1
    spv_emit(*words, 14, 5348, 1);
    for spv.entry_points array_add(*words, it);
    for spv.execution_modes array_add(*words, it);
    for spv.annotations array_add(*words, it);
    for spv.types array_add(*words, it);
    for spv.functions array_add(*words, it);
    bytes: string;
    bytes.count = words.count * 4;
    bytes.data = cast(*u8) words.data;
    write_entire_file(out_filename, bytes);
    print("wrote % (% bytes)\n", out_filename, bytes.count);
}


spv_splat :: (value: u32, type: *Type_Info, count: u32) -> u32 {
    vec_type := spv_vector_type(spv_type(type), count);
    operands: [..] u32;
    array_add(*operands, vec_type);
    id := spv_id();
    array_add(*operands, id);
    for 0..cast(s64) count - 1 array_add(*operands, value);
    spv_emit(*spv_body, 80, ..operands);
    return id;
}


spv_block_statements :: (block: *Code_Block) {
    if !block return;
    push_scope_depth();
    for block.statements spv_statement(it);
    pop_scope_depth();
}

spv_branch :: (label: u32) {
    spv_emit(*spv_body, 249, label); // OpBranch
}

spv_label :: (label: u32) {
    spv_emit(*spv_body, 248, label); // OpLabel
}

spv_if_statement :: (node: *Code_If) {
    if node.if_flags & .IS_SWITCH_STATEMENT {
        report_error("SPIR-V: switch statement not yet supported");
        return;
    }
    cond := spv_expr(node.condition);
    then_label := spv_id();
    else_label := spv_id();
    merge_label := spv_id();
    spv_emit(*spv_body, 247, merge_label, 0); // OpSelectionMerge
    spv_emit(*spv_body, 250, cond, then_label,
             ifx node.else_block then else_label else merge_label);
    spv_label(then_label);
    spv_block_statements(node.then_block);
    if !spv_body_terminated() spv_branch(merge_label);
    if node.else_block {
        spv_label(else_label);
        spv_block_statements(node.else_block);
        if !spv_body_terminated() spv_branch(merge_label);
    }
    spv_label(merge_label);
}

spv_body_terminated :: () -> bool {
    if spv_body.count == 0 return false;
    opcode := spv_body[spv_body.count - 1] & 0xFFFF;
    // Last word is an operand usually; scan back for the
    // instruction start is unreliable, so track via a marker:
    // terminators we emit are single-word (OpReturn) or
    // OpBranch (2 words) / OpBranchConditional (4 words).
    if opcode == 253 || opcode == 252 return true;
    if spv_body.count >= 2 &&
       (spv_body[spv_body.count - 2] & 0xFFFF) == 249 &&
       (spv_body[spv_body.count - 2] >> 16) == 2
        return true;
    return false;
}

spv_while_statement :: (node: *Code_While) {
    header := spv_id();
    body_label := spv_id();
    merge_label := spv_id();
    continue_label := spv_id();
    spv_branch(header);
    spv_label(header);
    spv_emit(*spv_body, 246, merge_label, continue_label, 0);
    cond := spv_expr(node.condition);
    spv_emit(*spv_body, 250, cond, body_label, merge_label);
    spv_label(body_label);
    array_add(*spv_loop_merge, merge_label);
    array_add(*spv_loop_continue, continue_label);
    spv_block_statements(node.block);
    spv_loop_merge.count -= 1;
    spv_loop_continue.count -= 1;
    if !spv_body_terminated() spv_branch(continue_label);
    spv_label(continue_label);
    spv_branch(header);
    spv_label(merge_label);
}

spv_for_statement :: (node: *Code_For) {
    if !node.iteration_expression_right {
        report_error("SPIR-V: for over array not yet supported");
        return;
    }
    // Inclusive range: it = a; it <= b; it += 1
    iter_decl := node.ident_decl;
    if !iter_decl {
        report_error("SPIR-V: for loop without iterator decl");
        return;
    }
    var_id := spv_make_local(iter_decl);
    start := spv_expr(node.iteration_expression);
    spv_store(var_id, start);
    header := spv_id();
    body_label := spv_id();
    merge_label := spv_id();
    continue_label := spv_id();
    spv_branch(header);
    spv_label(header);
    spv_emit(*spv_body, 246, merge_label, continue_label, 0);
    current := spv_load(var_id, iter_decl.type);
    end := spv_expr(node.iteration_expression_right);
    cond := spv_id();
    opcode: u32 = cast(u32) (ifx spv_is_signed(iter_decl.type)
                             then 179 else 178);
    spv_emit(*spv_body, opcode, spv_bool_type(), cond, current, end);
    spv_emit(*spv_body, 250, cond, body_label, merge_label);
    spv_label(body_label);
    array_add(*spv_loop_merge, merge_label);
    array_add(*spv_loop_continue, continue_label);
    spv_block_statements(node.block);
    spv_loop_merge.count -= 1;
    spv_loop_continue.count -= 1;
    if !spv_body_terminated() spv_branch(continue_label);
    spv_label(continue_label);
    current2 := spv_load(var_id, iter_decl.type);
    one := spv_const_int(spv_type(iter_decl.type), 1);
    next := spv_id();
    spv_emit(*spv_body, 129, spv_type(iter_decl.type), next,
             current2, one);
    spv_store(var_id, next);
    spv_branch(header);
    spv_label(merge_label);
}


// GLSL.std.450 extended instruction for a math builtin, 0 if
// none. Names follow MSL like the module.
spv_glsl_ext_op :: (name: string, type: *Type_Info) -> u32 {
    is_float := spv_is_float(type);
    signed := spv_is_signed(type);
    if name == "sin" return 13;
    if name == "cos" return 14;
    if name == "tan" return 15;
    if name == "asin" return 16;
    if name == "acos" return 17;
    if name == "atan" return 18;
    if name == "sinh" return 19;
    if name == "cosh" return 20;
    if name == "tanh" return 21;
    if name == "exp" return 27;
    if name == "log" return 28;
    if name == "exp2" return 29;
    if name == "log2" return 30;
    if name == "sqrt" return 31;
    if name == "rsqrt" return 32;
    if name == "pow" return 26;
    if name == "floor" return 8;
    if name == "ceil" return 9;
    if name == "fract" return 10;
    if name == "trunc" return 3;
    if name == "round" return 1;
    if name == "abs" return cast(u32) (ifx is_float then 4 else 5);
    if name == "sign" return cast(u32) (ifx is_float then 6 else 7);
    if name == "min" {
        if is_float return 37;
        return cast(u32) (ifx signed then 39 else 38);
    }
    if name == "max" {
        if is_float return 40;
        return cast(u32) (ifx signed then 42 else 41);
    }
    if name == "clamp" {
        if is_float return 43;
        return cast(u32) (ifx signed then 45 else 44);
    }
    if name == "mix" return 46;
    if name == "step" return 48;
    if name == "smoothstep" return 49;
    if name == "fma" return 50;
    if name == "length" return 66;
    if name == "distance" return 67;
    if name == "cross" return 68;
    if name == "normalize" return 69;
    if name == "reflect" return 71;
    if name == "refract" return 72;
    if name == "find_lsb" return 73;
    if name == "find_msb" return cast(u32) (ifx signed then 74 else 75);
    return 0;
}

spv_stage_input_type :: (name: string) -> u32 {
    if name == "frag_coord"
        return spv_vector_type(spv_float_type(32), 4);
    if name == "dispatch_thread_id" || name == "workgroup_thread_id" ||
       name == "workgroup_id" || name == "workgroup_count"
        return spv_vector_type(spv_int_type(32, false), 3);
    if name == "front_facing" return spv_bool_type();
    return spv_int_type(32, false);
}

spv_helper_call :: (helper: *Entry, call: *Code_Procedure_Call) -> u32 {
    fn_id := spv_cache_get(spv_helper_ids, helper.header.name);
    operands: [..] u32;
    return_type := spv_void_type();
    if helper.header.returns.count == 1
        return_type = spv_type(helper.header.returns[0].type);
    array_add(*operands, return_type);
    id := spv_id();
    array_add(*operands, id);
    array_add(*operands, fn_id);
    for call.arguments_sorted
        array_add(*operands, spv_expr(it));
    if helper.needs_root
        array_add(*operands, spv_root_pointer());
    for need: helper.needs_stage_inputs
        array_add(*operands, spv_stage_input(need));
    for decl: helper.needs_threadgroup
        array_add(*operands, spv_threadgroup_var(decl));
    spv_emit(*spv_body, 57, ..operands); // OpFunctionCall
    return id;
}

spv_threadgroup_var :: (decl: *Code_Declaration) -> u32 {
    for spv_threadgroup_vars if it.decl == decl return it.var_id;
    type_id := spv_type(decl.type);
    ptr_type := spv_pointer_type(SPV_WORKGROUP, type_id);
    var_id := spv_id();
    spv_emit(*spv.types, 59, ptr_type, var_id, SPV_WORKGROUP);
    array_add(*spv_threadgroup_vars, .{decl, var_id, decl.type});
    return var_id;
}

spv_emit_helper :: (helper: *Entry) {
    header := helper.header;
    fn_id := spv_cache_get(spv_helper_ids, header.name);
    spv_body.count = 0;
    spv_locals.count = 0;
    spv_local_vars.count = 0;
    spv_return_outputs.count = 0;
    spv_root_ptr = 0;
    spv_in_helper = true;
    current_stage = "helper";
    current_has_root = helper.needs_root;
    current_stage_inputs = helper.needs_stage_inputs;

    // Parameters: declared, then threaded root/stage/threadgroup.
    param_types: [..] u32;
    param_ids: [..] u32;
    for arg: header.arguments {
        array_add(*param_types, spv_type(arg.type));
        array_add(*param_ids, spv_id());
    }
    root_param: u32 = 0;
    if helper.needs_root && root_decl {
        root_type := cast(*Type_Info_Pointer) root_decl.type;
        array_add(*param_types, spv_pointer_type(
            SPV_PHYSICAL_STORAGE_BUFFER,
            spv_type(root_type.pointer_to)));
        root_param = spv_id();
        array_add(*param_ids, root_param);
        spv_root_ptr = root_param;
    }
    stage_params: [..] Spv_Output;
    for need: helper.needs_stage_inputs {
        array_add(*param_types, spv_stage_input_type(need));
        param_id := spv_id();
        array_add(*param_ids, param_id);
        array_add(*stage_params, .{need, param_id, null, 0});
    }
    for decl: helper.needs_threadgroup {
        array_add(*param_types, spv_pointer_type(
            SPV_WORKGROUP, spv_type(decl.type)));
        param_id := spv_id();
        array_add(*param_ids, param_id);
        array_add(*spv_threadgroup_vars, .{decl, param_id, decl.type});
    }
    // Stage inputs in helper read the parameter, via arg_fields.
    spv_arg_fields.count = 0;
    for stage_params array_add(*spv_arg_fields, it);

    return_type := spv_void_type();
    if header.returns.count == 1
        return_type = spv_type(header.returns[0].type);
    fn_type := spv_id();
    operands: [..] u32;
    array_add(*operands, fn_type);
    array_add(*operands, return_type);
    for param_types array_add(*operands, it);
    spv_emit(*spv.types, 33, ..operands); // OpTypeFunction

    using_scopes.count = file_scope_count;
    scope_depth = 0;
    push_scope_depth();
    register_parameter_usings(header, false);
    // Declared params become locals.
    for arg, i: header.arguments {
        var_id := spv_make_local(arg);
        spv_store(var_id, param_ids[i]);
    }
    if helper.body && helper.body.block
        for helper.body.block.statements spv_statement(it);
    pop_scope_depth();
    if !spv_body_terminated() {
        if return_type == spv_void_type() {
            spv_emit(*spv_body, 253);
        } else {
            zero := spv_const_int(spv_int_type(32, false), 0);
            spv_emit(*spv_body, 254, zero); // OpReturnValue
        }
    }
    spv_emit(*spv.functions, 54, return_type, fn_id, 0, fn_type);
    for i: 0..param_ids.count - 1
        spv_emit(*spv.functions, 55, param_types[i], param_ids[i]);
    label := spv_id();
    spv_emit(*spv.functions, 248, label);
    for spv_locals array_add(*spv.functions, it);
    for spv_body array_add(*spv.functions, it);
    spv_emit(*spv.functions, 56);
    spv_in_helper = false;
}


spv_value_type :: (type: *Type_Info) -> u32 {
    saved := spv_value_mode;
    spv_value_mode = true;
    id := spv_type(type);
    spv_value_mode = saved;
    return id;
}


spv_is_buffer :: (storage: u32) -> bool {
    return storage == SPV_PHYSICAL_STORAGE_BUFFER;
}


spv_alignment :: (type: *Type_Info) -> u32 {
    if type.runtime_size >= 8 return 8;
    if type.runtime_size >= 4 return 4;
    if type.runtime_size >= 2 return 2;
    return 1;
}
