#run {
    set_build_options_dc(.{do_output=false});
    build_cpp_static_lib("stb_truetype_impl", "impl.c", extra = .["-Iinclude", "-mpopcnt"]);
    if !generate_bindings() {
        compiler_set_workspace_status(.FAILED);
        return;
    }
}

generate_bindings :: () -> bool {
    opts: Generate_Bindings_Options;
    opts.strip_flags = .FUNCTIONS_WITH_VALIST | .SYMBOLS_WITH_UNKNOWN_FOREIGN_LIBS;
    opts.footer = "stb_truetype_impl :: #library,no_dll \"stb_truetype_impl\";\nlibm :: #library,system \"libm\";\n";
    opts.generate_library_declarations = false;
    array_add(*opts.libraries, .{filename = "stb_truetype_impl"});
    array_add(*opts.include_paths, "include");
    array_add(*opts.source_files, "include/wrapper.h");
    opts.generate_compile_time_struct_checks = false;
    return generate_bindings(opts, "bindings.jai");
}

#scope_file
#import "Basic";
#import "Compiler";
#import "Bindings_Generator";
#import "BuildCpp";
