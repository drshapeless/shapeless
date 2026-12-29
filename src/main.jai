// Bare harness while the Editor module is rewritten by hand:
// window, swapchain, renderer, clear + one line of text.
// The new Editor plugs into this loop when it exists.

main :: () {
    ok := gpu_init();
    if !ok {
        exit(-1);
    }
    defer gpu_deinit();
    // Registered before the renderer defer, so LIFO runs it
    // after deinit_renderer and before gpu_deinit.
    defer deinit_renderer_shared();

    window := create_window({800, 600}, "shapeless");
    cursor_shape_index := 0; // F1 cycles, see event loop
    defer destroy_window(window);
    // IME candidate window at the sample text origin.
    set_text_input_rect(window, 0, 0, 0, 18);

    swapchain := create_swapchain(window);
    defer destroy_swapchain(swapchain);

    renderer := init_renderer(window, swapchain);
    defer deinit_renderer(*renderer);

    // Wait at the top: everything after is reaction to events.
    // No initial draw and no first-wait timeout: macOS can drop
    // a present made before the window is on screen, so the
    // first frame waits for the OS to say the window exists --
    // the WINDOW (focus/visible) event sets needs_redraw, as
    // does a resize if that arrives first. needs_redraw starts
    // false each iteration to test that the WINDOW event really
    // fires on launch; if the window ever comes up blank until
    // first input, that assumption is wrong.
    while main_loop := true {
        wait_window_events(-1);

        needs_redraw := false;

        for events_this_frame {
            if it.kind == .QUIT then break main_loop;

            // Single window: closing it ends the app. With
            // several windows this would destroy just that one.
            if it.kind == .WINDOW && it.window_event_type == .CLOSE && it.window == window {
                break main_loop;
            }

            // Focus/foreground changes can invalidate the last
            // presented frame (macOS first present especially).
            if it.kind == .WINDOW {
                needs_redraw = true;
            }

            // IME test: print committed and composing text.
            if it.kind == .TEXT {
                print("TEXT \"%\" delete %/%\n", event_text(*it),
                      it.text_delete_before, it.text_delete_after);
            }
            if it.kind == .TEXT_PREEDIT {
                print("PREEDIT \"%\" cursor %..% cont %\n", event_text(*it),
                      it.preedit_cursor_begin, it.preedit_cursor_end,
                      it.text_continuation);
            }

            // Key repeat test: hold a key, repeats print.
            if it.kind == .KEYBOARD && it.is_repeat {
                print("REPEAT %\n", it.key_code);
            }

            // Cursor shape test: F1 cycles every shape.
            if it.kind == .KEYBOARD && it.key_pressed && it.key_code == .F1 {
                shapes := Cursor_Shape.[.DEFAULT, .TEXT, .POINTER,
                    .RESIZE_HORIZONTAL, .RESIZE_VERTICAL,
                    .RESIZE_DIAGONAL_1, .RESIZE_DIAGONAL_2,
                    .MOVE, .NOT_ALLOWED, .WAIT, .CROSSHAIR, .HIDDEN];
                cursor_shape_index = (cursor_shape_index + 1) % shapes.count;
                set_cursor_shape(window, shapes[cursor_shape_index]);
                print("CURSOR %\n", shapes[cursor_shape_index]);
            }

            // Clipboard test: Cmd/Ctrl-C sets, Cmd/Ctrl-V
            // gets and prints. Set runs inside the key
            // handler, which Wayland set_selection needs
            // for a fresh input serial.
            if it.kind == .KEYBOARD && it.key_pressed &&
               (it.modifier_flags & (.CMD | .CONTROL)) != 0 {
                if it.key_code == .C {
                    set_clipboard_text("shapeless clipboard");
                    print("CLIPBOARD set\n");
                }
                if it.key_code == .V {
                    ok, text := get_clipboard_text();
                    print("CLIPBOARD ok % \"%\"\n", ok, text);
                    free(text);
                }
            }
        }

        if window_was_resized(window) {
            resize_draw_texture(*renderer, get_window_extent(window));
            needs_redraw = true;
        }

        if needs_redraw {
            draw(*renderer, *swapchain);
        }
    }
}

// Clear the draw texture, draw one sample line, blit to the
// swapchain and present. Same frame pattern draw_frame used.
draw :: (renderer: *Renderer, swapchain: *Swapchain) {
    auto_release_temp();

    reset_frame_arena(renderer);
    command_pool := frame_command_pool(renderer);

    reset_command_pool(command_pool.*);

    command_buffer := begin_commands(command_pool);

    swapchain_frame := acquire(swapchain, command_buffer);

    if !renderer.draw_texture_is_initialized {
        initialize_texture(command_buffer, renderer.draw_texture);
        renderer.draw_texture_is_initialized = true;
    }

    render_desc: Rendering_Desc;
    render_desc.colors[0].render_view = renderer.draw_texture_view;
    render_desc.colors[0].clear = {0, 0, 0, 1};
    render_desc.colors[0].load  = .CLEAR;

    // Last frame's blit read the draw texture in fragment;
    // order that read before this frame's color write.
    barrier(command_buffer, .FRAGMENT | .COLOR_OUTPUT, .SHADER_READ | .COLOR_WRITE, .COLOR_OUTPUT, .COLOR_WRITE);

    // Logical points; renderer applies window scale for the
    // pixel draw texture. Viewport/scissor/blit below use
    // swapchain_frame.extent, which stays framebuffer pixels.
    draw_text(renderer, "shapeless", .{0, 0},
              .{color = pack_unorm4x8(.{1, 1, 1, 1})});

    begin_render_pass(command_buffer, render_desc);
    set_viewport(command_buffer, .{x = 0, y = 0, width = xx swapchain_frame.extent.x, height = xx swapchain_frame.extent.y, min_depth = 0, max_depth = 1});
    set_scissor(command_buffer, .{x = 0, y = 0, width = swapchain_frame.extent.x, height = swapchain_frame.extent.y});
    end_render_pass(command_buffer);

    barrier(command_buffer, .COLOR_OUTPUT, .COLOR_WRITE, .COMPUTE, .SHADER_READ | .SHADER_WRITE);

    flush_text(renderer, command_buffer);

    barrier(command_buffer, .COMPUTE, .SHADER_WRITE, .FRAGMENT, .SHADER_READ);
    set_texture_descriptor_heap(command_buffer, renderer.draw_texture_descriptor_heap);
    blit(renderer, command_buffer, 0, swapchain_frame.render_view, swapchain_frame.extent);

    end_commands(command_buffer);

    submit_and_present(swapchain, swapchain_frame, .[command_buffer], signals = .[next_frame_completion(renderer)]);

    renderer.frame_counter += 1;
}

#import "Window_Framework";
#import "Basic";
#import "GPU";
#import "Renderer";
#import "Font";
#import "Common";
