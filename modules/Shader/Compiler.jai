// Shader compiler: intercept Jai shader file, emit MSL.
// Build driver: jai driver.jai
// Run: ./driver triangle.jai [triangle.metal] [...]

// Shader compiler library. Call compile_shader(input, target)
// from a build metaprogram (#run); see build_shader.jai at the
// project root. Compiler module procedures are compile-time only,
// so there is no CLI driver.

trim_suffix :: (s: string, suffix: string) -> string {
    if ends_with(s, suffix) return slice(s, 0, s.count - suffix.count);
    return s;
}

Shader_Target :: enum {
    METAL;
    SPIRV;
}

// filename is the .jai shader, with or without the extension.
// Outputs sit next to it: .metal + .metallib for METAL,
// .spv for SPIRV.
compile_shader :: (filename: string, target: Shader_Target) {
    base := trim_suffix(filename, ".jai");

    if target == {
      case .METAL;
        metal_filename := tprint("%.metal", base);
        compile_shader_metal(tprint("%.jai", base), metal_filename);
        compile_metallib(metal_filename, tprint("%.metallib", base));
      case .SPIRV;
        compile_shader_spirv(tprint("%.jai", base),
                             tprint("%.spv", base));
    }
}

format_float :: (value: float64, decimals: s32) -> string {
    // %.6f style without printf.
    scale := 1;
    for 0..decimals-1 scale *= 10;
    scaled := cast(s64) (value * cast(float64) scale + 0.5);
    frac := tprint("%", scaled % scale);
    while frac.count < decimals frac = tprint("0%", frac);
    return tprint("%.%", scaled / scale, frac);
}

Entry :: struct {
    header: *Code_Procedure_Header;
    body:   *Code_Procedure_Body;
    stage:  string;
    // Helpers only: implicit inputs the body (transitively) reaches.
    // MSL has no closures or global argument buffers, so these are
    // threaded through as extra parameters at every call site.
    needs_root:     bool;
    // Stage-input builtin names (vertex_id, frag_coord, ...) the
    // body (transitively) calls; threaded like @root.
    needs_stage_inputs: [..] string;
    // @threadgroup globals the body (transitively) reaches. Each is
    // threaded as a `threadgroup T* name` parameter; the compute
    // entry owns the actual `threadgroup T name[N];` declaration.
    needs_threadgroup: [..] *Code_Declaration;
    // Descriptor heaps: gpu_texture(index) reads the texture pool
    // base ID at [[buffer(1)]], gpu_sampler(index) loads from the
    // sampler ID array at [[buffer(2)]]. Threaded like @root.
    needs_texture_heap: bool;
    needs_sampler_heap: bool;
    subs: [] *Code_Node;
}

entries: [..] Entry;
helpers: [..] Entry;
bodies:  [..] *Code_Procedure_Body;
body_subs: [..] [] *Code_Node;
// What the function currently being emitted can pass to a helper.
current_stage: string;
current_returns: [] *Code_Declaration;
current_return_struct: string;
current_has_root: bool;
current_stage_inputs: [..] string;
current_threadgroup: [..] *Code_Declaration;
current_texture_heap: bool;
current_sampler_heap: bool;
structs: [..] *Code_Struct;
enums: [..] *Code_Enum;
root_decl: *Code_Declaration;
root_names: [..] string; // every @root name, for write checks
// `using` scope checking (Jacky, 2026-12-24): a bare field
// ident resolves to the struct member declaration itself, so
// emission keeps a scope stack of in-scope `using` bases and
// emits base.field for the innermost scope providing that
// member. Shadowing comes from Jai's own resolution: a local
// named like the field resolves to the local, not the member.
// The base is captured as text at the `using` point, freezing
// its resolution against later shadowing scopes, and is
// re-emitted per access, so the base must be a repeatable
// lvalue (variable, member, index, deref) with no calls or
// assignments in it.
Using_Scope :: struct {
    base_expr: *Code_Node; // null for declaration form
    base_decl: *Code_Declaration; // declaration form only
    base_text: string;
    separator: string; // "." or "->"
    members: [..] *Code_Declaration;
    depth: s32; // 0 = file scope
    // Base storage sits inside the constant @root struct, so
    // writing a bare field (or through a non-pointer field)
    // writes constant memory.
    in_root_constant: bool;
    // Fields are packed buffer-struct storage (matrix fields
    // load/store, array elements are packed), as opposed to
    // IO-struct or vector-component fields.
    packed_fields: bool;
    // Implicit inputs reaching this scope through its base;
    // a helper using a bare field from a file-scope scope
    // needs them threaded.
    needs_root: bool;
    needs_threadgroup: [..] *Code_Declaration;
}
using_scopes: [..] Using_Scope;
file_scope_count: s64;
scope_depth: s32;
using_nodes: [..] *Code_Using;
threadgroup_decls: [..] *Code_Declaration;
// Companion `<entry>_threadgroup_size` constants, by entry name.
threadgroup_sizes: [..] Threadgroup_Size;
error_count: s32;
// Preamble helpers actually used by this shader; the rest are
// not emitted. Computed by compute_preamble_needs().
preamble_matrix4: bool;
preamble_matrix3: bool;
preamble_matrix2: bool;
preamble_matrix4x3: bool;
preamble_mod: [4] bool; // float, float2, float3, float4
preamble_simd_ballot: bool;
// Set while emitting the address of a packed matrix field or
// element, so that one access emits raw storage, not a load.
suppress_packed_load: bool;

Threadgroup_Size :: struct {
    entry_name: string;
    x: s64; y: s64; z: s64;
}

report_error :: (message: string) {
    print("error: %\n", message);
    error_count += 1;
}

// Stage-input builtins: name, MSL type, entry attribute, stages.
// simdgroup_size have no vertex attribute in MSL, so
// vertex is excluded even though the module comment says all.
Stage_Input :: struct {
    name: string;
    msl_type: string;
    attribute: string;
    stages: string; // space-separated stage names
}

stage_inputs :: Stage_Input.[
    .{"vertex_id",             "uint",  "vertex_id",                    "vertex"},
    .{"instance_id",           "uint",  "instance_id",                  "vertex"},
    .{"frag_coord",            "float4","position",                     "fragment"},
    .{"front_facing",          "bool",  "front_facing",                 "fragment"},
    .{"primitive_id",          "uint",  "primitive_id",                 "fragment"},
    .{"dispatch_thread_id",    "uint3", "thread_position_in_grid",      "compute"},
    .{"workgroup_thread_id",   "uint3", "thread_position_in_threadgroup","compute"},
    .{"workgroup_id",          "uint3", "threadgroup_position_in_grid", "compute"},
    .{"workgroup_count",       "uint3", "threadgroups_per_grid",        "compute"},
    .{"workgroup_thread_index","uint",  "thread_index_in_threadgroup",  "compute"},
    .{"simdgroup_size",        "uint",  "threads_per_simdgroup",        "fragment compute"},
];

find_stage_input :: (name: string) -> *Stage_Input {
    for *stage_inputs if it.name == name return it;
    return null;
}

stage_input_allowed :: (input: *Stage_Input, stage: string) -> bool {
    // stages is space-separated; substring check is exact enough
    // because no stage name is a substring of another.
    found, _ := contains(input.stages, stage);
    return found;
}

has_stage_need :: (helper: *Entry, name: string) -> bool {
    for helper.needs_stage_inputs if it == name return true;
    return false;
}

add_stage_need :: (helper: *Entry, name: string) -> bool {
    if has_stage_need(helper, name) return false;
    array_add(*helper.needs_stage_inputs, name);
    return true;
}
current_filename: string;
shader_filename: string;

reset_state :: () {
    entries.count = 0;
    helpers.count = 0;
    bodies.count = 0;
    body_subs.count = 0;
    structs.count = 0;
    enums.count = 0;
    threadgroup_decls.count = 0;
    threadgroup_sizes.count = 0;
    root_decl = null;
    root_names.count = 0;
    using_scopes.count = 0;
    file_scope_count = 0;
    scope_depth = 0;
    using_nodes.count = 0;
    error_count = 0;
    preamble_matrix4 = false;
    preamble_matrix3 = false;
    preamble_matrix2 = false;
    preamble_matrix4x3 = false;
    for *preamble_mod it.* = false;
    preamble_simd_ballot = false;
}

compile_shader_metal :: (filename: string, out_filename: string) {
    compile_shader_frontend(filename, out_filename, false);
}

compile_shader_spirv :: (filename: string, out_filename: string) {
    compile_shader_frontend(filename, out_filename, true);
}

// Shared front-end: intercept, collect, analyze, then emit
// MSL or SPIR-V.
compile_shader_frontend :: (filename: string, out_filename: string,
                            spirv: bool) {
    reset_state();
    start_time := current_time_monotonic();
    current_filename = filename;
    shader_filename = filename;
    w := compiler_create_workspace(filename);
    if !w { print("Workspace creation failed.\n"); return; }
    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);
    options.output_type = .NO_OUTPUT;
    import_path: [..] string;
    array_add(*import_path, tprint("%/modules", get_working_directory()));
    array_add(*import_path, ..options.import_path);
    options.import_path = import_path;
    set_build_options(options, w);
    compiler_begin_intercept(w);
    if filename.count && filename[0] != 47 // not absolute
        add_build_file(tprint("%/%", get_working_directory(), filename), w);
    else
        add_build_file(filename, w);
    front_end_failed := false;
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
          case .ERROR;
            front_end_failed = true;
          case .TYPECHECKED;
            tc := cast(*Message_Typechecked) message;
            for tc.procedure_headers collect_procedure(it.expression);
            for tc.procedure_bodies {
                array_add(*bodies, it.expression);
                array_add(*body_subs, it.subexpressions);
            }
            for tc.structs           array_add(*structs, it.expression);
            for tc.others if it.expression.kind == .ENUM
                array_add(*enums, cast(*Code_Enum) it.expression);
            for tc.others if it.expression.kind == .USING
                array_add(*using_nodes,
                    cast(*Code_Using) it.expression);
            for tc.declarations {
                decl := it.expression;
                if has_note(decl.notes, "root") {
                    known := false;
                    for root_names if it == decl.name known = true;
                    if !known {
                        if root_names.count > 0
                            report_error(tprint("multiple @root globals ('%' and '%'; one @root per file)",
                                root_names[0], decl.name));
                        array_add(*root_names, decl.name);
                    }
                    if !root_decl root_decl = decl;
                }
                if has_note(decl.notes, "threadgroup") array_add(*threadgroup_decls, decl);
                if ends_with(decl.name, "_threadgroup_size")
                    collect_threadgroup_size(decl);
            }
          case .COMPLETE;
            complete := cast(*Message_Complete) message;
            if complete.error_code != .NONE front_end_failed = true;
            break;
        }
    }
    compiler_end_intercept(w);
    front_end_time := current_time_monotonic();
    for entry, entry_index: entries {
        for body, body_index: bodies if body.header == entry.header {
            entries[entry_index].body = body;
            entries[entry_index].subs = body_subs[body_index];
        }
    }
    for helper, helper_index: helpers {
        for body, body_index: bodies if body.header == helper.header {
            helpers[helper_index].body = body;
            helpers[helper_index].subs = body_subs[body_index];
        }
    }
    resolve_file_using();
    analyze_helpers();
    if front_end_failed {
        print("error: front-end failed for %, not writing %\n", filename, out_filename);
    } else if spirv {
        emit_spirv(out_filename);
    } else {
        emit_msl(out_filename);
    }
    end_time := current_time_monotonic();
    front, _ := to_float64_seconds(front_end_time - start_time);
    emit, _  := to_float64_seconds(end_time - front_end_time);
    total, _ := to_float64_seconds(end_time - start_time);
    lines := count_lines(filename);
    print("\nStats for %:\n", filename);
    print("Lexer lines processed: %\n", lines);
    print("Front-end time: % seconds.\n", format_float(front, 6));
    print("Emit      time: % seconds.\n", format_float(emit, 6));
    print("Total     time: % seconds.\n", format_float(total, 6));
}

count_lines :: (filename: string) -> s64 {
    data, success := read_entire_file(filename);
    if !success return 0;
    count: s64 = 0;
    for data if it == 10 count += 1;
    return count;
}

// Innermost in-scope `using` providing this bare ident's
// member declaration, or null. The right side of a dot also
// resolves to the member declaration; only a bare ident is
// provided by a `using`.
find_using_scope :: (ident: *Code_Ident) -> *Using_Scope {
    if ident.flags & .IS_RHS_OF_DOT_DEREFERENCE return null;
    if !ident.resolved_declaration return null;
    i := using_scopes.count - 1;
    while i >= 0 {
        scope := *using_scopes[i];
        for scope.members
            if it == ident.resolved_declaration return scope;
        i -= 1;
    }
    return null;
}

push_scope_depth :: () {
    scope_depth += 1;
}

pop_scope_depth :: () {
    while using_scopes.count > file_scope_count &&
          using_scopes[using_scopes.count - 1].depth == scope_depth
        using_scopes.count -= 1;
    scope_depth -= 1;
}

// Idents occurring in a `using` base expression (not in a
// declaration initializer, which is not part of the access).
collect_base_idents :: (node: *Code_Node,
                        result: *[..] *Code_Ident) {
    if !node return;
    if node.kind == {
      case .IDENT;
        array_add(result, cast(*Code_Ident) node);
      case .BINARY_OPERATOR;
        op := cast(*Code_Binary_Operator) node;
        collect_base_idents(op.left, result);
        collect_base_idents(op.right, result);
      case .UNARY_OPERATOR;
        collect_base_idents(
            (cast(*Code_Unary_Operator) node).subexpression, result);
      case .CAST;
        collect_base_idents((cast(*Code_Cast) node).expression,
                            result);
      case .PROCEDURE_CALL;
        call := cast(*Code_Procedure_Call) node;
        collect_base_idents(call.procedure_expression, result);
        for call.arguments_sorted collect_base_idents(it, result);
      case .LITERAL;
        lit := cast(*Code_Literal) node;
        if lit.value_type == .STRUCT && lit.struct_literal_info {
            for lit.struct_literal_info.arguments
                collect_base_idents(it, result);
        }
        if lit.value_type == .ARRAY && lit.array_literal_info {
            for lit.array_literal_info.array_members
                collect_base_idents(it, result);
        }
    }
}

// Does this expression denote storage inside the constant
// @root struct (as opposed to device memory reached through
// a pointer field, or thread/threadgroup storage)?
expr_in_root_constant :: (node: *Code_Node) -> bool {
    if !node return false;
    if node.kind == .DECLARATION
        return cast(*Code_Declaration) node == root_decl;
    if node.kind == .IDENT {
        ident := cast(*Code_Ident) node;
        if root_decl && ident.resolved_declaration == root_decl
            return true;
        scope := find_using_scope(ident);
        if scope && scope.in_root_constant
            return !(node.type && node.type.type == .POINTER);
        return false;
    }
    if node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        if op.operator_type == cast(Operator_Type) 46 ||
           op.operator_type == cast(Operator_Type) 500 {
            if node.type && node.type.type == .POINTER
                return false;
            return expr_in_root_constant(op.left);
        }
    }
    return false;
}

// Implicit inputs a scope reaches through its base, plus
// whether its base storage is in the constant root. Recomputed
// to a fixpoint for file scopes, whose bases can reach each
// other in any source order.
compute_scope_flags :: (scope: *Using_Scope) {
    scope.needs_root = false;
    scope.needs_threadgroup.count = 0;
    if scope.base_decl {
        if scope.base_decl == root_decl scope.needs_root = true;
        for threadgroup_decls
            if it == scope.base_decl
                array_add(*scope.needs_threadgroup, it);
        scope.in_root_constant = scope.base_decl == root_decl;
        return;
    }
    idents: [..] *Code_Ident;
    collect_base_idents(scope.base_expr, *idents);
    for ident: idents {
        if root_decl && ident.resolved_declaration == root_decl
            scope.needs_root = true;
        for decl: threadgroup_decls {
            if ident.resolved_declaration == decl {
                found := false;
                for existing: scope.needs_threadgroup
                    if existing == decl found = true;
                if !found array_add(*scope.needs_threadgroup, decl);
            }
        }
        other := find_using_scope(ident);
        if other && other != scope {
            if other.needs_root scope.needs_root = true;
            for decl: other.needs_threadgroup {
                found := false;
                for existing: scope.needs_threadgroup
                    if existing == decl found = true;
                if !found array_add(*scope.needs_threadgroup, decl);
            }
        }
    }
    scope.in_root_constant = expr_in_root_constant(scope.base_expr);
}

// A base is re-emitted at every bare-field access, so it must
// be a repeatable lvalue with no side effects: variable,
// member, index (with a side-effect-free index), deref, or a
// cast of one of those. Calls and assignments are rejected.
base_is_repeatable :: (node: *Code_Node) -> bool {
    if !node return false;
    if node.kind == .IDENT || node.kind == .LITERAL return true;
    if node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        code := cast(s32) op.operator_type;
        if code == 61 || (code >= 145 && code <= 158) return false;
        return base_is_repeatable(op.left) &&
               base_is_repeatable(op.right);
    }
    if node.kind == .UNARY_OPERATOR
        return base_is_repeatable(
            (cast(*Code_Unary_Operator) node).subexpression);
    if node.kind == .CAST
        return base_is_repeatable((cast(*Code_Cast) node).expression);
    return false;
}

// The declaration a base expression is rooted at, if any:
// args.outer -> args, tile[id.x] -> tile, local -> local.
base_root_decl :: (node: *Code_Node) -> *Code_Declaration {
    if !node return null;
    if node.kind == .DECLARATION
        return cast(*Code_Declaration) node;
    if node.kind == .IDENT
        return (cast(*Code_Ident) node).resolved_declaration;
    if node.kind == .BINARY_OPERATOR
        return base_root_decl((cast(*Code_Binary_Operator) node).left);
    if node.kind == .UNARY_OPERATOR
        return base_root_decl(
            (cast(*Code_Unary_Operator) node).subexpression);
    if node.kind == .CAST
        return base_root_decl((cast(*Code_Cast) node).expression);
    return null;
}

// Register one `using` node as a scope at the current depth.
// for_scan is the helper needs analysis: same members and
// flags, but no base-text capture and no errors (emission
// reports those once). File scopes capture base text after
// all of them are registered, since a file-scope base can
// reach another file-scope `using` declared later in the file.
register_using :: (using_node: *Code_Using, for_scan: bool,
                   param_decl: *Code_Declaration = null) {
    expr := using_node.expression;
    if !expr || expr.kind == .DIRECTIVE_IMPORT return;
    // `using Mode;` / `using m;` (enum): members already emit
    // as Mode::ON through the enum path; nothing to register.
    if expr.type && expr.type.type == .ENUM return;
    if expr.type && expr.type.type == .TYPE {
        decl := base_root_decl(expr);
        if decl && decl.expression &&
           decl.expression.kind == .ENUM return;
        if !for_scan
            report_error("`using` on a type is only supported for enums");
        return;
    }
    base_decl: *Code_Declaration = null;
    base_type := expr.type;
    if expr.kind == .DECLARATION {
        base_decl = cast(*Code_Declaration) expr;
        base_type = base_decl.type;
    }
    if param_decl {
        // Parameter `using`: the using expression is a bare
        // ident with no resolved declaration or type; the
        // parameter declaration carries both.
        base_decl = param_decl;
        base_type = param_decl.type;
    }
    if !for_scan && !base_decl && !base_is_repeatable(expr) {
        report_error("`using` base must be a variable, member, index or deref with no calls or assignments (it is re-emitted at every field access)");
        return;
    }
    // File-scope globals other than @root/@threadgroup do not
    // exist in the shader dialect (nothing emits them), so a
    // base rooted at one cannot lower.
    root_of_base := base_root_decl(expr);
    if !for_scan && root_of_base &&
       (root_of_base.flags & .IS_GLOBAL) &&
       root_of_base != root_decl {
        is_threadgroup := false;
        for threadgroup_decls if it == root_of_base
            is_threadgroup = true;
        // A bare field ident roots at its member declaration,
        // which is not a global; only a real global lands here.
        if !is_threadgroup && in_shader_file(expr) {
            report_error(tprint("`using` on file-scope global '%' is not supported (only @root and @threadgroup globals exist in a shader)", root_of_base.name));
            return;
        }
    }
    is_pointer := false;
    struct_type := base_type;
    if struct_type && struct_type.type == .POINTER {
        is_pointer = true;
        struct_type = (cast(*Type_Info_Pointer) struct_type).pointer_to;
        if struct_type && struct_type.type == .POINTER {
            if !for_scan
                report_error("`using` on a pointer to a pointer is not supported");
            return;
        }
    }
    if !struct_type || struct_type.type != .STRUCT {
        if !for_scan
            report_error("`using` base must be a struct or pointer to struct");
        return;
    }
    struct_name := (cast(*Type_Info_Struct) struct_type).name;
    if wrapper_space(struct_type).count {
        if !for_scan
            report_error(tprint("`using` on % is not supported; use its .data instead", struct_name));
        return;
    }
    if packed_matrix_name(struct_type).count ||
       struct_name == "Texture_2D" || struct_name == "Texture_Cube" ||
       struct_name == "Sampler" {
        if !for_scan
            report_error(tprint("`using` on % is not supported (its storage has no MSL fields to name)", struct_name));
        return;
    }
    // Members the scope provides, after an only/except filter.
    // The filter matters when an outer scope provides the same
    // member: Jai resolution already picked a side, and the
    // innermost scope containing the member must be that side.
    filter_names: [..] string;
    if using_node.filter_type != .NONE && using_node.filter_expression {
        filter_expr := using_node.filter_expression;
        if filter_expr.kind == .CAST
            filter_expr = (cast(*Code_Cast) filter_expr).expression;
        if filter_expr.kind == .LITERAL {
            lit := cast(*Code_Literal) filter_expr;
            if lit.value_type == .ARRAY && lit.array_literal_info {
                for lit.array_literal_info.array_members {
                    if it.kind == .IDENT
                        array_add(*filter_names,
                            (cast(*Code_Ident) it).name);
                    if it.kind == .LITERAL &&
                       (cast(*Code_Literal) it).value_type == .STRING
                        array_add(*filter_names,
                            (cast(*Code_Literal) it)._string);
                }
            }
        }
    }
    scope: Using_Scope;
    scope.base_decl = base_decl;
    if !base_decl scope.base_expr = expr;
    scope.separator = ".";
    if is_pointer scope.separator = "->";
    scope.depth = scope_depth;
    for structs {
        if cast(*Type_Info) it.defined_type != struct_type continue;
        scope.packed_fields = is_shader_struct(it) &&
            !is_io_struct_name(struct_name);
        if it.block {
            for it.block.members {
                if it.kind != .DECLARATION continue;
                member := cast(*Code_Declaration) it;
                if using_node.filter_type == .ONLY {
                    found := false;
                    for filter_names if it == member.name
                        found = true;
                    if !found continue;
                }
                if using_node.filter_type == .EXCEPT {
                    found := false;
                    for filter_names if it == member.name
                        found = true;
                    if found continue;
                }
                array_add(*scope.members, member);
            }
        }
        break;
    }
    if scope_depth == 0 && !for_scan {
        // File scope: capture and flags after every file scope
        // is registered (resolve_file_using).
        array_add(*using_scopes, scope);
        return;
    }
    compute_scope_flags(*scope);
    if !for_scan {
        if base_decl {
            scope.base_text = base_decl.name;
        } else {
            builder: String_Builder;
            emit_expr_prec(*builder, expr, 14);
            scope.base_text = builder_to_string(*builder);
        }
    }
    array_add(*using_scopes, scope);
}


// Parameter `using` declarations: (using o: Outer) brings
// o's fields into the body. They live on the header, not in
// the body statements, and scope over the whole body.
register_parameter_usings :: (header: *Code_Procedure_Header,
                              for_scan: bool) {
    for using_node: header.parameter_usings {
        param_decl: *Code_Declaration = null;
        if using_node.expression &&
           using_node.expression.kind == .IDENT {
            name := (cast(*Code_Ident) using_node.expression).name;
            for header.arguments
                if it.name == name param_decl = it;
        }
        register_using(using_node, for_scan, param_decl);
    }
}

// File-scope `using` nodes, in source order, become the
// bottom of the scope stack for every entry and helper.
resolve_file_using :: () {
    file_usings: [..] *Code_Using;
    for using_nodes {
        if !it.expression ||
           it.expression.kind == .DIRECTIVE_IMPORT continue;
        if !in_shader_file(cast(*Code_Node) it) continue;
        array_add(*file_usings, it);
    }
    // Insertion sort by source position.
    for i: 1..file_usings.count - 1 {
        j := i;
        while j > 0 &&
              (file_usings[j].l0 < file_usings[j - 1].l0 ||
               (file_usings[j].l0 == file_usings[j - 1].l0 &&
                file_usings[j].c0 < file_usings[j - 1].c0)) {
            tmp := file_usings[j];
            file_usings[j] = file_usings[j - 1];
            file_usings[j - 1] = tmp;
            j -= 1;
        }
    }
    scope_depth = 0;
    for file_usings register_using(it, false);
    file_scope_count = using_scopes.count;
    // Flags to a fixpoint: a file-scope base can reach another
    // file-scope scope declared later in the file.
    for 0..using_scopes.count {
        for *using_scopes compute_scope_flags(it);
    }
    // Capture base text now that every file scope is present,
    // so a base reaching a later-declared scope resolves.
    // Repeated passes: a base captured through a scope whose
    // own base text is not captured yet comes out short
    // (`using outer;` before `using args: *Root; @root`), and
    // the next pass repairs it. Chain length is at most the
    // scope count.
    for 0..using_scopes.count {
        for *using_scopes {
            if it.base_decl {
                it.base_text = it.base_decl.name;
            } else if it.base_expr {
                builder: String_Builder;
                emit_expr_prec(*builder, it.base_expr, 14);
                it.base_text = builder_to_string(*builder);
            }
        }
    }
}

// `cs_main_threadgroup_size :: u32x3.{64, 1, 1};`
collect_threadgroup_size :: (decl: *Code_Declaration) {
    if !decl.expression || decl.expression.kind != .LITERAL return;
    lit := cast(*Code_Literal) decl.expression;
    if lit.value_type != .STRUCT || !lit.struct_literal_info return;
    args := lit.struct_literal_info.arguments;
    if args.count != 3 return;
    size: Threadgroup_Size;
    size.entry_name = trim_suffix(decl.name, "_threadgroup_size");
    size.x = (cast(*Code_Literal) args[0])._s64;
    size.y = (cast(*Code_Literal) args[1])._s64;
    size.z = (cast(*Code_Literal) args[2])._s64;
    for threadgroup_sizes if it.entry_name == size.entry_name return;
    array_add(*threadgroup_sizes, size);
    print("Threadgroup size for %: %, %, %\n",
        size.entry_name, size.x, size.y, size.z);
}

find_threadgroup_size :: (entry_name: string) -> *Threadgroup_Size {
    for *threadgroup_sizes if it.entry_name == entry_name return it;
    return null;
}

in_shader_file :: (node: *Code_Node) -> bool {
    if !node.enclosing_load return false;
    found, _ := contains(node.enclosing_load.fully_pathed_filename, shader_filename);
    return found;
}

// Builtins are #intrinsic declarations in the Shader module
// (Jacky, 2026-12-23). Recognition is the INTRINSIC flag on
// the chosen overload's header, period (Jacky, 2026-12-24:
// the function name matters, the foreign name is just a hack
// to get the declaration past Jai). Dispatch is by function
// name. A user helper named like a builtin (sample, mod, ...)
// has no INTRINSIC flag and must not be lowered as the builtin.
call_is_builtin :: (call: *Code_Procedure_Call) -> bool {
    if !call.procedure_expression ||
       call.procedure_expression.kind != .IDENT return false;
    decl := (cast(*Code_Ident) call.procedure_expression).resolved_declaration;
    // With overloads, resolved_declaration is not the chosen one;
    // overloads[0] is.
    if call.overloads && call.overloads.count > 0
        decl = call.overloads.*[0];
    if !decl || !decl.expression ||
       decl.expression.kind != .PROCEDURE_HEADER return false;
    header := cast(*Code_Procedure_Header) decl.expression;
    if header.procedure_flags & .INTRINSIC return true;
    return false;
}

collect_procedure :: (header: *Code_Procedure_Header) {
    for header.notes {
        if it.text == "vertex" || it.text == "fragment" || it.text == "compute" {
            for entries if it.header == header return;
            array_add(*entries, .{header = header, stage = it.text});
            return;
        }
    }
    // Helper: defined in the shader file, not a builtin intrinsic.
    if header.procedure_flags & .INTRINSIC return;
    if !in_shader_file(cast(*Code_Node) header) return;
    for helpers if it.header == header return;
    array_add(*helpers, .{header = header});
}

find_helper :: (name: string) -> *Entry {
    for *helpers if it.header.name == name return it;
    return null;
}

has_threadgroup_need :: (helper: *Entry, decl: *Code_Declaration) -> bool {
    for helper.needs_threadgroup if it == decl return true;
    return false;
}

// Returns true if this added a new need.
add_threadgroup_need :: (helper: *Entry, decl: *Code_Declaration) -> bool {
    if has_threadgroup_need(helper, decl) return false;
    array_add(*helper.needs_threadgroup, decl);
    return true;
}

// Structured needs scan for `using`: walks a helper body with
// the scope stack, so a bare field provided by a local `using`
// of a parameter does not look like the same member provided
// by a file-scope `using` of @root (the member declaration is
// identical; only the scope tells them apart). The flat scan
// in analyze_helpers still covers calls and direct @root /
// @threadgroup idents; this scan adds needs reached through
// `using` scopes. Registration here is scan-mode: no base
// capture, no errors (emission reports those once).
scan_using_needs :: (node: *Code_Node, helper: *Entry) {
    if !node return;
    if node.kind == {
      case .BLOCK;
        push_scope_depth();
        for (cast(*Code_Block) node).statements
            scan_using_needs(it, helper);
        pop_scope_depth();
      case .USING;
        using_node := cast(*Code_Using) node;
        expr := using_node.expression;
        if expr && expr.kind == .DECLARATION {
            decl := cast(*Code_Declaration) expr;
            if decl.expression
                scan_using_needs(decl.expression, helper);
        } else if expr {
            scan_using_needs(expr, helper);
        }
        register_using(using_node, true);
      case .IDENT;
        ident := cast(*Code_Ident) node;
        if root_decl && ident.resolved_declaration == root_decl
            helper.needs_root = true;
        for threadgroup_decls
            if ident.resolved_declaration == it
                add_threadgroup_need(helper, it);
        scope := find_using_scope(ident);
        if scope {
            if scope.needs_root helper.needs_root = true;
            for scope.needs_threadgroup
                add_threadgroup_need(helper, it);
        }
      case .DECLARATION;
        decl := cast(*Code_Declaration) node;
        if decl.expression scan_using_needs(decl.expression, helper);
      case .RETURN;
        for (cast(*Code_Return) node).arguments_sorted
            scan_using_needs(it, helper);
      case .IF;
        if_node := cast(*Code_If) node;
        scan_using_needs(if_node.condition, helper);
        if if_node.then_block
            scan_using_needs(cast(*Code_Node) if_node.then_block,
                             helper);
        if if_node.else_block
            scan_using_needs(cast(*Code_Node) if_node.else_block,
                             helper);
      case .CASE;
        case_node := cast(*Code_Case) node;
        scan_using_needs(case_node.condition, helper);
        if case_node.then_block
            scan_using_needs(cast(*Code_Node) case_node.then_block,
                             helper);
      case .WHILE;
        while_node := cast(*Code_While) node;
        scan_using_needs(while_node.condition, helper);
        if while_node.block
            scan_using_needs(cast(*Code_Node) while_node.block,
                             helper);
      case .FOR;
        for_node := cast(*Code_For) node;
        scan_using_needs(for_node.iteration_expression, helper);
        scan_using_needs(for_node.iteration_expression_right, helper);
        if for_node.block
            scan_using_needs(cast(*Code_Node) for_node.block, helper);
      case .BINARY_OPERATOR;
        op := cast(*Code_Binary_Operator) node;
        scan_using_needs(op.left, helper);
        scan_using_needs(op.right, helper);
      case .UNARY_OPERATOR;
        scan_using_needs(
            (cast(*Code_Unary_Operator) node).subexpression, helper);
      case .CAST;
        scan_using_needs((cast(*Code_Cast) node).expression, helper);
      case .PROCEDURE_CALL;
        call := cast(*Code_Procedure_Call) node;
        scan_using_needs(call.procedure_expression, helper);
        for call.arguments_sorted scan_using_needs(it, helper);
      case .LITERAL;
        lit := cast(*Code_Literal) node;
        if lit.value_type == .STRUCT && lit.struct_literal_info {
            for lit.struct_literal_info.arguments
                scan_using_needs(it, helper);
        }
        if lit.value_type == .ARRAY && lit.array_literal_info {
            for lit.array_literal_info.array_members
                scan_using_needs(it, helper);
        }
    }
}

// A helper needs an implicit input if its body mentions @root or a
// @threadgroup global, calls a stage-input builtin, or calls a
// helper that needs one. Iterate to a fixpoint so the need
// propagates up call chains.
analyze_helpers :: () {
    changed := true;
    while changed {
        changed = false;
        for *helpers {
            helper := it;
            // Scan this helper's flattened subexpressions.
            for sub: it.subs {
                if sub.kind == .IDENT {
                    ident := cast(*Code_Ident) sub;
                    if root_decl && !it.needs_root &&
                       ident.resolved_declaration == root_decl {
                        it.needs_root = true;
                        changed = true;
                    }
                    for threadgroup_decls {
                        if ident.resolved_declaration == it {
                            if add_threadgroup_need(helper, it)
                                changed = true;
                        }
                    }
                }
                if sub.kind == .PROCEDURE_CALL {
                    call := cast(*Code_Procedure_Call) sub;
                    if !call.procedure_expression ||
                       call.procedure_expression.kind != .IDENT continue;
                    callee := (cast(*Code_Ident) call.procedure_expression).name;
                    if call_is_builtin(call) && find_stage_input(callee) &&
                       call.arguments_sorted.count == 0 {
                        if add_stage_need(helper, callee) changed = true;
                    }
                    if call_is_builtin(call) && callee == "gpu_texture" && !it.needs_texture_heap {
                        it.needs_texture_heap = true;
                        changed = true;
                    }
                    if call_is_builtin(call) && callee == "gpu_sampler" && !it.needs_sampler_heap {
                        it.needs_sampler_heap = true;
                        changed = true;
                    }
                    callee_helper := find_helper(callee);
                    if callee_helper {
                        if callee_helper.needs_root && !it.needs_root {
                            it.needs_root = true;
                            changed = true;
                        }
                        for callee_helper.needs_stage_inputs {
                            if add_stage_need(helper, it) changed = true;
                        }
                        for callee_helper.needs_threadgroup {
                            if add_threadgroup_need(helper, it)
                                changed = true;
                        }
                        if callee_helper.needs_texture_heap &&
                           !it.needs_texture_heap {
                            it.needs_texture_heap = true;
                            changed = true;
                        }
                        if callee_helper.needs_sampler_heap &&
                           !it.needs_sampler_heap {
                            it.needs_sampler_heap = true;
                            changed = true;
                        }
                    }
                }
            }
            // Needs reached through `using` scopes, with the
            // scope stack reset to file scopes for this helper.
            if it.body && it.body.block {
                before_root := it.needs_root;
                before_threadgroup := it.needs_threadgroup.count;
                using_scopes.count = file_scope_count;
                scope_depth = 0;
                push_scope_depth();
                register_parameter_usings(it.header, true);
                for it.body.block.statements
                    scan_using_needs(it, helper);
                pop_scope_depth();
                using_scopes.count = file_scope_count;
                scope_depth = 0;
                if it.needs_root != before_root ||
                   it.needs_threadgroup.count != before_threadgroup
                    changed = true;
            }
        }
    }
}

// Stage inputs an entry must receive: ones it calls directly,
// plus ones its helpers need (threaded through the entry).
entry_stage_inputs :: (entry: *Entry) -> [..] string {
    result: [..] string;
    for sub: entry.subs {
        if sub.kind != .PROCEDURE_CALL continue;
        call := cast(*Code_Procedure_Call) sub;
        if !call.procedure_expression ||
           call.procedure_expression.kind != .IDENT continue;
        callee := (cast(*Code_Ident) call.procedure_expression).name;
        if call_is_builtin(call) && find_stage_input(callee) && call.arguments_sorted.count == 0 {
            found := false;
            for result if it == callee found = true;
            if !found array_add(*result, callee);
        }
        callee_helper := find_helper(callee);
        if callee_helper {
            for need: callee_helper.needs_stage_inputs {
                found := false;
                for result if it == need found = true;
                if !found array_add(*result, need);
            }
        }
    }
    // Emit in table order, not discovery order, so signatures are
    // stable regardless of where the first use appears.
    ordered: [..] string;
    for input: stage_inputs {
        for result if it == input.name
            array_add(*ordered, it);
    }
    return ordered;
}

// Descriptor heaps an entry must receive: gpu_texture/gpu_sampler
// called directly, plus heaps its helpers need. Sets the entry's
// needs_*_heap flags; call before emitting signatures/preamble.
compute_entry_heap_needs :: () {
    for *entries {
        entry := it;
        for sub: entry.subs {
            if sub.kind != .PROCEDURE_CALL continue;
            call := cast(*Code_Procedure_Call) sub;
            if !call.procedure_expression ||
               call.procedure_expression.kind != .IDENT continue;
            callee := (cast(*Code_Ident) call.procedure_expression).name;
            if call_is_builtin(call) && callee == "gpu_texture" entry.needs_texture_heap = true;
            if call_is_builtin(call) && callee == "gpu_sampler" entry.needs_sampler_heap = true;
            callee_helper := find_helper(callee);
            if callee_helper {
                if callee_helper.needs_texture_heap
                    entry.needs_texture_heap = true;
                if callee_helper.needs_sampler_heap
                    entry.needs_sampler_heap = true;
            }
        }
    }
}

is_msl_reserved :: (name: string) -> bool {
    // MSL reserved keywords that are legal Jai identifiers.
    return name == "vertex" || name == "fragment" || name == "kernel" ||
           name == "device" || name == "constant" || name == "threadgroup" ||
           name == "thread" || name == "sampler" || name == "texture";
}

has_note :: (notes: [] *Code_Note, text: string) -> bool {
    for notes if it.text == text return true;
    return false;
}

// Thread_Pointer(T) / Threadgroup_Pointer(T) are address-space
// wrappers; in MSL they are plain pointers in that space.
wrapper_space :: (type: *Type_Info) -> string {
    if !type || type.type != .STRUCT return "";
    name := (cast(*Type_Info_Struct) type).name;
    if name == "Thread_Pointer" return "thread";
    if name == "Threadgroup_Pointer" return "threadgroup";
    return "";
}

// Matrices in storage (struct fields, arrays in structs,
// pointees) use packed-row storage matching Jai layout; a
// matrix value in a local or parameter is the MSL matrix type.
// packed_matrix_name is the storage type, "" for non-matrices.
packed_matrix_name :: (type: *Type_Info) -> string {
    if !type || type.type != .STRUCT return "";
    name := (cast(*Type_Info_Struct) type).name;
    if name == "Matrix4"   return "Matrix4_Packed";
    if name == "Matrix3"   return "Matrix3_Packed";
    if name == "Matrix2"   return "Matrix2_Packed";
    if name == "Matrix4x3" return "Matrix4x3_Packed";
    return "";
}

// Same for 3-component vectors: MSL float3/int3/uint3/half3
// stride is 16/16/16/8, Jai's is 12/12/12/6, so a pointee or
// array element in the plain type reads the wrong element
// past index 0. Struct fields already pack (emit_structs);
// this covers pointees, wrapper elements, and local and
// threadgroup array elements. A vector value in a local or
// parameter stays the plain MSL type; packed converts to it
// implicitly on load, and back on store.
packed_vec3_name :: (type: *Type_Info) -> string {
    if !type || type.type != .STRUCT return "";
    name := (cast(*Type_Info_Struct) type).name;
    if name == "Vector3"   return "packed_float3";
    if name == "s32x3"     return "packed_int3";
    if name == "u32x3"     return "packed_uint3";
    if name == "float16x3" return "packed_half3";
    return "";
}

wrapper_element_type :: (type: *Type_Info) -> *Type_Info {
    info := cast(*Type_Info_Struct) type;
    if info.members.count == 0 return null;
    data_type := info.members[0].type; // data: *Data_Type
    if data_type && data_type.type == .POINTER
        return (cast(*Type_Info_Pointer) data_type).pointer_to;
    return data_type;
}

// Texture_2D(READ_WRITE) carries the access mode as a polymorphic
// parameter; read it back from the specified parameters' constant
// storage (probe-verified: one byte, 0 or 1).
texture_is_read_write :: (type: *Type_Info) -> bool {
    if !type || type.type != .STRUCT return false;
    info := cast(*Type_Info_Struct) type;
    if info.name != "Texture_2D" return false;
    for info.specified_parameters {
        if it.name == "READ_WRITE" && it.offset_into_constant_storage >= 0
            return info.constant_storage[it.offset_into_constant_storage] != 0;
    }
    return false;
}

msl_type :: (type: *Type_Info) -> string {
    if !type return "void";
    if type.type == {
      case .FLOAT;   return "float";
      case .INTEGER;
        info := cast(*Type_Info_Integer) type;
        if info.runtime_size == 8 {
            if info.signed return "long";
            return "ulong";
        }
        if info.runtime_size == 2 {
            if info.signed return "short";
            return "ushort";
        }
        if info.runtime_size == 1 {
            if info.signed return "char";
            return "uchar";
        }
        if info.signed return "int";
        return "uint";
      case .BOOL;    return "bool";
      case .ENUM;
        // Enums emit as MSL enum class (Jacky, 2026-12-22);
        // definitions from emit_enums, values as Name::MEMBER.
        info := cast(*Type_Info_Enum) type;
        return info.name;
      case .VARIANT;
        // float16 is distinct u16 in Common, so it never reaches
        // the STRUCT name cases below.
        info := cast(*Type_Info_Variant) type;
        if info.name == "float16" return "half";
        return msl_type(info.variant_of);
      case .STRUCT;
        info := cast(*Type_Info_Struct) type;
        space := wrapper_space(type);
        if space.count {
            elem := wrapper_element_type(type);
            packed := packed_matrix_name(elem);
            if !packed.count packed = packed_vec3_name(elem);
            if packed.count return tprint("% %*", space, packed);
            return tprint("% %*", space, msl_type(elem));
        }
        if info.name == "Texture_2D" && texture_is_read_write(type)
            return "texture2d<float, access::read_write>";
        if info.name == {
          case "Vector2"; return "float2";
          case "Vector3"; return "float3";
          case "Vector4"; return "float4";
          case "u32x2"; return "uint2";
          case "u32x3"; return "uint3";
          case "u32x4"; return "uint4";
          case "s32x2"; return "int2";
          case "s32x3"; return "int3";
          case "s32x4"; return "int4";
          case "Texture_2D";   return "texture2d<float>";
          case "Texture_Cube"; return "texturecube<float>";
          case "Sampler";      return "sampler";
          case "Quaternion";   return "float4";
          case "bool2";        return "bool2";
          case "bool3";        return "bool3";
          case "bool4";        return "bool4";
          case "Matrix2";      return "float2x2";
          case "Matrix3";      return "float3x3";
          case "Matrix4";      return "float4x4";
          case "Matrix4x3";    return "float4x3";
          case "float16";      return "half";
          case "float16x2";    return "half2";
          case "float16x3";    return "half3";
          case "float16x4";    return "half4";
        }
        return info.name;
      case .ARRAY;
        info := cast(*Type_Info_Array) type;
        return msl_type(info.element_type);
      case .POINTER;
        info := cast(*Type_Info_Pointer) type;
        packed := packed_matrix_name(info.pointer_to);
        if !packed.count packed = packed_vec3_name(info.pointer_to);
        if packed.count return tprint("device %*", packed);
        return tprint("device %*", msl_type(info.pointer_to));
    }
    return "void";
}

is_shader_struct :: (code_struct: *Code_Struct) -> bool {
    // Math/Common/Shader structs are never in the shader file;
    // only user structs are emitted.
    if !code_struct.defined_type return false;
    return in_shader_file(cast(*Code_Node) code_struct);
}

// Which preamble helpers this shader uses: packed matrix storage
// + load for Matrix3/4 fields, glsl_mod overloads, simd ballot.
compute_preamble_needs :: () {
    note_type :: (field_type: *Type_Info) {
        // Storage can hide behind array and pointer layers:
        // bones: [4] Matrix4, transforms: *Matrix4.
        while field_type {
            if field_type.type == .ARRAY {
                field_type = (cast(*Type_Info_Array) field_type).element_type;
            } else if field_type.type == .POINTER {
                field_type = (cast(*Type_Info_Pointer) field_type).pointer_to;
            } else break;
        }
        if field_type && field_type.type == .STRUCT {
            name := (cast(*Type_Info_Struct) field_type).name;
            if name == "Matrix4" preamble_matrix4 = true;
            if name == "Matrix3" preamble_matrix3 = true;
            if name == "Matrix2" preamble_matrix2 = true;
            if name == "Matrix4x3" preamble_matrix4x3 = true;
        }
    }
    for structs if is_shader_struct(it) && it.block {
        for it.block.members {
            if it.kind != .DECLARATION continue;
            note_type((cast(*Code_Declaration) it).type);
        }
    }
    for entries {
        for it.header.arguments note_type(it.type);
        for it.header.returns note_type(it.type);
    }
    for helpers {
        for it.header.arguments note_type(it.type);
        for it.header.returns note_type(it.type);
    }
    for threadgroup_decls note_type(it.type);
    scan :: (subs: [] *Code_Node) {
        for sub: subs {
            if sub.kind != .PROCEDURE_CALL continue;
            call := cast(*Code_Procedure_Call) sub;
            if !call_is_builtin(call) continue;
            callee := (cast(*Code_Ident) call.procedure_expression).name;
            if callee == "simd_ballot" preamble_simd_ballot = true;
            if callee == "mod" && call.arguments_sorted.count > 0 {
                arg_type := msl_type(call.arguments_sorted[0].type);
                if arg_type == "float"  preamble_mod[0] = true;
                if arg_type == "float2" preamble_mod[1] = true;
                if arg_type == "float3" preamble_mod[2] = true;
                if arg_type == "float4" preamble_mod[3] = true;
            }
        }
    }
    for entries scan(it.subs);
    for helpers scan(it.subs);
}

// Enums defined in the shader file emit as MSL enum class, with
// bitwise operators generated for every enum (Jai allows | & ^ ~
// on plain enums too, enum class has none; Jacky, 2026-12-22).
emit_enums :: (builder: *String_Builder) {
    emitted := 0;
    for enums {
        if !it.external_type continue;
        if !in_shader_file(cast(*Code_Node) it) continue;
        info := it.external_type;
        append(builder, tprint("enum class % : % { ", info.name,
                               msl_type(info.internal_type)));
        for name, name_index: info.names {
            if name_index > 0 append(builder, ", ");
            append(builder, tprint("% = %", name, info.values[name_index]));
        }
        append(builder, " };\n");
        emitted += 1;
        {
            u := msl_type(info.internal_type);
            append(builder, tprint(
                "% operator|(% a, % b) { return %(%(a) | %(b)); }\n% operator&(% a, % b) { return %(%(a) & %(b)); }\n% operator^(% a, % b) { return %(%(a) ^ %(b)); }\n% operator~(% a) { return %(~%(a)); }\n",
                info.name, info.name, info.name, info.name, u, u,
                info.name, info.name, info.name, info.name, u, u,
                info.name, info.name, info.name, info.name, u, u,
                info.name, info.name, info.name, u));
        }
    }
    if emitted append(builder, "\n");
}

// IO structs (vertex return / fragment input, or carrying
// @position) use register types; every other shader struct is
// a buffer struct with packed scalar layout.
is_io_struct_name :: (name: string) -> bool {
    for structs {
        if !it.defined_type || it.defined_type.name != name continue;
        if it.block for it.block.members {
            if it.kind == .DECLARATION &&
               has_note((cast(*Code_Declaration) it).notes, "position")
                return true;
        }
    }
    for entry: entries {
        if entry.stage == "vertex" {
            for ret: entry.header.returns
                if ret.type && ret.type.type == .STRUCT &&
                   (cast(*Type_Info_Struct) ret.type).name == name
                    return true;
        }
        if entry.stage == "fragment" {
            for arg: entry.header.arguments
                if arg.type && arg.type.type == .STRUCT &&
                   (cast(*Type_Info_Struct) arg.type).name == name
                    return true;
        }
    }
    return false;
}

emit_structs :: (builder: *String_Builder) {
    compute_preamble_needs();
    emit_enums(builder);
    for structs if is_shader_struct(it)
        append(builder, tprint("struct %;\n", it.defined_type.name));
    append(builder, "\n");
    // Math Matrix4/3 are row-major; packed rows match Jai layout.
    // Loaded into MSL column-major matrices by transposing on use.
    if preamble_matrix4
        append(builder, "struct Matrix4_Packed { packed_float4 r0; packed_float4 r1; packed_float4 r2; packed_float4 r3; };\n");
    if preamble_matrix3
        append(builder, "struct Matrix3_Packed { packed_float3 r0; packed_float3 r1; packed_float3 r2; };\n");
    if preamble_matrix2
        append(builder, "struct Matrix2_Packed { packed_float2 r0; packed_float2 r1; };\n");
    if preamble_matrix4x3
        append(builder, "struct Matrix4x3_Packed { packed_float4 r0; packed_float4 r1; packed_float4 r2; };\n");
    // Load/store overloads per address space: the same packed
    // field can sit in constant (@root), device (pointee),
    // thread (local struct) or threadgroup storage.
    if preamble_matrix4 {
        for space: string.["constant", "device", "thread", "threadgroup"]
            append(builder, tprint("float4x4 load_matrix4(% Matrix4_Packed* m) { return float4x4(float4(m->r0.x, m->r1.x, m->r2.x, m->r3.x), float4(m->r0.y, m->r1.y, m->r2.y, m->r3.y), float4(m->r0.z, m->r1.z, m->r2.z, m->r3.z), float4(m->r0.w, m->r1.w, m->r2.w, m->r3.w)); }\n", space));
        for space: string.["device", "thread", "threadgroup"]
            append(builder, tprint("void store_matrix4(% Matrix4_Packed* m, float4x4 v) { m->r0 = packed_float4(v[0][0], v[1][0], v[2][0], v[3][0]); m->r1 = packed_float4(v[0][1], v[1][1], v[2][1], v[3][1]); m->r2 = packed_float4(v[0][2], v[1][2], v[2][2], v[3][2]); m->r3 = packed_float4(v[0][3], v[1][3], v[2][3], v[3][3]); }\n", space));
    }
    if preamble_mod[0]
        append(builder, "float glsl_mod(float x, float y) { return x - y * floor(x / y); }\n");
    if preamble_mod[1]
        append(builder, "float2 glsl_mod(float2 x, float2 y) { return x - y * floor(x / y); }\n");
    if preamble_mod[2]
        append(builder, "float3 glsl_mod(float3 x, float3 y) { return x - y * floor(x / y); }\n");
    if preamble_mod[3]
        append(builder, "float4 glsl_mod(float4 x, float4 y) { return x - y * floor(x / y); }\n");
    if preamble_simd_ballot
        append(builder, "uint4 simd_ballot_u32x4(bool cond) { ulong v = (ulong)simd_ballot(cond); return uint4(uint(v), uint(v >> 32), 0, 0); }\n");
    if preamble_matrix2 {
        for space: string.["constant", "device", "thread", "threadgroup"]
            append(builder, tprint("float2x2 load_matrix2(% Matrix2_Packed* m) { return float2x2(float2(m->r0.x, m->r1.x), float2(m->r0.y, m->r1.y)); }\n", space));
        for space: string.["device", "thread", "threadgroup"]
            append(builder, tprint("void store_matrix2(% Matrix2_Packed* m, float2x2 v) { m->r0 = packed_float2(v[0][0], v[1][0]); m->r1 = packed_float2(v[0][1], v[1][1]); }\n", space));
    }
    if preamble_matrix4x3 {
        for space: string.["constant", "device", "thread", "threadgroup"]
            append(builder, tprint("float4x3 load_matrix4x3(% Matrix4x3_Packed* m) { return float4x3(float3(m->r0.x, m->r1.x, m->r2.x), float3(m->r0.y, m->r1.y, m->r2.y), float3(m->r0.z, m->r1.z, m->r2.z), float3(m->r0.w, m->r1.w, m->r2.w)); }\n", space));
        for space: string.["device", "thread", "threadgroup"]
            append(builder, tprint("void store_matrix4x3(% Matrix4x3_Packed* m, float4x3 v) { m->r0 = packed_float4(v[0][0], v[1][0], v[2][0], v[3][0]); m->r1 = packed_float4(v[0][1], v[1][1], v[2][1], v[3][1]); m->r2 = packed_float4(v[0][2], v[1][2], v[2][2], v[3][2]); }\n", space));
    }
    if preamble_matrix3 {
        for space: string.["constant", "device", "thread", "threadgroup"]
            append(builder, tprint("float3x3 load_matrix3(% Matrix3_Packed* m) { return float3x3(float3(m->r0.x, m->r1.x, m->r2.x), float3(m->r0.y, m->r1.y, m->r2.y), float3(m->r0.z, m->r1.z, m->r2.z)); }\n", space));
        for space: string.["device", "thread", "threadgroup"]
            append(builder, tprint("void store_matrix3(% Matrix3_Packed* m, float3x3 v) { m->r0 = packed_float3(v[0][0], v[1][0], v[2][0]); m->r1 = packed_float3(v[0][1], v[1][1], v[2][1]); m->r2 = packed_float3(v[0][2], v[1][2], v[2][2]); }\n", space));
    }
    // Descriptor heaps (NoGraphicsAPI): texture view IDs in the
    // pool are consecutive, so [[buffer(1)]] holds only the base
    // ID and gpu_texture adds the index; sampler IDs are not
    // consecutive, so [[buffer(2)]] is a real ID array. The
    // wrapper structs reinterpret the 8-byte ID as the resource.
    uses_texture_heap := false;
    uses_sampler_heap := false;
    for entries {
        if it.needs_texture_heap uses_texture_heap = true;
        if it.needs_sampler_heap uses_sampler_heap = true;
    }
    if uses_texture_heap {
        append(builder, "struct GPUTexture { texture2d<float> value; };\n");
        append(builder, "texture2d<float> gpu_texture_at(constant ulong* heap, uint index) { GPUTexture t; *(thread ulong*)&t = heap[0] + index; return t.value; }\n");
        uses_rw_texture := false;
        for entries {
            for sub: it.subs {
                if sub.kind != .PROCEDURE_CALL continue;
                call := cast(*Code_Procedure_Call) sub;
                if call.procedure_expression &&
                   call.procedure_expression.kind == .IDENT &&
                   (cast(*Code_Ident) call.procedure_expression).name == "gpu_texture" &&
                   call_is_builtin(call) && texture_is_read_write(call.type)
                    uses_rw_texture = true;
            }
        }
        if uses_rw_texture {
            append(builder, "struct GPURWTexture { texture2d<float, access::read_write> value; };\n");
            append(builder, "texture2d<float, access::read_write> gpu_rw_texture_at(constant ulong* heap, uint index) { GPURWTexture t; *(thread ulong*)&t = heap[0] + index; return t.value; }\n");
        }
    }
    if uses_sampler_heap {
        append(builder, "struct GPUSampler { sampler value; };\n");
        append(builder, "sampler gpu_sampler_at(constant GPUSampler* heap, uint index) { return heap[index].value; }\n");
    }
    if preamble_matrix4 || preamble_matrix3 || preamble_matrix2 ||
       preamble_matrix4x3 || preamble_simd_ballot ||
       preamble_mod[0] || preamble_mod[1] || preamble_mod[2] ||
       preamble_mod[3] || uses_texture_heap || uses_sampler_heap
        append(builder, "\n");
    for structs {
        if !it.defined_type continue;
        name := it.defined_type.name;
        if !in_shader_file(cast(*Code_Node) it) continue;
        is_io := is_io_struct_name(name);
        append(builder, tprint("struct % {\n", name));
        if it.block {
            locn := 0;
            for it.block.members {
                if it.kind != .DECLARATION continue;
                decl := cast(*Code_Declaration) it;
                field_type := msl_type(decl.type);
                if !is_io {
                    // Vector fields are packed so a field after a
                    // scalar keeps its Jai offset (MSL float4/int4/
                    // etc. would otherwise align up to 16, float2
                    // to 8). Texture/sampler fields cannot pack,
                    // but their u64 handle aligns to 8 on both sides.
                    if field_type == "float2" field_type = "packed_float2";
                    if field_type == "float3" field_type = "packed_float3";
                    if field_type == "float4" field_type = "packed_float4";
                    if field_type == "int2"   field_type = "packed_int2";
                    if field_type == "int3"   field_type = "packed_int3";
                    if field_type == "int4"   field_type = "packed_int4";
                    if field_type == "uint2"  field_type = "packed_uint2";
                    if field_type == "uint3"  field_type = "packed_uint3";
                    if field_type == "uint4"  field_type = "packed_uint4";
                    if field_type == "half2"  field_type = "packed_half2";
                    if field_type == "half3"  field_type = "packed_half3";
                    if field_type == "half4"  field_type = "packed_half4";
                    if field_type == "float4x4" field_type = "Matrix4_Packed";
                    if field_type == "float3x3" field_type = "Matrix3_Packed";
                    if field_type == "float2x2" field_type = "Matrix2_Packed";
                    if field_type == "float4x3" field_type = "Matrix4x3_Packed";
                }
                append(builder, tprint("    % %", field_type, decl.name));
                if decl.type && decl.type.type == .ARRAY {
                    info := cast(*Type_Info_Array) decl.type;
                    append(builder, tprint("[%]", info.array_count));
                }
                if has_note(decl.notes, "position") {
                    append(builder, " [[position]]");
                } else if is_io {
                    append(builder, tprint(" [[user(locn%)]]", locn));
                    locn += 1;
                    if has_note(decl.notes, "flat") append(builder, " [[flat]]");
                }
                append(builder, ";\n");
            }
        }
        append(builder, "};\n\n");
    }
}

// MSL operator precedence, not Jai's: the AST already encodes
// Jai's grouping (where & | ^ << >> <<< >>> are one level,
// tighter than * / %, then + -, comparisons, &&, ||), and
// emission only has to parenthesize so MSL re-parses to the
// same tree. Do not "fix" this table to match Jai.
operator_precedence :: (op: Operator_Type) -> s32 {
    c := cast(s32) op;
    if c == 61 || (c >= 145 && c <= 158) return 1; // = += -= *= /= %= <<= >>= &= |= ^=
    if c == 134 return 3; // ||
    if c == 133 return 4; // &&
    if c == 124 return 5; // |
    if c == 94  return 6; // ^
    if c == 38  return 7; // &
    if c == 131 || c == 132 return 8; // == !=
    if c == 60 || c == 62 || c == 135 || c == 136 return 9; // < > <= >=
    if c == 137 || c == 138 return 10; // << >>
    if c == 43 || c == 45 return 11; // + -
    if c == 42 || c == 47 || c == 37 return 12; // * / %
    return 5;
}

operator_string :: (op: Operator_Type) -> string {
    c := cast(s32) op;
    if c == {
      case 131; return "==";
      case 132; return "!=";
      case 133; return "&&";
      case 134; return "||";
      case 135; return "<=";
      case 136; return ">=";
      case 137; return "<<";
      case 138; return ">>";
      case 139; return "<<<";
      case 140; return ">>>";
      case 145; return "+=";
      case 146; return "-=";
      case 147; return "*=";
      case 148; return "/=";
      case 149; return "%=";
      case 150; return "<<=";
      case 151; return ">>=";
      case 152; return "<<<=";
      case 153; return ">>>=";
      case 154; return "&=";
      case 155; return "|=";
      case 156; return "^=";
      case 157; return "&&=";
      case 158; return "||=";
    }
    ch := cast(u8) op;
    return tprint("%", cast(string) .{1, *ch});
}

// Plain call: user helper (threading implicit inputs it reaches)
// or a builtin whose MSL name matches the module name.
emit_plain_call :: (builder: *String_Builder, call: *Code_Procedure_Call, callee: string) {
    append(builder, callee);
    append(builder, "(");
    for call.arguments_sorted {
        if it_index > 0 append(builder, ", ");
        emit_expr(builder, it);
    }
    // Thread implicit inputs the helper reaches (@root, stage
    // inputs) through as extra arguments, in signature order.
    helper := find_helper(callee);
    if helper {
        arg_count := call.arguments_sorted.count;
        if helper.needs_root {
            if !current_has_root
                report_error(tprint("helper '%' needs @root but caller has none", callee));
            if arg_count > 0 append(builder, ", ");
            append(builder, root_decl.name);
            arg_count += 1;
        }
        for need: helper.needs_stage_inputs {
            available := false;
            for current_stage_inputs if it == need available = true;
            if !available
                report_error(tprint("helper '%' needs %() but caller is % stage",
                      callee, need, current_stage));
            if arg_count > 0 append(builder, ", ");
            append(builder, need);
            arg_count += 1;
        }
        for decl: helper.needs_threadgroup {
            available := false;
            for current_threadgroup if it == decl available = true;
            if !available
                report_error(tprint("helper '%' needs @threadgroup '%' but caller is % stage",
                      callee, decl.name, current_stage));
            if arg_count > 0 append(builder, ", ");
            append(builder, decl.name);
            arg_count += 1;
        }
        if helper.needs_texture_heap {
            if !current_texture_heap
                report_error(tprint("helper '%' needs gpu_texture heap but caller has none", callee));
            if arg_count > 0 append(builder, ", ");
            append(builder, "gpu_texture_heap");
            arg_count += 1;
        }
        if helper.needs_sampler_heap {
            if !current_sampler_heap
                report_error(tprint("helper '%' needs gpu_sampler heap but caller has none", callee));
            if arg_count > 0 append(builder, ", ");
            append(builder, "gpu_sampler_heap");
            arg_count += 1;
        }
    }
    append(builder, ")");
}

packed_load_name :: (type: *Type_Info) -> string {
    if !type || type.type != .STRUCT return "";
    name := (cast(*Type_Info_Struct) type).name;
    if name == "Matrix4"   return "load_matrix4";
    if name == "Matrix3"   return "load_matrix3";
    if name == "Matrix2"   return "load_matrix2";
    if name == "Matrix4x3" return "load_matrix4x3";
    return "";
}

packed_store_name :: (type: *Type_Info) -> string {
    load := packed_load_name(type);
    if !load.count return "";
    return tprint("store_%", slice(load, 5, load.count));
}

// Can we take this expression's address in MSL? A struct value
// returned by a call cannot, so its matrix fields stay raw.
expr_is_lvalue :: (node: *Code_Node) -> bool {
    if node.kind == .IDENT return true;
    if node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        if op.operator_type == cast(Operator_Type) 46 ||
           op.operator_type == cast(Operator_Type) 500
            return expr_is_lvalue(op.left);
    }
    if node.kind == .UNARY_OPERATOR {
        code := cast(s32) (cast(*Code_Unary_Operator) node).operator_type;
        if code == 168 || code == 169 return true; // .*
    }
    if node.kind == .CAST &&
       (cast(*Code_Cast) node).cast_flags & .IS_POINTER_DEREFERENCE
        return true;
    return false;
}

// Does indexing this expression reach packed storage? A local
// array variable is unpacked MSL values; an array field in a
// struct, a pointee array and a @threadgroup array are packed.
index_base_is_packed :: (node: *Code_Node) -> bool {
    if node.type && node.type.type == .POINTER return true;
    if wrapper_space(node.type).count return true;
    if node.kind == .IDENT {
        ident := cast(*Code_Ident) node;
        // A bare array field through `using` on packed storage
        // is packed, like args.bones.
        scope := find_using_scope(ident);
        if scope && scope.packed_fields return true;
        for threadgroup_decls if it.name == ident.name return true;
        return false;
    }
    if node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        if op.operator_type == cast(Operator_Type) 46 {
            // Member of a buffer struct: packed. Member of an
            // IO struct or a wrapper's data: not storage.
            if op.left.type && op.left.type.type == .STRUCT &&
               !wrapper_space(op.left.type).count &&
               !is_io_struct_name((cast(*Type_Info_Struct) op.left.type).name)
                return true;
            return index_base_is_packed(op.left);
        }
        if op.operator_type == cast(Operator_Type) 500
            return index_base_is_packed(op.left);
    }
    return false;
}

// Write through the @root struct itself (constant), as opposed
// to through a pointer field inside it (device, allowed):
// args.light.transform = m is the former, args.out[i] = v and
// args.transforms[i] = m are the latter.
expr_writes_through_root :: (node: *Code_Node) -> bool {
    // Bare field through `using`: assigning the field itself
    // writes the base storage, so it writes the constant root
    // exactly when the base sits inside it (color = x, and
    // vertices = p too: the pointer field itself is constant).
    if node.kind == .IDENT {
        scope := find_using_scope(cast(*Code_Ident) node);
        if scope return scope.in_root_constant;
        return false;
    }
    // Walk to the innermost member/index access. The first
    // step is the assignment target itself (args.color = x,
    // outer.c = x through `using`); deeper steps go through
    // intermediate fields, where a pointer field leads to
    // device memory (args.vertices[i] = v, vertices[i] = v
    // and outer.ptr.c = x are fine, args.inner.transform = m
    // is not).
    first := true;
    while node.kind == .BINARY_OPERATOR {
        op := cast(*Code_Binary_Operator) node;
        if op.operator_type != cast(Operator_Type) 46 &&
           op.operator_type != cast(Operator_Type) 500
            return false;
        if op.left.kind == .IDENT {
            ident := cast(*Code_Ident) op.left;
            scope := find_using_scope(ident);
            if scope {
                if !scope.in_root_constant return false;
                if first && op.operator_type ==
                       cast(Operator_Type) 500
                    return !(ident.type &&
                             ident.type.type == .POINTER);
                if first return true;
                return !(node.type && node.type.type == .POINTER);
            }
            if op.operator_type != cast(Operator_Type) 46
                return false;
            for root_names if it == ident.name {
                if first return true;
                return !(node.type && node.type.type == .POINTER);
            }
            return false;
        }
        first = false;
        node = op.left;
    }
    return false;
}

// &(expression) with a packed matrix access at the top emitted
// as raw storage instead of a load.
emit_address_of :: (builder: *String_Builder, node: *Code_Node) {
    append(builder, "&(");
    suppress_packed_load = true;
    emit_expr(builder, node);
    append(builder, ")");
}

// Jai <<< / >>> rotate (amount masked to the type width,
// negative amounts included); MSL has no rotate, so lower via
// shifts on the unsigned type of the same width. Both operands
// are emitted twice, like the enum compound-assign rewrite.
emit_rotate :: (builder: *String_Builder, left: *Code_Node,
                right: *Code_Node, result_type: *Type_Info,
                rotate_left: bool) {
    if !left.type || left.type.type != .INTEGER {
        report_error("rotate on non-integer type");
        append(builder, "0");
        return;
    }
    info := cast(*Type_Info_Integer) left.type;
    bits := info.runtime_size * 8;
    unsigned := "uint";
    if info.runtime_size == 1 unsigned = "uchar";
    if info.runtime_size == 2 unsigned = "ushort";
    if info.runtime_size == 8 unsigned = "ulong";
    first_op := "<<";
    second_op := ">>";
    if !rotate_left { first_op = ">>"; second_op = "<<"; }
    append(builder, tprint("%((", msl_type(result_type)));
    append(builder, tprint("%(", unsigned));
    emit_expr(builder, left);
    append(builder, tprint(") % (", first_op));
    emit_expr_prec(builder, right, 7);
    append(builder, tprint(" & %)) | (%(", bits - 1, unsigned));
    emit_expr(builder, left);
    append(builder, tprint(") % ((% - (", second_op, bits));
    emit_expr_prec(builder, right, 7);
    append(builder, tprint(" & %)) & %)))", bits - 1, bits - 1));
}

// Vector/matrix equality returns bool (Jacky, 2026-12-24:
// forget about bool4): all/any over the componentwise MSL
// comparison. MSL has no matrix ==, so matrices compare
// column by column. Operands are emitted once per column for
// matrices, like the enum compound-assign rewrite.
equality_columns :: (type: *Type_Info) -> s32 {
    if !type || type.type != .STRUCT return 0;
    name := (cast(*Type_Info_Struct) type).name;
    if name == "Vector2" || name == "Vector3" ||
       name == "Vector4" || name == "Quaternion" return -1;
    if name == "Matrix2" return 2;
    if name == "Matrix3" return 3;
    if name == "Matrix4" || name == "Matrix4x3" return 4;
    return 0;
}

emit_equality :: (builder: *String_Builder, op: *Code_Binary_Operator,
                  columns: s32) {
    equal := cast(s32) op.operator_type == 131;
    if columns < 0 {
        if equal append(builder, "all(");
        else append(builder, "any(");
        emit_expr_prec(builder, op.left, 9);
        if equal append(builder, " == ");
        else append(builder, " != ");
        emit_expr_prec(builder, op.right, 9);
        append(builder, ")");
        return;
    }
    append(builder, "(");
    for i: 0..columns - 1 {
        if i > 0 {
            if equal append(builder, " && ");
            else append(builder, " || ");
        }
        if equal append(builder, "all(");
        else append(builder, "any(");
        emit_expr_prec(builder, op.left, 14);
        append(builder, tprint("[%] ", i));
        if equal append(builder, "== ");
        else append(builder, "!= ");
        emit_expr_prec(builder, op.right, 14);
        append(builder, tprint("[%])", i));
    }
    append(builder, ")");
}

emit_expr :: (builder: *String_Builder, node: *Code_Node) {
    emit_expr_prec(builder, node, 0);
}

emit_expr_prec :: (builder: *String_Builder, node: *Code_Node, parent_prec: s32) {
    if !node { append(builder, "/*null*/"); return; }
    suppress_load := suppress_packed_load;
    suppress_packed_load = false;
    // Enum constant (.ON or Mode.ON) -> Mode::ON. A variable or
    // field of enum type falls through: its name is not a member name.
    {
        member := "";
        enum_type: *Type_Info = null;
        if node.type && node.type.type == .ENUM {
            enum_type = node.type;
            if node.kind == .IDENT {
                member = (cast(*Code_Ident) node).name;
            } else if node.kind == .BINARY_OPERATOR {
                op := cast(*Code_Binary_Operator) node;
                if op.operator_type == cast(Operator_Type) 46 &&
                   op.right.kind == .IDENT
                    member = (cast(*Code_Ident) op.right).name;
            } else if node.kind == .UNARY_OPERATOR {
                // .ON is a unary '.' operator on the member ident.
                unary := cast(*Code_Unary_Operator) node;
                if unary.subexpression.kind == .IDENT
                    member = (cast(*Code_Ident) unary.subexpression).name;
            }
        }
        if member.count && enum_type {
            info := cast(*Type_Info_Enum) enum_type;
            for info.names {
                if it == member {
                    append(builder, tprint("%::%", info.name, member));
                    return;
                }
            }
        }
    }
    if node.kind == {
      case .LITERAL;
        lit := cast(*Code_Literal) node;
        if lit.value_type == .STRUCT {
            info := lit.struct_literal_info;
            if wrapper_space(node.type).count {
                // Wrapper literal is just the pointer itself.
                if info.arguments.count emit_expr(builder, info.arguments[0]);
                return;
            }
            append(builder, tprint("%(", msl_type(node.type)));
            for info.arguments {
                if it_index > 0 append(builder, ", ");
                emit_expr(builder, it);
            }
            append(builder, ")");
        } else if lit.value_type == .POINTER {
            // null is a pointer literal (CONSTANT_VALUE, offset
            // 0); the union's _s64 is a host pointer, not the
            // value, and emitted as a garbage integer before.
            info := lit.pointer_literal_info;
            if info && cast(s32) info.pointer_literal_type == 2 &&
               info.offset_from_symbol == 0 {
                append(builder, "nullptr");
            } else {
                report_error("unsupported pointer literal in shader");
                append(builder, "nullptr");
            }
        } else if lit.value_type == .ARRAY {
            // MSL brace initializer; valid as a declaration
            // initializer (C arrays do not assign).
            append(builder, "{");
            for lit.array_literal_info.array_members {
                if it_index > 0 append(builder, ", ");
                emit_expr(builder, it);
            }
            append(builder, "}");
        } else if lit.value_type == .STRING ||
                  lit.value_type == .TYPE_INFO {
            report_error("unsupported literal in shader");
            append(builder, "0");
        } else if lit.value_flags & .FLOAT {
            // Whole floats print as integers ("1"), which MSL
            // then treats as int: 1.0 / 3.0 emitted "1 / 3" and
            // divided to zero. Keep the decimal point.
            text := tprint("%", lit._float64);
            append(builder, text);
            if !contains(text, ".") && !contains(text, "e")
                append(builder, ".0");
        } else {
            append(builder, tprint("%", lit._s64));
        }
      case .CAST;
        cast_node := cast(*Code_Cast) node;
        if cast_node.cast_flags & .IS_POINTER_DEREFERENCE {
            load_name := packed_load_name(node.type);
            if load_name.count && !suppress_load {
                append(builder, tprint("%(", load_name));
                emit_expr(builder, cast_node.expression);
                append(builder, ")");
            } else {
                paren := parent_prec > 13;
                if paren append(builder, "(");
                append(builder, "*");
                emit_expr_prec(builder, cast_node.expression, 13);
                if paren append(builder, ")");
            }
        } else if (node.type && node.type.type == .POINTER) ||
                  wrapper_space(node.type).count {
            // A functional cast cannot spell an address space:
            // device float4*(addr) is not MSL, the C-style
            // (device float4*)(addr) is. This is the bindless
            // address-to-pointer cast, so it has to work.
            append(builder, "(");
            append(builder, msl_type(node.type));
            append(builder, ")(");
            emit_expr(builder, cast_node.expression);
            append(builder, ")");
        } else {
            append(builder, tprint("%(", msl_type(node.type)));
            emit_expr(builder, cast_node.expression);
            append(builder, ")");
        }
      case .IDENT;
        ident := cast(*Code_Ident) node;
        scope := find_using_scope(ident);
        if scope {
            // Bare field through `using`: base.field, with the
            // packed load a matrix field in packed storage
            // needs.
            load_name := packed_load_name(node.type);
            if load_name.count && !suppress_load &&
               scope.packed_fields {
                append(builder, tprint("%(&(%%%))",
                    load_name, scope.base_text, scope.separator,
                    ident.name));
            } else {
                append(builder, tprint("%%%", scope.base_text,
                    scope.separator, ident.name));
            }
        } else {
            append(builder, ident.name);
        }
      case .UNARY_OPERATOR;
        unary := cast(*Code_Unary_Operator) node;
        op_code := cast(s32) unary.operator_type;
        if op_code == 42 { // Jai *x is address-of
            if packed_load_name(unary.subexpression.type).count {
                // Address of packed matrix storage, not of the
                // loaded value: *transform, *args.transform.
                emit_address_of(builder, unary.subexpression);
            } else {
                paren := parent_prec > 13;
                if paren append(builder, "(");
                append(builder, "&");
                emit_expr_prec(builder, unary.subexpression, 13);
                if paren append(builder, ")");
            }
        } else if op_code == 168 || op_code == 169 { // .* dereference
            load_name := packed_load_name(node.type);
            if load_name.count && !suppress_load {
                append(builder, tprint("%(", load_name));
                emit_expr(builder, unary.subexpression);
                append(builder, ")");
            } else {
                // (p + 1).* is *(p + 1), not (*p + 1): the
                // subexpression takes unary precedence.
                append(builder, "(*");
                emit_expr_prec(builder, unary.subexpression, 13);
                append(builder, ")");
            }
        } else {
            paren := parent_prec > 13;
            if paren append(builder, "(");
            append(builder, operator_string(unary.operator_type));
            // - -x / + +x must not merge into MSL --x / ++x.
            if unary.subexpression.kind == .UNARY_OPERATOR
                append(builder, " ");
            emit_expr_prec(builder, unary.subexpression, 13);
            if paren append(builder, ")");
        }
      case .IF;
        // ifx cond then a else b  ->  (cond ? a : b)
        if_node := cast(*Code_If) node;
        append(builder, "(");
        emit_expr(builder, if_node.condition);
        append(builder, " ? ");
        if if_node.then_block && if_node.then_block.statements.count
            emit_expr(builder, if_node.then_block.statements[0]);
        append(builder, " : ");
        if if_node.else_block && if_node.else_block.statements.count
            emit_expr(builder, if_node.else_block.statements[0]);
        append(builder, ")");
      case .BINARY_OPERATOR;
        op := cast(*Code_Binary_Operator) node;
        if op.operator_type == cast(Operator_Type) 500 { // []
            load_name := packed_load_name(node.type);
            if load_name.count && !suppress_load &&
               index_base_is_packed(op.left) {
                append(builder, tprint("%(", load_name));
                emit_address_of(builder, node);
                append(builder, ")");
                return;
            }
            emit_expr_prec(builder, op.left, 14);
            append(builder, "[");
            emit_expr(builder, op.right);
            append(builder, "]");
        } else if op.operator_type == cast(Operator_Type) 46 {
            // ptr.data on a wrapper is the pointer itself in MSL.
            if wrapper_space(op.left.type).count &&
               op.right.kind == .IDENT &&
               (cast(*Code_Ident) op.right).name == "data" {
                emit_expr_prec(builder, op.left, parent_prec);
                return;
            }
            load_name := packed_load_name(node.type);
            parent_struct: *Type_Info = null;
            if op.left.type && op.left.type.type == .STRUCT
                parent_struct = op.left.type;
            if op.left.type && op.left.type.type == .POINTER {
                pointee := (cast(*Type_Info_Pointer) op.left.type).pointer_to;
                if pointee && pointee.type == .STRUCT
                    parent_struct = pointee;
            }
            if load_name.count && !suppress_load &&
               expr_is_lvalue(op.left) && parent_struct &&
               !is_io_struct_name((cast(*Type_Info_Struct) parent_struct).name) {
                append(builder, tprint("%(", load_name));
                emit_address_of(builder, node);
                append(builder, ")");
                return;
            }
            emit_expr_prec(builder, op.left, 14);
            if op.left.type && op.left.type.type == .POINTER {
                append(builder, "->");
            } else {
                append(builder, ".");
            }
            // The member name itself, not an expression: under
            // `using @root`, args.color's right side resolves to
            // the root field and would emit args->args->color.
            if op.right.kind == .IDENT
                append(builder, (cast(*Code_Ident) op.right).name);
            else
                emit_expr(builder, op.right);
        } else {
            op_code := cast(s32) op.operator_type;
            if (op_code == 61 || (op_code >= 145 && op_code <= 158)) &&
               expr_writes_through_root(op.left) {
                report_error("write through @root (@root is constant; write through a pointer field instead)");
            }
            // Assign to packed matrix storage: store, not a raw
            // packed = matrix assignment. Compound assigns read
            // back through the load; the left side is emitted
            // more than once, like enum compound assigns.
            store_name := packed_store_name(op.left.type);
            bare_scope: *Using_Scope = null;
            if op.left.kind == .IDENT
                bare_scope = find_using_scope(
                    cast(*Code_Ident) op.left);
            if store_name.count &&
               (op_code == 61 || (op_code >= 145 && op_code <= 148)) &&
               expr_is_lvalue(op.left) &&
               ((bare_scope && bare_scope.packed_fields) ||
                (op.left.kind == .BINARY_OPERATOR &&
                 cast(s32) (cast(*Code_Binary_Operator) op.left).operator_type == 46) ||
                (op.left.kind == .BINARY_OPERATOR &&
                 cast(s32) (cast(*Code_Binary_Operator) op.left).operator_type == 500 &&
                 index_base_is_packed((cast(*Code_Binary_Operator) op.left).left)) ||
                op.left.kind == .UNARY_OPERATOR ||
                op.left.kind == .CAST) {
                append(builder, tprint("%(", store_name));
                if op.left.kind == .UNARY_OPERATOR ||
                   op.left.kind == .CAST {
                    // ptr.* = m stores through the pointer itself.
                    if op.left.kind == .UNARY_OPERATOR
                        emit_expr(builder,
                            (cast(*Code_Unary_Operator) op.left).subexpression);
                    else
                        emit_expr(builder,
                            (cast(*Code_Cast) op.left).expression);
                } else {
                    emit_address_of(builder, op.left);
                }
                append(builder, ", ");
                if op_code != 61 {
                    load_name := packed_load_name(op.left.type);
                    append(builder, tprint("%(", load_name));
                    if op.left.kind == .UNARY_OPERATOR ||
                       op.left.kind == .CAST {
                        if op.left.kind == .UNARY_OPERATOR
                            emit_expr(builder,
                                (cast(*Code_Unary_Operator) op.left).subexpression);
                        else
                            emit_expr(builder,
                                (cast(*Code_Cast) op.left).expression);
                    } else {
                        emit_address_of(builder, op.left);
                    }
                    append(builder, ") ");
                    if op_code == 145 append(builder, "+ ");
                    if op_code == 146 append(builder, "- ");
                    if op_code == 147 append(builder, "* ");
                    if op_code == 148 append(builder, "/ ");
                }
                // Compound: load(ptr) - (a + b), not
                // load(ptr) - a + b. Plain assign needs none.
                if op_code == 61 emit_expr_prec(builder, op.right, 1);
                else emit_expr_prec(builder, op.right, 12);
                append(builder, ")");
                return;
            }
            if op_code == 139 || op_code == 140 { // <<< >>>
                emit_rotate(builder, op.left, op.right, node.type,
                            op_code == 139);
                return;
            }
            if op_code == 131 || op_code == 132 {
                columns := equality_columns(op.left.type);
                if columns {
                    emit_equality(builder, op, columns);
                    return;
                }
            }
            prec := operator_precedence(op.operator_type);
            paren := prec < parent_prec;
            if paren append(builder, "(");
            // Compound assigns MSL cannot spell: enum class has
            // no operator|= (f |= .A), and there is no &&=, ||=
            // or rotate-assign. Rewrite as f = f | .A etc. using
            // the generated operator|; works in any address
            // space, unlike a thread& operator|= overload. The
            // left side is emitted twice. The right side takes
            // the rewritten operator's precedence, not the
            // assignment's: f &= .A | .B is f = f & (.A | .B).
            if ((op_code == 154 || op_code == 155 || op_code == 156) &&
                op.left.type && op.left.type.type == .ENUM) ||
               op_code == 152 || op_code == 153 ||
               op_code == 157 || op_code == 158 {
                emit_expr_prec(builder, op.left, prec);
                append(builder, " = ");
                if op_code == 152 || op_code == 153 {
                    emit_rotate(builder, op.left, op.right,
                                op.left.type, op_code == 152);
                } else {
                    emit_expr_prec(builder, op.left, prec);
                    right_prec: s32 = 0;
                    if op_code == 154 { append(builder, " & ");  right_prec = 8; }
                    if op_code == 155 { append(builder, " | ");  right_prec = 6; }
                    if op_code == 156 { append(builder, " ^ ");  right_prec = 7; }
                    if op_code == 157 { append(builder, " && "); right_prec = 5; }
                    if op_code == 158 { append(builder, " || "); right_prec = 4; }
                    emit_expr_prec(builder, op.right, right_prec);
                }
            } else {
                emit_expr_prec(builder, op.left, prec);
                append(builder, " ");
                append(builder, operator_string(op.operator_type));
                append(builder, " ");
                emit_expr_prec(builder, op.right, prec + 1);
            }
            if paren append(builder, ")");
        }
      case .PROCEDURE_CALL;
        call := cast(*Code_Procedure_Call) node;
        callee := "";
        if call.procedure_expression && call.procedure_expression.kind == .IDENT {
            callee = (cast(*Code_Ident) call.procedure_expression).name;
        }
        if !call_is_builtin(call) {
            emit_plain_call(builder, call, callee);
            return;
        }
        stage_input := find_stage_input(callee);
        if stage_input && call.arguments_sorted.count == 0 {
            if current_stage != "helper" &&
               !stage_input_allowed(stage_input, current_stage)
                report_error(tprint("%() is not available in % stage",
                    callee, current_stage));
            append(builder, callee);
            return;
        }
        // Builtins whose MSL name differs from the module name.
        renamed := "";
        if callee == {
          case "dpdx"; renamed = "dfdx";
          case "dpdy"; renamed = "dfdy";
          case "bit_count"; renamed = "popcount";
          case "bit_reverse"; renamed = "reverse_bits";
          case "count_leading_zeros"; renamed = "clz";
          case "count_trailing_zeros"; renamed = "ctz";
          case "bitfield_extract"; renamed = "extract_bits";
          case "bitfield_insert"; renamed = "insert_bits";
          case "pack_unorm4x8"; renamed = "pack_float_to_unorm4x8";
          case "unpack_unorm4x8"; renamed = "unpack_unorm4x8_to_float";
          case "pack_snorm4x8"; renamed = "pack_float_to_snorm4x8";
          case "unpack_snorm4x8"; renamed = "unpack_snorm4x8_to_float";
        }
        if callee == "atan" && call.arguments_sorted.count == 2
            renamed = "atan2";
        if renamed.count {
            if (callee == "dpdx" || callee == "dpdy") &&
               current_stage != "fragment" && current_stage != "helper"
                report_error(tprint("%() is fragment-only", callee));
            append(builder, tprint("%(", renamed));
            for call.arguments_sorted {
                if it_index > 0 append(builder, ", ");
                emit_expr(builder, it);
            }
            append(builder, ")");
            return;
        }
        // Vector comparisons are operators in MSL.
        compare_op := "";
        if callee == {
          case "less_than"; compare_op = "<";
          case "less_than_equal"; compare_op = "<=";
          case "greater_than"; compare_op = ">";
          case "greater_than_equal"; compare_op = ">=";
          case "equal"; compare_op = "==";
          case "not_equal"; compare_op = "!=";
        }
        if compare_op.count {
            append(builder, "(");
            emit_expr_prec(builder, call.arguments_sorted[0], 9);
            append(builder, tprint(" % ", compare_op));
            emit_expr_prec(builder, call.arguments_sorted[1], 10);
            append(builder, ")");
            return;
        }
        if callee == "select" {
            // Module: select(cond, a, b). MSL: select(b, a, cond).
            append(builder, "select(");
            emit_expr(builder, call.arguments_sorted[2]);
            append(builder, ", ");
            emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ", ");
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, ")");
            return;
        }
        if callee == "find_lsb" || callee == "find_msb" {
            arg_type := call.arguments_sorted[0].type;
            if arg_type && arg_type.type == .INTEGER &&
               (cast(*Type_Info_Integer) arg_type).signed {
                report_error(tprint("%(s32) semantics not decided yet", callee));
            }
            append(builder, "(");
            emit_expr_prec(builder, call.arguments_sorted[0], 8);
            append(builder, " == 0 ? -1 : ");
            if callee == "find_lsb" {
                append(builder, "int(ctz(");
                emit_expr(builder, call.arguments_sorted[0]);
                append(builder, ")))");
            } else {
                append(builder, "31 - int(clz(");
                emit_expr(builder, call.arguments_sorted[0]);
                append(builder, ")))");
            }
            return;
        }
        if callee == "float_bits_to_uint" || callee == "uint_bits_to_float" ||
           callee == "float_bits_to_int" || callee == "int_bits_to_float" {
            append(builder, tprint("as_type<%>(", msl_type(node.type)));
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, ")");
            return;
        }
        if callee == "pack_half2x16" {
            append(builder, "as_type<uint>(half2(");
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, "))");
            return;
        }
        if callee == "unpack_half2x16" {
            append(builder, "float2(as_type<half2>(");
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, "))");
            return;
        }
        if callee == "texture_size" {
            // Read/write overload takes no lod: storage textures
            // have exactly one level.
            append(builder, "int2(int(");
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".get_width(");
            if call.arguments_sorted.count > 1
                emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ")), int(");
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".get_height(");
            if call.arguments_sorted.count > 1
                emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ")))");
            return;
        }
        if callee == "texture_levels" {
            append(builder, "int(");
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".get_num_mip_levels())");
            return;
        }
        if callee == "quad_shuffle_x" || callee == "quad_shuffle_y" {
            append(builder, "quad_shuffle_xor(");
            emit_expr(builder, call.arguments_sorted[0]);
            if callee == "quad_shuffle_x" append(builder, ", 1)");
            else append(builder, ", 2)");
            return;
        }
        if callee == "simd_ballot" {
            // Module returns u32x4 (Vulkan-shaped); MSL vote -> u64.
            append(builder, "simd_ballot_u32x4(");
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, ")");
            return;
        }
        if callee == "mod" {
            // GLSL semantics (Jacky): floor-based, result in [0, y).
            append(builder, "glsl_mod(");
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, ", ");
            emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ")");
            return;
        }
        if callee == "gpu_texture" || callee == "gpu_sampler" {
            if callee == "gpu_texture" {
                if !current_texture_heap
                    report_error("gpu_texture() but caller has no texture heap");
                if texture_is_read_write(call.type)
                    append(builder, "gpu_rw_texture_at(gpu_texture_heap, ");
                else
                    append(builder, "gpu_texture_at(gpu_texture_heap, ");
            } else {
                if !current_sampler_heap
                    report_error("gpu_sampler() but caller has no sampler heap");
                append(builder, "gpu_sampler_at(gpu_sampler_heap, ");
            }
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, ")");
            return;
        }
        if callee == "sample" || callee == "sample_bias" ||
           callee == "sample_lod" || callee == "sample_grad" {
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".sample(");
            for arg, arg_index: call.arguments_sorted {
                if arg_index == 0 continue;
                if arg_index > 1 append(builder, ", ");
                if callee == "sample_bias" && arg_index == 3 append(builder, "bias(");
                if callee == "sample_lod" && arg_index == 3 append(builder, "level(");
                if callee == "sample_grad" && arg_index == 3 append(builder, "gradient2d(");
                emit_expr(builder, arg);
                if arg_index == 3 && callee != "sample" append(builder, ")");
                if callee == "sample_grad" && arg_index == 4 append(builder, ")");
            }
            append(builder, ")");
            return;
        }
        if callee == "texel_fetch" {
            // Read/write overload takes no lod.
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".read(uint2(");
            emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ")");
            if call.arguments_sorted.count > 2 {
                append(builder, ", ");
                emit_expr(builder, call.arguments_sorted[2]);
            }
            append(builder, ")");
            return;
        }
        if callee == "texture_store" {
            emit_expr_prec(builder, call.arguments_sorted[0], 14);
            append(builder, ".write(");
            emit_expr(builder, call.arguments_sorted[2]);
            append(builder, ", uint2(");
            emit_expr(builder, call.arguments_sorted[1]);
            append(builder, "))");
            return;
        }
        if callee == "discard" || callee == "demote" {
            if current_stage != "fragment" && current_stage != "helper"
                report_error(tprint("%() is fragment-only", callee));
            if callee == "discard" append(builder, "discard_fragment()");
            else append(builder, "demote_to_helper()");
            return;
        }
        if callee == "mul" {
            paren := parent_prec > 12;
            if paren append(builder, "(");
            emit_expr_prec(builder, call.arguments_sorted[0], 12);
            append(builder, " * ");
            emit_expr_prec(builder, call.arguments_sorted[1], 13);
            if paren append(builder, ")");
            return;
        }
        if begins_with(callee, "atomic_") {
            op_name := slice(callee, 7, callee.count);
            ptr_type := call.arguments_sorted[0].type;
            elem := "uint";
            space := "device";
            if ptr_type && ptr_type.type == .POINTER {
                elem = msl_type((cast(*Type_Info_Pointer) ptr_type).pointer_to);
            } else if wrapper_space(ptr_type).count {
                space = wrapper_space(ptr_type);
                elem = msl_type(wrapper_element_type(ptr_type));
            }
            if op_name == "exchange" {
                append(builder, tprint("atomic_exchange_explicit((% atomic_%*)(",
                    space, elem));
            } else {
                append(builder, tprint("atomic_fetch_%_explicit((% atomic_%*)(",
                    op_name, space, elem));
            }
            emit_expr(builder, call.arguments_sorted[0]);
            append(builder, "), ");
            emit_expr(builder, call.arguments_sorted[1]);
            append(builder, ", memory_order_relaxed)");
            return;
        }
        if callee == "workgroup_barrier" ||
           callee == "memory_barrier_workgroup" ||
           callee == "memory_barrier_storage" {
            if current_stage != "compute" && current_stage != "helper"
                report_error(tprint("%() is compute-only", callee));
            if callee == "memory_barrier_storage"
                append(builder, "threadgroup_barrier(mem_flags::mem_device)");
            else
                append(builder, "threadgroup_barrier(mem_flags::mem_threadgroup)");
            return;
        }
        emit_plain_call(builder, call, callee);
    }
}

// Statements of one block, with a fresh `using` scope depth:
// scopes registered inside die at the closing brace.
emit_block_statements :: (builder: *String_Builder,
                          block: *Code_Block, indent: string) {
    if !block return;
    push_scope_depth();
    for block.statements emit_statement(builder, it, indent);
    pop_scope_depth();
}

emit_statement :: (builder: *String_Builder, node: *Code_Node, indent: string) {
    // Expression statements emit for their side effects:
    // -helper(f); is a call, ++n; is Jai's double unary plus
    // (a no-op, there is no increment). Unary/cast/ident/
    // literal statements were silently dropped before.
    if node.kind == .UNARY_OPERATOR || node.kind == .CAST ||
       node.kind == .IDENT || node.kind == .LITERAL {
        append(builder, indent);
        emit_expr(builder, node);
        append(builder, ";\n");
        return;
    }
    if node.kind == {
      case .RETURN;
        ret := cast(*Code_Return) node;
        append(builder, tprint("%return ", indent));
        if current_return_struct.count {
            append(builder, tprint("%{", current_return_struct));
            for arg, arg_index: ret.arguments_sorted {
                if arg_index > 0 append(builder, ", ");
                emit_expr(builder, arg);
            }
            append(builder, "};\n");
            return;
        }
        for ret.arguments_sorted {
            if it_index > 0 append(builder, ", ");
            emit_expr(builder, it);
        }
        append(builder, ";\n");
      case .DECLARATION;
        decl := cast(*Code_Declaration) node;
        if is_msl_reserved(decl.name)
            report_error(tprint("'%' is a reserved MSL keyword, rename it", decl.name));
        decl_type := msl_type(decl.type);
        if decl.type && decl.type.type == .ARRAY {
            packed := packed_vec3_name(
                (cast(*Type_Info_Array) decl.type).element_type);
            if packed.count decl_type = packed;
        }
        append(builder, tprint("%% %", indent, decl_type, decl.name));
        if decl.type && decl.type.type == .ARRAY {
            info := cast(*Type_Info_Array) decl.type;
            append(builder, tprint("[%]", info.array_count));
        }
        if decl.expression {
            append(builder, " = ");
            emit_expr(builder, decl.expression);
        }
        append(builder, ";\n");
      case .IF;
        if_node := cast(*Code_If) node;
        if if_node.if_flags & .IS_SWITCH_STATEMENT {
            // if x == { case 0; ... case; ... }  ->  switch (x) { ... }
            append(builder, tprint("%switch (", indent));
            subject := if_node.condition;
            if subject && subject.kind == .BINARY_OPERATOR {
                bin := cast(*Code_Binary_Operator) subject;
                if cast(s32) bin.operator_type == 131 subject = bin.left;
            }
            emit_expr(builder, subject);
            append(builder, ") {\n");
            if if_node.then_block {
                for statement: if_node.then_block.statements {
                    if statement.kind != .CASE continue;
                    case_node := cast(*Code_Case) statement;
                    if case_node.condition {
                        append(builder, tprint("%    case ", indent));
                        emit_expr(builder, case_node.condition);
                        append(builder, ": {\n");
                    } else {
                        append(builder, tprint("%    default: {\n", indent));
                    }
                    emit_block_statements(builder,
                        case_node.then_block,
                        tprint("%        ", indent));
                    if !case_node.marked_as_fallthrough
                        append(builder, tprint("%        break;\n", indent));
                    append(builder, tprint("%    }\n", indent));
                }
            }
            append(builder, tprint("%}\n", indent));
            return;
        }
        append(builder, tprint("%if (", indent));
        emit_expr(builder, if_node.condition);
        append(builder, ") {\n");
        emit_block_statements(builder, if_node.then_block,
                              tprint("%    ", indent));
        append(builder, tprint("%}\n", indent));
        if if_node.else_block {
            append(builder, tprint("%else {\n", indent));
            emit_block_statements(builder, if_node.else_block,
                                  tprint("%    ", indent));
            append(builder, tprint("%}\n", indent));
        }
      case .WHILE;
        while_node := cast(*Code_While) node;
        append(builder, tprint("%while (", indent));
        emit_expr(builder, while_node.condition);
        append(builder, ") {\n");
        emit_block_statements(builder, while_node.block,
                              tprint("%    ", indent));
        append(builder, tprint("%}\n", indent));
      case .FOR;
        for_node := cast(*Code_For) node;
        if !for_node.iteration_expression_right {
            // for value: array  ->  index loop with value copy
            array_type := for_node.iteration_expression.type;
            if !array_type || array_type.type != .ARRAY {
                report_error("unsupported for loop (range or fixed array only)");
                append(builder, tprint("%/* unsupported for loop */\n", indent));
                return;
            }
            info := cast(*Type_Info_Array) array_type;
            iter_name := "it";
            if for_node.ident_decl iter_name = for_node.ident_decl.name;
            append(builder, tprint("%for (int %_index = 0; %_index < %; %_index += 1) {\n",
                indent, iter_name, iter_name, info.array_count, iter_name));
            append(builder, tprint("%    % % = ", indent,
                msl_type(info.element_type), iter_name));
            load_name := packed_load_name(info.element_type);
            if load_name.count &&
               index_base_is_packed(for_node.iteration_expression) {
                append(builder, tprint("%(&(", load_name));
                emit_expr_prec(builder, for_node.iteration_expression, 14);
                append(builder, tprint("[%_index]));\n", iter_name));
            } else {
                emit_expr_prec(builder, for_node.iteration_expression, 14);
                append(builder, tprint("[%_index];\n", iter_name));
            }
            emit_block_statements(builder, for_node.block,
                                  tprint("%    ", indent));
            append(builder, tprint("%}\n", indent));
            return;
        }
        // Jai ranges are inclusive: for i: a..b  ==  i = a; i <= b; i += 1
        iter_name := "it";
        iter_type := "int";
        if for_node.ident_decl {
            iter_name = for_node.ident_decl.name;
            iter_type = msl_type(for_node.ident_decl.type);
        } else if for_node.ident_it {
            iter_name = for_node.ident_it.name;
        }
        append(builder, tprint("%for (% % = ", indent, iter_type, iter_name));
        emit_expr(builder, for_node.iteration_expression);
        append(builder, tprint("; % <= ", iter_name));
        emit_expr(builder, for_node.iteration_expression_right);
        append(builder, tprint("; % += 1) {\n", iter_name));
        emit_block_statements(builder, for_node.block,
                              tprint("%    ", indent));
        append(builder, tprint("%}\n", indent));
      case .LOOP_CONTROL;
        control := cast(*Code_Loop_Control) node;
        if control.control_type == .BREAK {
            append(builder, tprint("%break;\n", indent));
        } else if control.control_type == .CONTINUE {
            append(builder, tprint("%continue;\n", indent));
        }
      case .BLOCK;
        block := cast(*Code_Block) node;
        append(builder, tprint("%{\n", indent));
        emit_block_statements(builder, block,
                              tprint("%    ", indent));
        append(builder, tprint("%}\n", indent));
      case .USING;
        // No MSL output of its own: register the scope for the
        // rest of this block. Declaration form also emits the
        // declaration (its initializer still sees outer scopes).
        using_node := cast(*Code_Using) node;
        if using_node.expression &&
           using_node.expression.kind == .DECLARATION {
            decl := cast(*Code_Declaration) using_node.expression;
            if decl != root_decl
                emit_statement(builder, using_node.expression,
                               indent);
        }
        register_using(using_node, false);
      case .BINARY_OPERATOR;
        append(builder, indent);
        emit_expr(builder, node);
        append(builder, ";\n");
      case .PROCEDURE_CALL;
        append(builder, indent);
        emit_expr(builder, node);
        append(builder, ";\n");
    }
}

// Extra parameters for the implicit inputs a helper reaches,
// appended after its declared parameters. Returns the new count.
threadgroup_element_type :: (type: *Type_Info) -> string {
    if type && type.type == .ARRAY {
        elem := (cast(*Type_Info_Array) type).element_type;
        packed := packed_matrix_name(elem);
        if !packed.count packed = packed_vec3_name(elem);
        if packed.count return packed;
    }
    return msl_type(type);
}

emit_threaded_params :: (builder: *String_Builder, helper: *Entry,
                         param_count: s64) -> s64 {
    if helper.needs_root && root_decl {
        if param_count > 0 append(builder, ", ");
        root_type := cast(*Type_Info_Pointer) root_decl.type;
        append(builder, tprint("constant %* %",
            msl_type(root_type.pointer_to), root_decl.name));
        param_count += 1;
    }
    for need: helper.needs_stage_inputs {
        input := find_stage_input(need);
        if param_count > 0 append(builder, ", ");
        append(builder, tprint("% %", input.msl_type, need));
        param_count += 1;
    }
    for helper.needs_threadgroup {
        if param_count > 0 append(builder, ", ");
        append(builder, tprint("threadgroup %* %",
            threadgroup_element_type(it.type), it.name));
        param_count += 1;
    }
    if helper.needs_texture_heap {
        if param_count > 0 append(builder, ", ");
        append(builder, "constant ulong* gpu_texture_heap");
        param_count += 1;
    }
    if helper.needs_sampler_heap {
        if param_count > 0 append(builder, ", ");
        append(builder, "constant GPUSampler* gpu_sampler_heap");
        param_count += 1;
    }
    return param_count;
}

emit_helper_signature :: (builder: *String_Builder, helper: *Entry) {
    header := helper.header;
    ret_type := "void";
    if header.returns.count ret_type = msl_type(header.returns[0].type);
    append(builder, tprint("% %(", ret_type, header.name));
    for arg, arg_index: header.arguments {
        if arg_index > 0 append(builder, ", ");
        append(builder, tprint("% %", msl_type(arg.type), arg.name));
    }
    emit_threaded_params(builder, helper, header.arguments.count);
    append(builder, ")");
}

emit_msl :: (out_filename: string) {
    compute_entry_heap_needs();
    builder: String_Builder;
    append(*builder, "#include <metal_stdlib>\nusing namespace metal;\n\n");
    emit_structs(*builder);
    // Helper prototypes first, so call order in the file doesn't matter.
    for *helpers {
        if !it.body continue;
        emit_helper_signature(*builder, it);
        append(*builder, ";\n");
    }
    if helpers.count append(*builder, "\n");
    for *helpers {
        if !it.body continue;
        current_stage = "helper";
        current_returns = it.header.returns;
        current_return_struct = "";
        current_has_root = it.needs_root;
        current_stage_inputs = it.needs_stage_inputs;
        current_threadgroup = it.needs_threadgroup;
        current_texture_heap = it.needs_texture_heap;
        current_sampler_heap = it.needs_sampler_heap;
        emit_helper_signature(*builder, it);
        append(*builder, " {\n");
        using_scopes.count = file_scope_count;
        scope_depth = 0;
        push_scope_depth();
        register_parameter_usings(it.header, false);
        if it.body.block
            for it.body.block.statements
                emit_statement(*builder, it, "    ");
        pop_scope_depth();
        append(*builder, "}\n\n");
    }
    for *entries {
        current_stage = it.stage;
        current_has_root = root_decl != null;
        current_texture_heap = it.needs_texture_heap;
        current_sampler_heap = it.needs_sampler_heap;
        current_stage_inputs = entry_stage_inputs(it);
        if it.stage == "compute" {
            current_threadgroup = threadgroup_decls;
        } else {
            current_threadgroup.count = 0;
        }
        header := it.header;
        current_returns = header.returns;
        current_return_struct = "";
        ret_type := "void";
        if header.returns.count == 1 ret_type = msl_type(header.returns[0].type);
        if header.returns.count > 1 {
            current_return_struct = tprint("%_Out", header.name);
            ret_type = current_return_struct;
            append(*builder, tprint("struct % {\n", current_return_struct));
            color_index := 0;
            for ret: header.returns {
                append(*builder, tprint("    % %", msl_type(ret.type), ret.name));
                if ret.name == "depth" {
                    append(*builder, " [[depth(any)]]");
                } else {
                    append(*builder, tprint(" [[color(%)]]", color_index));
                    color_index += 1;
                }
                append(*builder, ";\n");
            }
            append(*builder, "};\n\n");
        }
        stage_keyword := it.stage;
        if stage_keyword == "compute" stage_keyword = "kernel";
        if it.stage == "compute" {
            size := find_threadgroup_size(header.name);
            if size {
                total := size.x * size.y * size.z;
                append(*builder, tprint(
                    "[[max_total_threads_per_threadgroup(%)]] ",
                    total));
            }
        }
        append(*builder, tprint("% % ", stage_keyword, ret_type));
        append(*builder, tprint("%(", header.name));
        param_count := 0;
        if root_decl {
            root_type := cast(*Type_Info_Pointer) root_decl.type;
            append(*builder, tprint("constant %* % [[buffer(0)]]",
                msl_type(root_type.pointer_to), root_decl.name));
            param_count += 1;
        }
        if it.needs_texture_heap {
            if param_count > 0 append(*builder, ", ");
            append(*builder, "constant ulong* gpu_texture_heap [[buffer(1)]]");
            param_count += 1;
        }
        if it.needs_sampler_heap {
            if param_count > 0 append(*builder, ", ");
            append(*builder, "constant GPUSampler* gpu_sampler_heap [[buffer(2)]]");
            param_count += 1;
        }
        for need: current_stage_inputs {
            input := find_stage_input(need);
            if !stage_input_allowed(input, it.stage)
                report_error(tprint("%() is not available in % stage",
                    need, it.stage));
            if param_count > 0 append(*builder, ", ");
            append(*builder, tprint("% % [[%]]",
                input.msl_type, need, input.attribute));
            param_count += 1;
        }
        for arg, arg_index: header.arguments {
            if param_count > 0 append(*builder, ", ");
            param_count += 1;
            append(*builder, tprint("% %", msl_type(arg.type), arg.name));
            if it.stage == "fragment" append(*builder, " [[stage_in]]");
        }
        append(*builder, ") {\n");
        if it.stage == "compute" {
            for threadgroup_decls {
                array_info := cast(*Type_Info_Array) it.type;
                append(*builder, tprint("    threadgroup % %[%];\n",
                    threadgroup_element_type(it.type), it.name,
                    array_info.array_count));
            }
        }
        using_scopes.count = file_scope_count;
        scope_depth = 0;
        push_scope_depth();
        register_parameter_usings(header, false);
        if it.body && it.body.block
            for it.body.block.statements
                emit_statement(*builder, it, "    ");
        pop_scope_depth();
        append(*builder, "}\n\n");
    }
    if error_count > 0 {
        print("error: % error(s), not writing %\n", error_count, out_filename);
        return;
    }
    write_entire_file(out_filename, builder_to_string(*builder));
    print("wrote %\n", out_filename);
}

#import "Basic";
#import "Compiler";
#import "String";
#import "File";

// Compile a generated .metal file into a .metallib (AIR) by
// shelling out to Apple's metal/metallib tools via xcrun.
// Called by compile_shader for the METAL target; not usually
// called directly.
// Returns true on success; compiler diagnostics are printed.
// -std=metal4.0 matches sabbi's build (NoGraphicsAPIShaders.cmake);
// without it xcrun compiles at the SDK's default language version.
compile_metallib :: (metal_filename: string, out_filename: string) -> bool {
    air_filename := tprint("%.air", trim_suffix(out_filename, ".metallib"));
    result, output, errors := run_command(
        "xcrun", "-sdk", "macosx", "metal", "-std=metal4.0",
        "-c", metal_filename, "-o", air_filename,
        capture_and_return_output = true);
    if output.count print("%", output);
    if errors.count print("%", errors);
    if result.type != .EXITED || result.exit_code != 0 {
        print("error: metal failed for %\n", metal_filename);
        return false;
    }
    result, output, errors = run_command(
        "xcrun", "-sdk", "macosx", "metallib",
        air_filename, "-o", out_filename,
        capture_and_return_output = true);
    if output.count print("%", output);
    if errors.count print("%", errors);
    if result.type != .EXITED || result.exit_code != 0 {
        print("error: metallib failed for %\n", air_filename);
        return false;
    }
    print("wrote %\n", out_filename);
    return true;
}

#import "Process";

#load "Spirv.jai";
