#run {
    set_build_options_dc(.{do_output=false});
    build_cpp_static_lib("kb_text_shape_impl", "impl.c", extra = .["-Iinclude", "-mpopcnt"]);
    if !generate_bindings() {
        compiler_set_workspace_status(.FAILED);
        return;
    }
}

generate_bindings :: () -> bool {
    opts: Generate_Bindings_Options;
    opts.strip_flags = .FUNCTIONS_WITH_VALIST | .SYMBOLS_WITH_UNKNOWN_FOREIGN_LIBS;
    opts.footer = "kb_text_shape_impl :: #library,no_dll \"kb_text_shape_impl\";\nlibm :: #library,system \"libm\";\n";
    opts.generate_library_declarations = false;
    array_add(*opts.libraries, .{filename = "kb_text_shape_impl"});
    array_add(*opts.include_paths, "include");
    array_add(*opts.source_files, "include/wrapper.h");
    opts.generate_compile_time_struct_checks = false;
    opts.visitor = visitor;
    return generate_bindings(opts, "bindings.jai");
}

#scope_file
#import "Basic";
#import "Compiler";
#import "Bindings_Generator";

visitor :: (decl: *Declaration, parent_decl: *Declaration) -> Declaration_Visit_Result {
    if decl.name == "KBTS_FEATURE_TAG_case" || decl.name == "KBTS__FEATURE_ID_case" decl.output_name = "_case";
    return .RECURSE;
}
#import "BuildCpp";
