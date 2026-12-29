OUTPUT_EXECUTABLE_NAME := "shapeless";

#run {
    set_build_options_dc(.{do_output = false});

    build_libraries();

    root_options := get_build_options();
    w := compiler_create_workspace("Target workspace");
    options := get_build_options(w);
    copy_commonly_propagated_fields(root_options, *options);
    options.output_executable_name = OUTPUT_EXECUTABLE_NAME;
    options.minimum_os_version = .{27, 2};

    import_path: [..] string;
    array_add(*import_path, "modules");
    array_add(*import_path, ..options.import_path);

    options.import_path = import_path;

    compiler_add_library_search_directory("/usr/local/lib");
    #if OS == .MACOS {
        compiler_add_library_search_directory("/opt/homebrew/lib");
    }

    set_build_options(options, w);

    loop(w);

    #if OS == .MACOS {
        // This is necessary to run the executable in eshell.
        run_command("install_name_tool", "-add_rpath", "/usr/local/lib", OUTPUT_EXECUTABLE_NAME);
    }
}

build_libraries :: () {
    #if OS == .MACOS {
        build_objc_lib_if_stale("metal_impl", "metal_impl.m", "modules/GPU");
        build_objc_lib_if_stale("macos_impl", "macos_impl.m", "modules/Window_Framework");
        build_objc_lib_if_stale("coretext_impl", "coretext_impl.m", "modules/Font");
    }


}

// Rebuild the ObjC static lib only when the source is newer than
// the .a build_cpp_static_lib produced last time.
build_objc_lib_if_stale :: (name: string, source: string, working_directory: string) {
    output := tprint("%/%.a", working_directory, name);
    output_time := file_edit_time(output);
    if output_time > 0
       && file_edit_time(tprint("%/%", working_directory, source)) <= output_time {
        log("% is up to date, skipping ObjC rebuild.\n", output);
        return;
    }
    build_cpp_static_lib(name, source, debug = true, extra = .["-fno-objc-arc", "-I../Common"], working_directory = working_directory);
}

// Seconds since epoch, 0 if the file does not exist.
file_edit_time :: (path: string) -> s64 {
    result: Process_Result; output: string;
    #if OS == .MACOS {
        result, output = run_command("stat", "-f", "%m", path, capture_and_return_output = true);
    } else {
        result, output = run_command("stat", "-c", "%Y", path, capture_and_return_output = true);
    }
    if result.exit_code != 0 return 0;
    time, success := string_to_int(output);
    if !success return 0;
    return time;
}

loop :: (w: Workspace) {
    // SKIP_EXPRESSIONS_WITHOUT_NOTES: we only care about
    // procedures tagged @interactive (and the Editor import,
    // which scopes the generated table).
    compiler_begin_intercept(w, .SKIP_EXPRESSIONS_WITHOUT_NOTES);
    add_build_file("src/main.jai", w);

    editor_import: *Message;
    command_names: [..] string;
    generated := false;

    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .IMPORT;
                import_message := cast(*Message_Import) message;
                if import_message.module_name == "Editor" {
                    editor_import = message;
                }
            case .TYPECHECKED;
                typechecked := cast(*Message_Typechecked) message;
                for typechecked.procedure_headers {
                    header := it.expression;
                    for header.notes {
                        if it.text == "interactive" {
                            array_add_if_unique(*command_names, header.name);
                        }
                    }
                }
            case .PHASE;
                phase := cast(*Message_Phase) message;
                if phase.phase == .TYPECHECKED_ALL_WE_CAN && !generated {
                    generated = true;
                    generate_interactive_commands(w, editor_import, command_names);
                }
            case .COMPLETE;
                mc := cast(*Message_Complete) message;
                if mc.error_code != .NONE {
                    exit(1);
                }
                break;
        }
    }

    compiler_end_intercept(w);
}

// Generate init_interactive_commands into the Editor module
// scope, filling its #placeholder: one table_set per
// @interactive command. Sorted by name for a reproducible build.
generate_interactive_commands :: (w: Workspace, editor_import: *Message,
                                  command_names: [..] string) {
    if editor_import == null return;
    quick_sort(command_names, compare_strings);

    builder: String_Builder;
    print_to_builder(*builder, "init_interactive_commands :: () {\n");
    print_to_builder(*builder, "    if interactive_commands.count > 0 return;\n");
    for command_names {
        print_to_builder(*builder,
            "    table_set(*interactive_commands, \"%\", %);\n", it, it);
    }
    print_to_builder(*builder, "}\n");
    add_build_string(builder_to_string(*builder), w, editor_import);
}

#import "Compiler";
#import "Basic";
#import "Process";
#import "BuildCpp";
#import "String";
#import "Sort";
