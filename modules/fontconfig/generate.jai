#run {
    set_build_options_dc(.{do_output=false});
    if !generate_bindings() {
        compiler_set_workspace_status(.FAILED);
        return;
    }
}

generate_bindings :: () -> bool {
    opts: Generate_Bindings_Options;
    opts.strip_flags = .FUNCTIONS_WITH_VALIST | .SYMBOLS_WITH_UNKNOWN_FOREIGN_LIBS;
    opts.footer = "libfontconfig :: #library,system \"libfontconfig\";\nstat :: struct {}\n";
    opts.generate_library_declarations = false;
    array_add(*opts.libraries, .{filename = "libfontconfig"});
    array_add(*opts.include_paths, "include");
    array_add(*opts.source_files, "include/fontconfig/fontconfig.h");
    opts.generate_compile_time_struct_checks = false;
    return generate_bindings(opts, "bindings.jai");
}

#scope_file
#import "Basic";
#import "Compiler";
#import "Bindings_Generator";
