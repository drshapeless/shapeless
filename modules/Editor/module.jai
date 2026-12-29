// Editor module. Depends on Font for shaping visual lines;
// drawing (draw.jai) and key handling (keymap.jai) live here.
// Most of the naming immitate Emacs behaviours.

// I am thinking of putting the editor into Jai context, so we don't
// have to pass the argument everytime. But it leads to a very
// difficult extension on languages other than Jai, or people don't
// have the editor source code.

// Editor owns buffers and panes; Frame (frame.jai) is the OS
// window presenting a pane, owned by the application.
Editor :: struct {
    // Despite the hate towards these pointers, it is currently to
    // best way to not break.
    buffers: [..] *Buffer;
    panes:   [..] *Pane;

    // The pane commands act on. Set by new_pane and by the
    // application when a frame gains focus.
    current_pane: *Pane;

    // Kill ring: one heap string, replaced on each kill/copy.
    kill_ring: string;

    // Default Emacs bindings. A frame overrides individual keys
    // with its own keymap; lookup falls back to these.
    global_keymap: Keymap;

    // The keymap of the frame commands act in, for
    // local_set_key. Set by the application alongside
    // current_pane when a frame gains focus; may be null.
    current_frame_keymap: *Keymap;

    // The frame commands act in, for window commands reached
    // through M-x (key/mouse events carry their frame in the
    // command context). Set alongside current_pane.
    current_frame: *Frame;

    // Prompt state and the echo-area message (minibuffer.jai).
    minibuffer: Minibuffer;
    message:    string; // heap, owned
}

init :: (using editor: *Editor) {
    init_interactive_commands();
    init_global_keymap(editor);
}

deinit :: (using editor: *Editor) {
    for panes {
        deinit(it);
        free(it);
    }
    array_free(panes);

    for buffers {
        deinit(it);
        free(it);
    }
    array_free(buffers);

    if kill_ring.data free(kill_ring.data);
    deinit_keymap(*global_keymap);
    deinit_minibuffer(editor);
}

new_buffer :: (using editor: *Editor, buffer_name: string) -> *Buffer {
    buffer := New(Buffer);
    buffer.name = buffer_name;
    init(buffer, GAP_GROW_SIZE);
    array_add(*buffers, buffer);

    return buffer;
}

// A new pane viewing the named buffer, or null when there is no such
// buffer. The caller sets viewport and font size.
new_pane :: (using editor: *Editor, buffer_name: string) -> *Pane {
    buffer := find_buffer(editor, buffer_name);
    if buffer == null {
        return null;
    }

    pane := New(Pane);
    init(pane, buffer);
    array_add(*panes, pane);
    current_pane = pane;
    return pane;
}

find_buffer :: (using editor: *Editor, buffer_name: string) -> *Buffer {
    for buffers {
        if it.name == buffer_name return it;
    }

    return null;
}

#load "buffer.jai";
#load "pane.jai";
#load "keymap.jai";
#load "minibuffer.jai";
#load "file_operation.jai";
#load "navigation.jai";
#load "frame.jai";
#load "mouse.jai";
#load "pane_commands.jai";
#load "multiple_cursors.jai";
#load "draw.jai";
#import "Basic";
#import "Hash_Table";
#import "Common";
#import "Font";
#import "Window_Framework";
#import "GPU";
#import "Renderer";
#import "Math";

#scope_file
#load "gap.jai";
#import "File";
#import "Flat_Pool";
