// Drawing a frame: visible visual lines, selection and cursor
// rects, echo area / minibuffer, then blit to the swapchain.
// The application calls this when the frame is dirty.

draw_frame :: (editor: *Editor, frame: *Frame) {
    auto_release_temp();
    renderer := *frame.renderer;
    pane := frame.selected_pane;

    reset_frame_arena(renderer);
    command_pool := frame_command_pool(renderer);

    reset_command_pool(command_pool.*);

    command_buffer := begin_commands(command_pool);

    swapchain_frame := acquire(*frame.swapchain, command_buffer);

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

    // Lay out the visible visual lines first: text is appended for
    // the compute flush below, and the cursor position falls out
    // of the same walk.
    line_height := cast(s32) pane_line_height(pane);

    Rect :: struct {
        x: s32;
        y: s32;
        width: s32;
        height: s32;
        color: Vector4;
    }
    rects: [..] Rect;
    rects.allocator = temp;
    // Cursor quads, collected in the same walk; the primary
    // cursor is orange, extra cursors paler.
    cursor_rects: [..] Rect;
    cursor_rects.allocator = temp;

    // Every pane in the tree, in its own rect. Text shapes to
    // the pane viewport width, so it wraps inside the pane;
    // rects clamp to the pane bounds. Cursors draw only in
    // the selected pane.
    for pane: frame_panes(frame) {
    set_font_size(pane.font_size);
    origin_x := cast(s32) pane.origin.x;
    origin_y := cast(s32) pane.origin.y;
    y := origin_y;
    ensure_cursor_visible(pane);

    line_index := pane.top_line_index;
    while line_index < line_count(pane.buffer) &&
          y < origin_y + xx pane.viewport.y {
        text := get_line(pane.buffer, line_index,, temp);
        while text.count > 0 &&
              (text.data[text.count - 1] == #char "\n" || text.data[text.count - 1] == #char "\r") {
            text.count -= 1;
        }

        for visual_lines_for_line(pane, line_index) {
            if y >= origin_y + xx pane.viewport.y break;

            segment: string;
            segment.data = text.data + it.start;
            segment.count = it.count;
            if segment.count > 0 {
                draw_text(renderer, segment, .{origin_x, y},
                          .{color = pack_unorm4x8(.{1, 1, 1, 1})});
            }

            segment_start :=
                pane.buffer.lines[line_index].offset + it.start;
            segment_end := segment_start + it.count;
            for cursor, cursor_index: pane.cursors {
                has_selection, selection_start, selection_end :=
                    selection_range(*cursor);
                if has_selection && selection_end > selection_start &&
                   selection_start < segment_end + 1 &&
                   selection_end > segment_start {
                    from := max(selection_start, segment_start) -
                            segment_start;
                    to := min(selection_end, segment_end) -
                          segment_start;
                    prefix: string;
                    prefix.data = text.data + it.start;
                    prefix.count = from;
                    rect_x := cast(s32) text_width(prefix);
                    prefix.count = to;
                    rect_end := cast(s32) text_width(prefix);
                    // Selection covering the newline (or an empty
                    // line) shows a half-char block past the text.
                    if selection_end > segment_end {
                        rect_end += cast(s32) (pane.font_size / 2);
                    }
                    rect_end = min(rect_end, cast(s32) pane.viewport.x);
                    if rect_end > rect_x {
                        array_add(*rects, .{
                            x = origin_x + rect_x, y = y,
                            width = rect_end - rect_x,
                            height = line_height,
                            color = .{0.25, 0.35, 0.6, 1.0},
                        });
                    }
                }

                cursor_line, cursor_col :=
                    position_to_line_col(pane.buffer,
                                         cursor.position);
                if pane == frame.selected_pane &&
                   line_index == cursor_line &&
                   cursor_col >= it.start &&
                   cursor_col <= it.start + it.count {
                    // Width of the text before the cursor in this
                    // segment, measured the same way it was shaped.
                    prefix: string;
                    prefix.data = text.data + it.start;
                    prefix.count = cursor_col - it.start;
                    array_add(*cursor_rects, .{
                        x = origin_x + cast(s32) text_width(prefix),
                        y = y,
                        width = cast(s32) (pane.font_size / 2),
                        height = line_height,
                        color = ifx cursor_index == 0
                                then Vector4.{1.0, 0.6, 0.2, 1.0}
                                else Vector4.{1.0, 0.85, 0.5, 1.0},
                    });
                }
            }

            y += line_height;
        }

        line_index += 1;
    }

    }

    // Separators between panes.
    for separator_rects(frame) {
        array_add(*rects, .{
            x = it.x, y = it.y, width = it.width,
            height = it.height, color = .{0.35, 0.35, 0.35, 1.0},
        });
    }

    // Echo area: the bottom line shows the minibuffer prompt
    // and input while reading, else the last message.
    // Completion candidates stack above it.
    extent := swapchain_frame.extent;
    echo_y := cast(s32) extent.y - line_height;
    array_add(*rects, .{
        x = 0, y = echo_y, width = xx extent.x, height = line_height,
        color = .{0.12, 0.12, 0.12, 1.0},
    });
    minibuffer_cursor_x: s32 = -1;
    if editor.minibuffer.active {
        minibuffer := *editor.minibuffer;
        input := minibuffer_input(editor);
        before_cursor: string;
        before_cursor.data = input.data;
        before_cursor.count = minibuffer.cursor;
        prompt_width := cast(s32) text_width(minibuffer.prompt);
        cursor_offset := prompt_width +
            cast(s32) text_width(before_cursor);
        // Scroll the input sideways so the cursor stays visible.
        shift: s32 = 0;
        if cursor_offset > xx extent.x - line_height {
            shift = cursor_offset - (cast(s32) extent.x - line_height);
        }
        draw_text(renderer, minibuffer.prompt, .{-shift, echo_y},
                  .{color = pack_unorm4x8(.{1, 1, 1, 1})});
        if input.count > 0 {
            draw_text(renderer, input,
                      .{prompt_width - shift, echo_y},
                      .{color = pack_unorm4x8(.{1, 1, 1, 1})});
        }
        minibuffer_cursor_x = cursor_offset - shift;

        rows := min(minibuffer.candidates.count, 8);
        if rows > 0 {
            array_add(*rects, .{
                x = 0, y = echo_y - cast(s32) rows * line_height,
                width = xx extent.x,
                height = cast(s32) rows * line_height,
                color = .{0.12, 0.12, 0.12, 1.0},
            });
            for i: 0..rows - 1 {
                candidate_y := echo_y -
                    cast(s32) (rows - i) * line_height;
                draw_text(renderer, minibuffer.candidates[i],
                          .{0, candidate_y},
                          .{color = pack_unorm4x8(.{0.8, 0.8, 0.8, 1})});
            }
            if minibuffer.candidates.count > rows {
                draw_text(renderer, "...",
                          .{cast(s32) extent.x - line_height,
                            echo_y - line_height},
                          .{color = pack_unorm4x8(.{0.8, 0.8, 0.8, 1})});
            }
        }
    } else if editor.message.count > 0 {
        draw_text(renderer, editor.message, .{0, echo_y},
                  .{color = pack_unorm4x8(.{1, 1, 1, 1})});
    }

    // Cursor quad in the render pass, under the text.
    begin_render_pass(command_buffer, render_desc);
    bind_pso(command_buffer, *pso_triangle);
    set_viewport(command_buffer, .{x = 0, y = 0, width = xx swapchain_frame.extent.x, height = xx swapchain_frame.extent.y, min_depth = 0, max_depth = 1});
    set_scissor(command_buffer, .{x = 0, y = 0, width = swapchain_frame.extent.x, height = swapchain_frame.extent.y});
    set_cull_mode(command_buffer, .NONE);

    for rects {
        add_rect(renderer, it.x, it.y, it.width, it.height,
                 swapchain_frame.extent, it.color);
    }

    // The cursor sits in the minibuffer while it reads;
    // otherwise every pane cursor draws.
    if minibuffer_cursor_x >= 0 {
        add_rect(renderer, minibuffer_cursor_x, echo_y,
                 cast(s32) (pane.font_size / 2), line_height,
                 swapchain_frame.extent, .{1.0, 0.6, 0.2, 1.0});
    } else {
        for cursor_rects {
            add_rect(renderer, it.x, it.y, it.width, it.height,
                     swapchain_frame.extent, it.color);
        }
    }

    flush_rects(renderer, command_buffer);

    end_render_pass(command_buffer);

    barrier(command_buffer, .COLOR_OUTPUT, .COLOR_WRITE, .COMPUTE, .SHADER_READ | .SHADER_WRITE);

    flush_text(renderer, command_buffer);

    barrier(command_buffer, .COMPUTE, .SHADER_WRITE, .FRAGMENT, .SHADER_READ);
    set_texture_descriptor_heap(command_buffer, renderer.draw_texture_descriptor_heap);
    blit(renderer, command_buffer, 0, swapchain_frame.render_view, swapchain_frame.extent);

    end_commands(command_buffer);

    submit_and_present(*frame.swapchain, swapchain_frame, .[command_buffer], signals = .[next_frame_completion(renderer)]);

    renderer.frame_counter += 1;
}

text_width :: (text: string) -> float {
    auto_release_temp();
    if text.count == 0 return 0;
    set_font_style(.NONE);
    lines := get_visual_lines(text, 0xFFFF_FFFF,, temp);
    defer for lines destroy_line(it,, temp);
    if !lines.count return 0;
    // Advance, not Line.width: width trims trailing spaces,
    // which would put the cursor before a trailing space.
    draws, advance := get_draws(lines[0], .{0, 0},, temp);
    return xx advance.x;
}
