#load "bindings.jai";

#run {
    #import "Compiler";
    set_build_options_dc(.{append_linker_arguments = .["-lm"]});
}
