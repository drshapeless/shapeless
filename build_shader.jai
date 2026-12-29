// Build all shaders in shaders/.
// Run from project root: jai build_shader.jai

#import "Shader/Compiler";

build :: () {
    target: Shader_Target = .SPIRV;
    #if OS == .MACOS target = .METAL;
    compile_shader("shaders/triangle.jai", target);
    compile_shader("shaders/compute.jai", target);
    compile_shader("shaders/blit.jai", target);
    compile_shader("shaders/text.jai", target);
    set_build_options_dc({do_output=false});
}
#run build();

#import "Compiler";
