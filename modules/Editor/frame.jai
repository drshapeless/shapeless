// A frame is an OS window with its swapchain, renderer and a
// tree of panes it shows (Emacs windows). The application owns
// frame instances (one for now; the shape is ready for an
// array) and the event loop; Editor owns the buffers, panes
// and key handling a frame presents.
//
// The pane tree is binary: a leaf holds a pane, an internal
// node splits its rect between two children, below or right,
// at a ratio, with a one-pixel separator between them.
// Layout assigns every leaf a rect; the pane's origin and
// viewport follow it, so shaping, drawing and mouse hit
// testing all work in pane-local coordinates.

Split_Direction :: enum {
    BELOW;
    RIGHT;
}

Pane_Rect :: struct {
    x:      s32;
    y:      s32;
    width:  s32;
    height: s32;
}

Pane_Node :: struct {
    // Leaf when pane is non-null; internal node otherwise.
    pane:      *Pane;
    direction: Split_Direction;
    ratio:     float = 0.5;
    first:     *Pane_Node;
    second:    *Pane_Node;
    rect:      Pane_Rect;
}

Frame :: struct {
    window:    Window;
    swapchain: Swapchain;
    renderer:  Renderer;

    // Pane tree and the selected leaf's pane, the one
    // commands act on (editor.current_pane mirrors it while
    // this frame has focus).
    root:          *Pane_Node;
    selected_pane: *Pane;
    // Last known framebuffer extent; layout derives pane
    // rects from it minus the echo area line.
    extent: u32x2;

    // Per-frame keybinding overrides, owned by the frame.
    // Bindings here win over editor.global_keymap, including
    // inside chords; local_set_key binds here. Chord state is
    // per frame.
    keymap:      *Keymap;
    input_state: Input_State;

    // Mouse selection drag. Motion only updates the mouse_x/y
    // globals (no event), so the loop polls them while dragging.
    dragging:    bool;
    drag_anchor: s64;
    // Mouse globals are logical points; pane viewports are
    // framebuffer pixels. Derived once from the create extent;
    // moving to a display with another scale makes it stale.
    mouse_scale: float = 1;
    last_mouse_x: float;
    last_mouse_y: float;
}

create_frame :: (extent: s32x2, title: string, pane: *Pane) -> Frame {
    frame: Frame;
    frame.window = create_window(extent, title);
    frame.swapchain = create_swapchain(frame.window);
    frame.renderer = init_renderer(frame.window, frame.swapchain);
    frame.root = New(Pane_Node);
    frame.root.pane = pane;
    frame.selected_pane = pane;
    frame.keymap = New(Keymap);
    framebuffer_extent := get_window_extent(frame.window);
    set_frame_viewport(*frame, framebuffer_extent);
    if extent.x > 0 {
        frame.mouse_scale = cast(float) framebuffer_extent.x / cast(float) extent.x;
    }
    return frame;
}

destroy_frame :: (frame: *Frame) {
    free_pane_tree(frame.root);
    frame.root = null;
    deinit_keymap(frame.keymap);
    free(frame.keymap);
    deinit_renderer(*frame.renderer);
    destroy_swapchain(frame.swapchain);
    destroy_window(frame.window);
}

// Free the tree nodes only; panes belong to the Editor.
free_pane_tree :: (node: *Pane_Node) {
    if node == null return;
    free_pane_tree(node.first);
    free_pane_tree(node.second);
    free(node);
}

// Record the framebuffer extent and lay the pane tree out in
// it, minus the bottom echo/minibuffer line.
set_frame_viewport :: (frame: *Frame, extent: u32x2) {
    frame.extent = extent;
    layout_panes(frame);
}

layout_panes :: (frame: *Frame) {
    if frame.root == null return;
    line_height := cast(s32) pane_line_height(frame.selected_pane);
    height := cast(s32) frame.extent.y - line_height;
    if height < 0 height = 0;
    layout_node(frame.root, .{
        x = 0, y = 0,
        width = cast(s32) frame.extent.x, height = height,
    });
}

layout_node :: (node: *Pane_Node, rect: Pane_Rect) {
    node.rect = rect;
    if node.pane != null {
        node.pane.origin = .{
            cast(u32) max(rect.x, 0),
            cast(u32) max(rect.y, 0),
        };
        set_viewport(node.pane, .{
            cast(u32) max(rect.width, 0),
            cast(u32) max(rect.height, 0),
        });
        return;
    }

    if node.direction == .BELOW {
        available := max(rect.height - 1, 0);
        first_height := cast(s32) (cast(float) available * node.ratio);
        layout_node(node.first, .{
            x = rect.x, y = rect.y,
            width = rect.width, height = first_height,
        });
        layout_node(node.second, .{
            x = rect.x, y = rect.y + first_height + 1,
            width = rect.width,
            height = available - first_height,
        });
    } else {
        available := max(rect.width - 1, 0);
        first_width := cast(s32) (cast(float) available * node.ratio);
        layout_node(node.first, .{
            x = rect.x, y = rect.y,
            width = first_width, height = rect.height,
        });
        layout_node(node.second, .{
            x = rect.x + first_width + 1, y = rect.y,
            width = available - first_width,
            height = rect.height,
        });
    }
}

// The separator rect of an internal node, for drawing.
separator_rect :: (node: *Pane_Node) -> Pane_Rect {
    if node.direction == .BELOW {
        return .{
            x = node.rect.x,
            y = node.first.rect.y + node.first.rect.height,
            width = node.rect.width, height = 1,
        };
    }
    return .{
        x = node.first.rect.x + node.first.rect.width,
        y = node.rect.y,
        width = 1, height = node.rect.height,
    };
}

// All leaf panes in tree order (the order other_pane
// cycles). Temp; the caller holds the auto_release_temp scope.
frame_panes :: (frame: *Frame) -> [] *Pane {
    result: [..] *Pane;
    result.allocator = temp;
    collect_panes(frame.root, *result);
    return result;
}

collect_panes :: (node: *Pane_Node, result: *[..] *Pane) {
    if node == null return;
    if node.pane != null {
        array_add(result, node.pane);
        return;
    }
    collect_panes(node.first, result);
    collect_panes(node.second, result);
}

// The leaf node showing pane, or null.
find_pane_node :: (node: *Pane_Node, pane: *Pane) -> *Pane_Node {
    if node == null return null;
    if node.pane == pane return node;
    found := find_pane_node(node.first, pane);
    if found != null return found;
    return find_pane_node(node.second, pane);
}

// The pane under a framebuffer point, or null outside every
// pane (echo area, separator).
pane_at_point :: (frame: *Frame, x: float, y: float) -> *Pane {
    return pane_at_point_in(frame.root, x, y);
}

pane_at_point_in :: (node: *Pane_Node, x: float, y: float) -> *Pane {
    if node == null return null;
    if node.pane != null {
        rect := node.rect;
        if x >= xx rect.x && x < xx (rect.x + rect.width) &&
           y >= xx rect.y && y < xx (rect.y + rect.height) {
            return node.pane;
        }
        return null;
    }
    found := pane_at_point_in(node.first, x, y);
    if found != null return found;
    return pane_at_point_in(node.second, x, y);
}

// Select pane in this frame and mirror it into the editor,
// so commands act on it.
select_pane :: (editor: *Editor, frame: *Frame, pane: *Pane) {
    frame.selected_pane = pane;
    editor.current_pane = pane;
    editor.current_frame = frame;
    editor.current_frame_keymap = frame.keymap;
}

// Separator rects of every internal node. Temp; the caller
// holds the auto_release_temp scope.
separator_rects :: (frame: *Frame) -> [] Pane_Rect {
    result: [..] Pane_Rect;
    result.allocator = temp;
    collect_separators(frame.root, *result);
    return result;
}

collect_separators :: (node: *Pane_Node, result: *[..] Pane_Rect) {
    if node == null || node.pane != null return;
    array_add(result, separator_rect(node));
    collect_separators(node.first, result);
    collect_separators(node.second, result);
}
