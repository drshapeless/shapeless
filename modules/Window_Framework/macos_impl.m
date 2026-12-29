#import <Cocoa/Cocoa.h>
#import <Appkit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#include <common.h>
#include <string.h>
#include <stdlib.h>

typedef NS_ENUM (u32, Key_Code) {
    KEY_UNKNOWN = 0,

    // Control
    KEY_BACKSPACE = 8,
    KEY_TAB       = 9,
    KEY_ENTER     = 13,
    KEY_ESCAPE    = 27,
    KEY_SPACE     = 32,

    // Digits
    KEY_0 = '0', KEY_1 = '1', KEY_2 = '2', KEY_3 = '3', KEY_4 = '4',
    KEY_5 = '5', KEY_6 = '6', KEY_7 = '7', KEY_8 = '8', KEY_9 = '9',

    // Letters
    KEY_A = 'A', KEY_B = 'B', KEY_C = 'C', KEY_D = 'D', KEY_E = 'E',
    KEY_F = 'F', KEY_G = 'G', KEY_H = 'H', KEY_I = 'I', KEY_J = 'J',
    KEY_K = 'K', KEY_L = 'L', KEY_M = 'M', KEY_N = 'N', KEY_O = 'O',
    KEY_P = 'P', KEY_Q = 'Q', KEY_R = 'R', KEY_S = 'S', KEY_T = 'T',
    KEY_U = 'U', KEY_V = 'V', KEY_W = 'W', KEY_X = 'X', KEY_Y = 'Y', KEY_Z = 'Z',

    // Physical punctuation
    KEY_MINUS         = '-',
    KEY_EQUALS        = '=',
    KEY_LEFT_BRACKET  = '[',
    KEY_RIGHT_BRACKET = ']',
    KEY_BACKSLASH     = '\\',
    KEY_SEMICOLON     = ';',
    KEY_SINGLE_QUOTE  = '\'',
    KEY_COMMA         = ',',
    KEY_PERIOD        = '.',
    KEY_SLASH         = '/',
    KEY_BACKTICK      = '`',

    // Non-ASCII keys
    KEY_LEFT = 128,
    KEY_RIGHT,
    KEY_UP,
    KEY_DOWN,

    KEY_INSERT,
    KEY_DELETE,
    KEY_HOME,
    KEY_END,
    KEY_PAGE_UP,
    KEY_PAGE_DOWN,

    KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6,
    KEY_F7, KEY_F8, KEY_F9, KEY_F10, KEY_F11, KEY_F12,

    KEY_LEFT_SHIFT,
    KEY_RIGHT_SHIFT,
    KEY_LEFT_CONTROL,
    KEY_RIGHT_CONTROL,
    KEY_LEFT_ALT,
    KEY_RIGHT_ALT,
    KEY_LEFT_SUPER,
    KEY_RIGHT_SUPER,

    // Mouse buttons
    KEY_MOUSE_LEFT,      // button 0
    KEY_MOUSE_RIGHT,     // button 1
    KEY_MOUSE_MIDDLE,    // button 2
    KEY_MOUSE_BUTTON_4,  // button 3
    KEY_MOUSE_BUTTON_5,  // button 4
};

typedef NS_ENUM(u32, Event_Kind) {
    EVENT_KIND_NONE = 0,
    EVENT_KIND_QUIT,
    EVENT_KIND_WINDOW,
    EVENT_KIND_KEYBOARD,
    EVENT_KIND_MOUSE,
    EVENT_KIND_MOUSE_SCROLL,
    EVENT_KIND_TEXT,
    EVENT_KIND_TEXT_PREEDIT,
};

typedef NS_ENUM(u8, Modifier_Flags) {
    MOD_SHIFT   = 1 << 0,
    MOD_CONTROL = 1 << 1,
    MOD_ALT     = 1 << 2,
    MOD_CMD     = 1 << 3,
    MOD_META    = MOD_CMD,
};

// Values must match Cursor_Shape in module.jai.
typedef NS_ENUM(u32, Cursor_Shape) {
    CURSOR_DEFAULT = 0,
    CURSOR_TEXT,
    CURSOR_POINTER,
    CURSOR_RESIZE_HORIZONTAL,
    CURSOR_RESIZE_VERTICAL,
    CURSOR_RESIZE_DIAGONAL_1, // nwse
    CURSOR_RESIZE_DIAGONAL_2, // nesw
    CURSOR_MOVE,
    CURSOR_NOT_ALLOWED,
    CURSOR_WAIT,
    CURSOR_CROSSHAIR,
    CURSOR_HIDDEN,
};

typedef NS_ENUM(u8, Window_Event_Type) {
    WINDOW_EVENT_UNINITIALIZED = 0,
    WINDOW_EVENT_GAINED_FOCUS,
    WINDOW_EVENT_LOST_FOCUS,
    WINDOW_EVENT_MOVED_TO_BACKGROUND,
    WINDOW_EVENT_MOVED_TO_FOREGROUND,
    WINDOW_EVENT_CLOSE,
};

// Layout must match Jai Event in module.jai: natural alignment,
// window at offset 16, text_buffer at offset 40, size 128. Do
// not pack -- Jai aligns the s64, and a packed mirror silently
// shifts window/scroll/text.
// Window is an index into the framework arrays, -1 invalid.
// Text is inline in the fixed buffer (EVENT_TEXT_BUFFER_SIZE
// in module.jai); longer text is split into several events at
// UTF-8 boundaries by queue_text_event below.
#define EVENT_TEXT_BUFFER_SIZE 64
typedef struct Event {
    Event_Kind         kind;

    Key_Code           key_code;
    bool               key_pressed;
    bool               is_repeat;
    Modifier_Flags     modifier_flags;
    bool               text_continuation;

    Window_Event_Type  window_event_type;
    s64                window;
    Vector2            scroll;
    Vector2            mouse_position;
    u8                 text_buffer[EVENT_TEXT_BUFFER_SIZE];
    s32                text_count;
    s32                preedit_cursor_begin;
    s32                preedit_cursor_end;
    s32                text_delete_before;
    s32                text_delete_after;
} Event;

static Key_Code to_key_code(unsigned short kc) {
    switch (kc) {
        // Letters
        case 0:  return KEY_A;
        case 1:  return KEY_S;
        case 2:  return KEY_D;
        case 3:  return KEY_F;
        case 4:  return KEY_H;
        case 5:  return KEY_G;
        case 6:  return KEY_Z;
        case 7:  return KEY_X;
        case 8:  return KEY_C;
        case 9:  return KEY_V;
        case 11: return KEY_B;
        case 12: return KEY_Q;
        case 13: return KEY_W;
        case 14: return KEY_E;
        case 15: return KEY_R;
        case 16: return KEY_Y;
        case 17: return KEY_T;
        case 31: return KEY_O;
        case 32: return KEY_U;
        case 34: return KEY_I;
        case 35: return KEY_P;
        case 37: return KEY_L;
        case 38: return KEY_J;
        case 40: return KEY_K;
        case 45: return KEY_N;
        case 46: return KEY_M;

        // Numbers
        case 18: return KEY_1;
        case 19: return KEY_2;
        case 20: return KEY_3;
        case 21: return KEY_4;
        case 23: return KEY_5;
        case 22: return KEY_6;
        case 26: return KEY_7;
        case 28: return KEY_8;
        case 25: return KEY_9;
        case 29: return KEY_0;

        // Punctuation & symbols
        case 27: return KEY_MINUS;          // -
        case 24: return KEY_EQUALS;         // =
        case 33: return KEY_LEFT_BRACKET;   // [
        case 30: return KEY_RIGHT_BRACKET;  // ]
        case 42: return KEY_BACKSLASH;      // \
        case 41: return KEY_SEMICOLON;      // ;
        case 39: return KEY_SINGLE_QUOTE;   // '
        case 43: return KEY_COMMA;          // ,
        case 47: return KEY_PERIOD;         // .
        case 44: return KEY_SLASH;          // /
        case 50: return KEY_BACKTICK;       // `

        // Special keys
        case 36: return KEY_ENTER;
        case 48: return KEY_TAB;
        case 49: return KEY_SPACE;
        case 51: return KEY_BACKSPACE;
        case 53: return KEY_ESCAPE;

        // Arrows
        case 123: return KEY_LEFT;
        case 124: return KEY_RIGHT;
        case 125: return KEY_DOWN;
        case 126: return KEY_UP;

        // Navigation
        case 114: return KEY_INSERT;
        case 117: return KEY_DELETE;
        case 115: return KEY_HOME;
        case 119: return KEY_END;
        case 116: return KEY_PAGE_UP;
        case 121: return KEY_PAGE_DOWN;

        // Function keys
        case 122: return KEY_F1;
        case 120: return KEY_F2;
        case 99:  return KEY_F3;
        case 118: return KEY_F4;
        case 96:  return KEY_F5;
        case 97:  return KEY_F6;
        case 98:  return KEY_F7;
        case 100: return KEY_F8;
        case 101: return KEY_F9;
        case 109: return KEY_F10;
        case 103: return KEY_F11;
        case 111: return KEY_F12;

        // Modifiers
        case 56:  return KEY_LEFT_SHIFT;
        case 60:  return KEY_RIGHT_SHIFT;
        case 59:  return KEY_LEFT_CONTROL;
        case 62:  return KEY_RIGHT_CONTROL;
        case 58:  return KEY_LEFT_ALT;
        case 61:  return KEY_RIGHT_ALT;
        case 55:  return KEY_LEFT_SUPER;    // Left Cmd
        case 54:  return KEY_RIGHT_SUPER;   // Right Cmd

        default:
            return KEY_UNKNOWN;
    }
}

static Key_Code mouse_button_to_key_code(NSInteger buttonNumber) {
    switch (buttonNumber) {
        case 0:  return KEY_MOUSE_LEFT;
        case 1:  return KEY_MOUSE_RIGHT;
        case 2:  return KEY_MOUSE_MIDDLE;
        case 3:  return KEY_MOUSE_BUTTON_4;
        case 4:  return KEY_MOUSE_BUTTON_5;
        default: return KEY_UNKNOWN;
    }
}

static Modifier_Flags to_modifier_flags(NSEventModifierFlags flags) {
    Modifier_Flags m = 0;
    if (flags & NSEventModifierFlagShift)   m |= MOD_SHIFT;
    if (flags & NSEventModifierFlagControl) m |= MOD_CONTROL;
    if (flags & NSEventModifierFlagOption)  m |= MOD_ALT;
    if (flags & NSEventModifierFlagCommand) m |= MOD_CMD;
    return m;
}

@interface App_Delegate : NSObject <NSApplicationDelegate>

@end

typedef struct Macos_Context {
    NSApplication *app;
    id<MTLDevice> device;
    void         (*add_event)(Event);
    void         (*set_window_extent)(s64, s32, s32);
    void         (*set_window_scale)(s64, float);
    void         (*set_window_position)(s64, s32, s32);
    void         (*set_mouse_position)(s64, float, float, float, float);
} Macos_Context;

Macos_Context macos_window_framework_context;

// Pointer position in logical points, top-left origin,
// relative to the view's window. Fills the event fields and
// records the per-window position state for polling callers.
static void fill_mouse_position(NSView *view, Event *e, NSEvent *event,
                                float delta_x, float delta_y) {
    NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
    e->mouse_position.x = (float)p.x;
    e->mouse_position.y = (float)(view.bounds.size.height - p.y);
    macos_window_framework_context.set_mouse_position(e->window, e->mouse_position.x, e->mouse_position.y,
                                                      delta_x, delta_y);
}


// Queue a TEXT or TEXT_PREEDIT event, copying the UTF-8 into
// the fixed inline buffer. Text longer than the buffer is
// split into several events at UTF-8 boundaries; preedit
// chunks after the first carry text_continuation. The cursor
// range is reported, chunk-local, only on the chunk that
// contains it whole; other chunks get -1/-1, as does an
// inverted range (end before begin). Empty/nil text
// queues one empty event (empty TEXT_PREEDIT ends a
// composition). Cursor byte range is -1/-1 when the IME
// gives none; the delete counts are always 0 on macOS (no
// surrounding-text deletion in NSTextInputClient).
static void queue_text_event(s64 window_index, Event_Kind kind, NSString *text,
                             s32 cursor_begin, s32 cursor_end) {
    const u8 *data = NULL;
    s64 count = 0;
    if (text) {
        count = (s64)[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (count) data = (const u8 *)[text UTF8String];
    }
    s64 offset = 0;
    bool first = true;
    for (;;) {
        s64 chunk = count - offset;
        if (chunk > EVENT_TEXT_BUFFER_SIZE) chunk = EVENT_TEXT_BUFFER_SIZE;
        while (chunk > 0 && offset + chunk < count &&
               (data[offset + chunk] & 0xC0) == 0x80)
            chunk -= 1;
        if (chunk == 0 && offset < count) {
            // Invalid UTF-8 (all continuation bytes): take a
            // full buffer rather than stall.
            chunk = count - offset;
            if (chunk > EVENT_TEXT_BUFFER_SIZE) chunk = EVENT_TEXT_BUFFER_SIZE;
        }
        Event e = {0};
        e.kind = kind;
        e.window = window_index;
        e.text_continuation = !first && kind == EVENT_KIND_TEXT_PREEDIT;
        if (chunk) memcpy(e.text_buffer, data + offset, (size_t)chunk);
        e.text_count = (s32)chunk;
        e.preedit_cursor_begin = -1;
        e.preedit_cursor_end = -1;
        // A cursor exactly on a chunk boundary belongs to
        // the next chunk, except at the end of the text.
        if (cursor_begin >= 0 && cursor_end >= cursor_begin &&
            (s64)cursor_begin >= offset &&
            (s64)cursor_end <= offset + chunk &&
            !((s64)cursor_begin == offset + chunk && offset + chunk < count)) {
            e.preedit_cursor_begin = (s32)((s64)cursor_begin - offset);
            e.preedit_cursor_end   = (s32)((s64)cursor_end - offset);
        }
        macos_window_framework_context.add_event(e);
        offset += chunk;
        first = false;
        if (offset >= count) break;
    }
}

// insertText:/setMarkedText: hand us NSString or
// NSAttributedString depending on the input method.
static NSString *plain_string(id value) {
    if ([value isKindOfClass:[NSAttributedString class]])
        return [(NSAttributedString *)value string];
    if ([value isKindOfClass:[NSString class]])
        return (NSString *)value;
    return nil;
}

@interface Window_Delegate : NSObject <NSWindowDelegate>
@property (nonatomic, assign) NSWindow *nswindow;
@property (nonatomic, assign) s64 window_index;
@end

@implementation App_Delegate

// Quit menu item (Cmd-Q) target. Queue the app QUIT event
// instead of terminating, so the main loop runs its teardown.
- (void)quit:(id)sender {
    Event e = {0};
    e.kind = EVENT_KIND_QUIT;
    e.window = -1;
    macos_window_framework_context.add_event(e);
}

// Close Window menu item (Cmd-W) target. Queue the same event
// the close button queues in windowShouldClose: WINDOW/CLOSE
// with the key window's index. Not QUIT -- closing one of
// several windows must not end the app; main loop decides.
- (void)close_window:(id)sender {
    NSWindow *key_window = [NSApp keyWindow];
    if (!key_window) return;
    Window_Delegate *delegate = (Window_Delegate *)key_window.delegate;
    if (!delegate) return;
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_CLOSE;
    e.window = delegate.window_index;
    macos_window_framework_context.add_event(e);
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    [self quit:sender];
    return NSTerminateCancel;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return NO;
}

@end

@implementation Window_Delegate
- (void)windowDidBecomeKey:(NSNotification *)notification {
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_GAINED_FOCUS;
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

- (void)windowDidResignKey:(NSNotification *)notification {
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_LOST_FOCUS;
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

- (void)windowDidMiniaturize:(NSNotification *)notification {
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_MOVED_TO_BACKGROUND;
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

- (void)windowDidDeminiaturize:(NSNotification *)notification {
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_MOVED_TO_FOREGROUND;
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    Event e = {0};
    e.kind = EVENT_KIND_WINDOW;
    e.window_event_type = WINDOW_EVENT_CLOSE;
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
    return NO;
}

- (void)windowDidResize:(NSNotification *)notification {
    NSWindow *nswindow = self.nswindow;
    NSRect content = [nswindow contentRectForFrameRect:nswindow.frame];
    CGFloat scale = nswindow.backingScaleFactor;

    int fb_w = (int)(content.size.width  * scale);
    int fb_h = (int)(content.size.height * scale);

    // I am sure that the layer must be CAMetalLayer.
    NSView *view = nswindow.contentView;
    CAMetalLayer *layer = (CAMetalLayer *)view.layer;
    layer.drawableSize = CGSizeMake(fb_w, fb_h);

    // App-facing extent is logical points; drawableSize above
    // is the pixel extent. Scale first: a backing-scale change
    // sets the resized flag even at the same logical size.
    macos_window_framework_context.set_window_scale(self.window_index, (float)scale);
    macos_window_framework_context.set_window_extent(self.window_index,
                                                     (s32)content.size.width,
                                                     (s32)content.size.height);
}

// Moving the window to a display with a different backing scale
// does not resize it in points, so windowDidResize never fires:
// without this, contentsScale/drawableSize stay at the old scale
// and no resize record reaches the renderer.
- (void)windowDidChangeBackingProperties:(NSNotification *)notification {
    CAMetalLayer *layer = (CAMetalLayer *)self.nswindow.contentView.layer;
    layer.contentsScale = self.nswindow.backingScaleFactor;
    [self windowDidResize:notification];
}

- (void)windowDidMove:(NSNotification *)notification {
    NSWindow *nsw = self.nswindow;
    NSRect frame = nsw.frame;   // bottom-left origin, screen coords

    macos_window_framework_context.set_window_position(self.window_index, (s32)frame.origin.x, (s32)frame.origin.y);
}

@end

// NSCursor for a Cursor_Shape. Diagonal resize has no public
// NSCursor; the private selectors below are what AppKit
// itself uses for window corner resize, guarded so a macOS
// without them falls back to the arrow. WAIT likewise has
// no public cursor (spinning wait is system-only): arrow.
// HIDDEN is a transparent 1x1 cursor, not [NSCursor hide]:
// hide/unhide is a global counter, easy to unbalance across
// windows; a cursor rect restores itself on exit.
static NSCursor *ns_cursor_for_shape(Cursor_Shape shape) {
    switch (shape) {
        case CURSOR_TEXT:              return [NSCursor IBeamCursor];
        case CURSOR_POINTER:           return [NSCursor pointingHandCursor];
        case CURSOR_RESIZE_HORIZONTAL: return [NSCursor resizeLeftRightCursor];
        case CURSOR_RESIZE_VERTICAL:   return [NSCursor resizeUpDownCursor];
        case CURSOR_RESIZE_DIAGONAL_1: {
            SEL sel = NSSelectorFromString(
                @"_windowResizeNorthWestSouthEastCursor");
            if ([NSCursor respondsToSelector:sel])
                return [NSCursor performSelector:sel];
            return [NSCursor arrowCursor];
        }
        case CURSOR_RESIZE_DIAGONAL_2: {
            SEL sel = NSSelectorFromString(
                @"_windowResizeNorthEastSouthWestCursor");
            if ([NSCursor respondsToSelector:sel])
                return [NSCursor performSelector:sel];
            return [NSCursor arrowCursor];
        }
        case CURSOR_MOVE:        return [NSCursor openHandCursor];
        case CURSOR_NOT_ALLOWED: return [NSCursor operationNotAllowedCursor];
        case CURSOR_CROSSHAIR:   return [NSCursor crosshairCursor];
        case CURSOR_HIDDEN: {
            static NSCursor *hidden_cursor;
            if (!hidden_cursor) {
                NSImage *image = [[NSImage alloc]
                    initWithSize:NSMakeSize(1, 1)];
                hidden_cursor = [[NSCursor alloc]
                    initWithImage:image hotSpot:NSZeroPoint];
                [image release];
            }
            return hidden_cursor;
        }
        case CURSOR_WAIT:
        case CURSOR_DEFAULT:
        default:                 return [NSCursor arrowCursor];
    }
}

@interface Content_View: NSView <NSTextInputClient>;
// Not `window`: NSView already has a readonly `window` property,
// so a same-named property gets no synthesized setter and
// assignment throws unrecognized selector setWindow:.
@property (nonatomic, assign) s64 window_index;
// IME routing on/off, default YES (set in create_window).
// Off: keyDown queues KEYBOARD only, no interpretKeyEvents:.
@property (nonatomic, assign) BOOL text_input_enabled;
// Pointer shape over this view (set_cursor_shape);
// resetCursorRects turns it into a cursor rect.
@property (nonatomic, assign) Cursor_Shape cursor_shape;
// Caret rect in logical points, top-left origin, view-relative
// (set_text_input_rect). firstRectForCharacterRange: flips it
// to AppKit's bottom-left view/window/screen coordinates.
@property (nonatomic, assign) NSRect caret_rect;
// Composition in progress, nil when none. Retained: non-ARC.
@property (nonatomic, retain) NSString *marked_text;
// Set by insertText:/setMarkedText:/unmarkText while
// keyDown: is inside interpretKeyEvents:, telling keyDown:
// the input method consumed the key, so no KEYBOARD press
// is queued for it.
@property (nonatomic, assign) BOOL ime_consumed_key;
// Key codes whose press was consumed that way and whose
// release has not arrived yet; keyUp: suppresses the
// matching release. Retained: non-ARC.
@property (nonatomic, retain) NSMutableIndexSet *suppressed_key_codes;
@end

@implementation Content_View
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView      { return YES; }

// Cursor rects: AppKit applies the cursor while the pointer
// is over the view and restores the arrow outside it, no
// tracking area or mouseMoved handling needed.
// set_cursor_shape invalidates the rects to re-ask.
- (void)resetCursorRects {
    [self addCursorRect:self.bounds
                 cursor:ns_cursor_for_shape(self.cursor_shape)];
}

- (void)dealloc {
    [_marked_text release];
    [_suppressed_key_codes release];
    [super dealloc];
}

- (void)keyDown:(NSEvent *)event {
    // Route through the input method first so composition
    // works: interpretKeyEvents: calls insertText:/
    // setMarkedText:/doCommandBySelector: below,
    // synchronously. If insertText:/setMarkedText: (or an
    // unmarkText ending a composition) fired, the input
    // method consumed the key -- plain typing, Enter/Space
    // committing a candidate, Backspace shrinking the
    // composition, Escape cancelling it, a dead key -- and
    // no KEYBOARD press is queued; the key code is
    // remembered so keyUp: suppresses the matching release.
    // Key repeat re-enters here per repeat, so a held key is
    // consumed (or not) repeat by repeat. If only
    // doCommandBySelector: fired, or nothing did (arrows,
    // plain Backspace/Enter/Escape), the KEYBOARD press is
    // queued as before.
    // Cmd/Ctrl chords are commands, not text: skip routing
    // so they cannot insert or beep. Option stays routed
    // (dead keys, special characters).
    if (self.text_input_enabled &&
        !(event.modifierFlags & (NSEventModifierFlagCommand |
                                 NSEventModifierFlagControl))) {
        self.ime_consumed_key = NO;
        [self interpretKeyEvents:@[event]];
        if (self.ime_consumed_key) {
            if (!self.suppressed_key_codes)
                self.suppressed_key_codes = [NSMutableIndexSet indexSet];
            [self.suppressed_key_codes addIndex:event.keyCode];
            return;
        }
    }

    // A press is being queued for a key code whose earlier
    // press was consumed (held Backspace: repeats shrink
    // the composition, then start deleting): its release
    // must not be suppressed, or press/release unbalance.
    [self.suppressed_key_codes removeIndex:event.keyCode];

    Event e = {0};
    e.kind = EVENT_KIND_KEYBOARD;
    e.key_code = to_key_code(event.keyCode);
    e.key_pressed = true;
    e.is_repeat = event.isARepeat;
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

// NSTextInputClient. There is no document model on this side:
// selectedRange/attributedSubstring report nothing, and
// replacementRange is ignored -- the editor owns the buffer
// and applies TEXT at its caret, replacing any preedit.

- (void)insertText:(id)value replacementRange:(NSRange)replacement_range {
    self.ime_consumed_key = YES;
    BOOL was_marked = self.marked_text.length > 0;
    self.marked_text = nil;
    if (!self.text_input_enabled) return;
    NSString *text = plain_string(value);
    if (text.length > 0) {
        // Committed text ends the composition by itself; no
        // empty TEXT_PREEDIT follows it.
        queue_text_event(self.window_index, EVENT_KIND_TEXT, text, -1, -1);
    } else if (was_marked) {
        // Empty commit: no empty TEXT, but the composition
        // ended, so say so.
        queue_text_event(self.window_index, EVENT_KIND_TEXT_PREEDIT, nil, -1, -1);
    }
}

- (void)setMarkedText:(id)value selectedRange:(NSRange)selected_range
     replacementRange:(NSRange)replacement_range {
    self.ime_consumed_key = YES;
    if (!self.text_input_enabled) {
        self.marked_text = nil;
        return;
    }
    NSString *text = plain_string(value);
    BOOL was_marked = self.marked_text.length > 0;
    self.marked_text = text.length > 0 ? text : nil;
    if (text.length == 0 && !was_marked) return;

    // selected_range is UTF-16 units inside the marked text;
    // the event carries the UTF-8 byte range. NSNotFound (or
    // no text) is -1/-1.
    s32 cursor_begin = -1, cursor_end = -1;
    if (text && selected_range.location != NSNotFound) {
        NSUInteger length = text.length;
        NSUInteger begin = selected_range.location < length
            ? selected_range.location : length;
        NSUInteger end = begin + selected_range.length < length
            ? begin + selected_range.length : length;
        cursor_begin = (s32)[[text substringToIndex:begin]
            lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        cursor_end = cursor_begin + (s32)[[text substringWithRange:
            NSMakeRange(begin, end - begin)]
            lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    }
    queue_text_event(self.window_index, EVENT_KIND_TEXT_PREEDIT, text,
                     cursor_begin, cursor_end);
}

- (void)unmarkText {
    BOOL was_marked = self.marked_text.length > 0;
    self.marked_text = nil;
    if (!was_marked) return;
    // Ending a composition consumes the key that caused it
    // (Escape cancelling), like setMarkedText: does.
    self.ime_consumed_key = YES;
    if (!self.text_input_enabled) return;
    queue_text_event(self.window_index, EVENT_KIND_TEXT_PREEDIT, nil, -1, -1);
}

- (BOOL)hasMarkedText {
    return self.marked_text.length > 0;
}

- (NSRange)markedRange {
    if (![self hasMarkedText]) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(0, self.marked_text.length);
}

- (NSRange)selectedRange {
    return NSMakeRange(NSNotFound, 0);
}

- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range
                                                actualRange:(NSRangePointer)actual_range {
    if (actual_range) *actual_range = NSMakeRange(NSNotFound, 0);
    return nil;
}

- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText {
    return @[];
}

- (NSUInteger)characterIndexForPoint:(NSPoint)point {
    return 0;
}

// Candidate window placement. caret_rect is logical points,
// top-left origin; flip y into this view's bottom-left
// coordinates, then convert view -> window -> screen, which
// is what AppKit expects back.
- (NSRect)firstRectForCharacterRange:(NSRange)range
                         actualRange:(NSRangePointer)actual_range {
    if (actual_range) *actual_range = range;
    NSRect rect = self.caret_rect;
    rect.origin.y = self.bounds.size.height - rect.origin.y - rect.size.height;
    rect = [self convertRect:rect toView:nil];
    if (self.window) rect = [self.window convertRectToScreen:rect];
    return rect;
}

// Arrows, delete, return, escape etc. land here via
// interpretKeyEvents:. A command does not consume the key:
// keyDown: queues the KEYBOARD press after interpret
// returns and the editor handles it; doing nothing here
// also stops the system beep for unhandled commands.
- (void)doCommandBySelector:(SEL)selector {
}

- (void)keyUp:(NSEvent *)event {
    // Release of a press the input method consumed: no
    // KEYBOARD press was queued, so queue no release.
    if ([self.suppressed_key_codes containsIndex:event.keyCode]) {
        [self.suppressed_key_codes removeIndex:event.keyCode];
        return;
    }
    Event e = {0};
    e.kind = EVENT_KIND_KEYBOARD;
    e.key_code = to_key_code(event.keyCode);
    e.key_pressed = false;
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    e.window = self.window_index;
    macos_window_framework_context.add_event(e);
}

- (void)flagsChanged:(NSEvent *)event {
    Event e = {0};
    e.kind = EVENT_KIND_KEYBOARD;
    e.key_code = to_key_code(event.keyCode);
    e.key_pressed = true;
    e.window = self.window_index;
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    NSUInteger flags = event.modifierFlags;
    switch (event.keyCode) {
    case 56: case 60: e.key_pressed = (flags & NSEventModifierFlagShift)   != 0; break;
    case 59: case 62: e.key_pressed = (flags & NSEventModifierFlagControl) != 0; break;
    case 58: case 61: e.key_pressed = (flags & NSEventModifierFlagOption)  != 0; break;
    case 55: case 54: e.key_pressed = (flags & NSEventModifierFlagCommand) != 0; break;
    default:          e.key_pressed = true; break;
    }
    macos_window_framework_context.add_event(e);
}

- (void)mouseDown:(NSEvent *)event {
    Event e = {0};
    e.kind = EVENT_KIND_MOUSE;
    e.key_pressed = true;
    e.key_code = mouse_button_to_key_code(event.buttonNumber);
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    e.window = self.window_index;
    fill_mouse_position(self, &e, event, 0, 0);
    macos_window_framework_context.add_event(e);
}

- (void)mouseUp:(NSEvent *)event {
    Event e = {0};
    e.kind = EVENT_KIND_MOUSE;
    e.key_pressed = false;
    e.key_code = mouse_button_to_key_code(event.buttonNumber);
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    e.window = self.window_index;
    fill_mouse_position(self, &e, event, 0, 0);
    macos_window_framework_context.add_event(e);
}

- (void)rightMouseDown:(NSEvent *)event { [self mouseDown:event]; }
- (void)rightMouseUp:(NSEvent *)event   { [self mouseUp:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self mouseDown:event]; }
- (void)otherMouseUp:(NSEvent *)event   { [self mouseUp:event]; }

// Motion queues no event: it only updates the per-window
// position state. A drag polls that state while the main
// loop switches from wait to poll.
- (void)mouseMoved:(NSEvent *)event {
    Event e = {0};
    e.window = self.window_index;
    fill_mouse_position(self, &e, event,
                        (float)event.deltaX, -(float)event.deltaY);
}

- (void)mouseDragged:(NSEvent *)event {
    [self mouseMoved:event];
}

- (void)rightMouseDragged:(NSEvent *)event {
    [self mouseMoved:event];
}

- (void)otherMouseDragged:(NSEvent *)event {
    [self mouseMoved:event];
}

- (void)scrollWheel:(NSEvent *)event {
    Event e = {0};
    e.kind = EVENT_KIND_MOUSE_SCROLL;
    e.window = self.window_index;
    // No negation: AppKit already folds the natural
    // scrolling preference into scrollingDelta, and its
    // sign is the module.jai convention -- positive y is
    // scroll down (wheel up), positive x scroll right.
    e.scroll.x = (float)event.scrollingDeltaX;
    e.scroll.y = (float)event.scrollingDeltaY;
    e.modifier_flags = to_modifier_flags(event.modifierFlags);
    fill_mouse_position(self, &e, event, 0, 0);
    macos_window_framework_context.add_event(e);
}
@end

void init_macos_window_framework() {
    NSApplication *app = [NSApplication sharedApplication];

    [app setActivationPolicy:NSApplicationActivationPolicyRegular];

    macos_window_framework_context.app = app;

    App_Delegate *app_delegate = [App_Delegate new];
    macos_window_framework_context.app.delegate = app_delegate;

    // App menu with Quit, so Cmd-Q works. The item targets the
    // app delegate, which queues a QUIT event (see quit:).
    NSString *app_name = [[NSProcessInfo processInfo] processName];
    NSMenu *menu = [NSMenu new];
    NSMenuItem *app_item = [NSMenuItem new];
    [menu addItem:app_item];
    NSMenu *app_menu = [[NSMenu alloc] initWithTitle:app_name];
    NSMenuItem *quit_item = [[NSMenuItem alloc]
        initWithTitle:[NSString stringWithFormat:@"Quit %@", app_name]
               action:@selector(quit:)
        keyEquivalent:@"q"];
    quit_item.target = app_delegate;
    [app_menu addItem:quit_item];
    [app_item setSubmenu:app_menu];

    // File menu with Close Window, so Cmd-W works. The item
    // targets the app delegate, which queues the close event
    // for the key window (see close_window:).
    NSMenuItem *file_item = [NSMenuItem new];
    [menu addItem:file_item];
    NSMenu *file_menu = [[NSMenu alloc] initWithTitle:@"File"];
    NSMenuItem *close_item = [[NSMenuItem alloc]
        initWithTitle:@"Close Window"
               action:@selector(close_window:)
        keyEquivalent:@"w"];
    close_item.target = app_delegate;
    [file_menu addItem:close_item];
    [file_item setSubmenu:file_menu];

    [app setMainMenu:menu];

    macos_window_framework_context.device = MTLCreateSystemDefaultDevice();
}

NSWindow *create_window(s32 width, s32 height, string title, s64 window_index) {
    NSRect rect = NSMakeRect(0, 0,
                                    (CGFloat)width, (CGFloat)height);

    NSWindowStyleMask style = NSWindowStyleMaskTitled
                            | NSWindowStyleMaskClosable
                            | NSWindowStyleMaskMiniaturizable
                            | NSWindowStyleMaskResizable;

    NSWindow *window = [[NSWindow alloc]
                               initWithContentRect:rect
                                         styleMask:style
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    NSString *nstitle = [[NSString alloc] initWithBytes:title.data
                                                 length:title.count
                                               encoding:NSUTF8StringEncoding];

    [window setTitle:nstitle];
    [nstitle release];

    [window setReleasedWhenClosed:NO];

    [window center];

    Window_Delegate *window_delegate = [Window_Delegate new];
    window_delegate.nswindow = window;
    window_delegate.window_index = window_index;

    Content_View *content_view = [[Content_View alloc] initWithFrame:rect];
    content_view.wantsLayer = YES;

    CAMetalLayer *metal_layer = [CAMetalLayer layer];
    metal_layer.device              = macos_window_framework_context.device;
    metal_layer.pixelFormat         = MTLPixelFormatBGRA8Unorm;
    metal_layer.framebufferOnly     = YES;
    metal_layer.contentsScale       = window.backingScaleFactor; // Retina / high-DPI
    metal_layer.drawableSize        = CGSizeMake(width * metal_layer.contentsScale,
                                                height * metal_layer.contentsScale);

    content_view.layer = metal_layer;
    content_view.window_index = window_index;
    content_view.text_input_enabled = YES;

    window.contentView = content_view;
    window.delegate = window_delegate;

    macos_window_framework_context.set_window_scale(window_index,
                                                     (float)window.backingScaleFactor);
    macos_window_framework_context.set_window_extent(window_index, width, height);

    [window makeKeyAndOrderFront:nil];
    window.acceptsMouseMovedEvents = YES;
    [NSApp activateIgnoringOtherApps:YES];

    return window;
}

void destroy_window(NSWindow *window) {
    if (window == nil) return;

    // Release the retained marked text (non-ARC); Content_View
    // dealloc releases it too, nil here makes that a no-op.
    if ([window.contentView isKindOfClass:[Content_View class]]) {
        ((Content_View *)window.contentView).marked_text = nil;
        ((Content_View *)window.contentView).suppressed_key_codes = nil;
    }

    // If we are using ARC, probably we don't need all these things.
    [window.contentView release];
    window.contentView = nil;
    [window.delegate release];
    window.delegate = nil;

    [window close];
    [window release];
}

// The first event waits until first_deadline; everything already
// queued after it is drained without blocking.
static void pump_events_until(NSDate *first_deadline) {
    @autoreleasepool {
        NSEvent *event = [macos_window_framework_context.app nextEventMatchingMask:NSEventMaskAny untilDate:first_deadline inMode:NSDefaultRunLoopMode dequeue:YES];
        while (event) {
            [macos_window_framework_context.app sendEvent:event];
            event = [macos_window_framework_context.app nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate distantPast] inMode:NSDefaultRunLoopMode dequeue:YES];
        }

        [macos_window_framework_context.app updateWindows];
    }
}

void pump_events() {
    pump_events_until([NSDate distantPast]);
}

// timeout_ms < 0 waits forever.
void wait_events(s64 timeout_ms) {
    NSDate *deadline = timeout_ms < 0
        ? [NSDate distantFuture]
        : [NSDate dateWithTimeIntervalSinceNow:(double)timeout_ms / 1000.0];
    pump_events_until(deadline);
}

// Text input (IME) controls, called from macos.jai with the
// NSWindow behind the window index. Returns true when
// disabling discarded an active composition; macos.jai then
// owes an empty TEXT_PREEDIT at the next pump. Nothing is
// queued here: this is called between pumps, and an event
// queued now would be cleared unseen by the next pump.
bool set_text_input_enabled(NSWindow *window, bool enabled) {
    if (!window) return false;
    if (![window.contentView isKindOfClass:[Content_View class]]) return false;
    Content_View *view = (Content_View *)window.contentView;
    view.text_input_enabled = enabled ? YES : NO;
    if (!enabled && view.marked_text.length > 0) {
        // Discard the composition. discardMarkedText may call
        // unmarkText, which queues nothing now that text
        // input is disabled; clear marked_text ourselves if
        // it did not. inputContext is nil when the view is
        // not first responder; messaging nil is a no-op and
        // the manual clear below still runs.
        [[view inputContext] discardMarkedText];
        view.marked_text = nil;
        return true;
    }
    return false;
}

void set_text_input_rect(NSWindow *window, float x, float y,
                         float width, float height) {
    if (!window) return;
    if (![window.contentView isKindOfClass:[Content_View class]]) return;
    Content_View *view = (Content_View *)window.contentView;
    view.caret_rect = NSMakeRect(x, y, width, height);
}

// Clipboard, NSPasteboard general pasteboard. Called from
// macos.jai; appended at the bottom like the other externs.
void set_clipboard_text(string text) {
    @autoreleasepool {
        // Build the string first: text that is not valid
        // UTF-8 gives nil, and the pasteboard stays
        // untouched instead of being cleared to nothing.
        NSString *string = [[NSString alloc]
            initWithBytes:text.data length:(NSUInteger)text.count
                 encoding:NSUTF8StringEncoding];
        if (!string) return;
        NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
        [pasteboard clearContents];
        [pasteboard setString:string forType:NSPasteboardTypeString];
        [string release];
    }
}

// Returns a view into a buffer owned here, valid until the
// next call; macos.jai copies it before returning to the
// caller. data is NULL when the pasteboard holds no string.
static char *clipboard_buffer;
static s64   clipboard_buffer_capacity;

string get_clipboard_text(void) {
    string result = {0, NULL};
    @autoreleasepool {
        NSString *string = [[NSPasteboard generalPasteboard]
            stringForType:NSPasteboardTypeString];
        if (!string) return result;
        // Length from the encoding, bytes copied with
        // getBytes: UTF8String + strlen would truncate at
        // an embedded NUL.
        s64 count = (s64)[string lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (count + 1 > clipboard_buffer_capacity) {
            free(clipboard_buffer);
            clipboard_buffer_capacity = count + 1;
            clipboard_buffer = malloc((size_t)clipboard_buffer_capacity);
            if (!clipboard_buffer) {
                clipboard_buffer_capacity = 0;
                return result;
            }
        }
        NSUInteger used = 0;
        BOOL copied = count == 0 || [string getBytes:clipboard_buffer
                             maxLength:(NSUInteger)count
                            usedLength:&used
                              encoding:NSUTF8StringEncoding
                               options:0
                                 range:NSMakeRange(0, string.length)
                        remainingRange:NULL];
        if (!copied || used != (NSUInteger)count) return result;
        clipboard_buffer[count] = 0;
        result.count = count;
        result.data = clipboard_buffer;
    }
    return result;
}

// Cursor shape, see module.jai. Stores the shape on the
// Content_View and invalidates its cursor rects so AppKit
// re-asks resetCursorRects; takes effect immediately if
// the pointer is already over the view.
void set_cursor_shape(NSWindow *window, Cursor_Shape shape) {
    if (![window.contentView isKindOfClass:[Content_View class]]) return;
    Content_View *view = (Content_View *)window.contentView;
    view.cursor_shape = shape;
    [window invalidateCursorRectsForView:view];
}

// Window title, see module.jai. Appended at the bottom
// like the other externs. Invalid UTF-8 leaves the
// current title untouched, matching set_clipboard_text.
void set_window_title(NSWindow *window, string title) {
    if (!window) return;
    @autoreleasepool {
        NSString *nstitle = [[NSString alloc]
            initWithBytes:title.data length:(NSUInteger)title.count
                 encoding:NSUTF8StringEncoding];
        if (!nstitle) return;
        [window setTitle:nstitle];
        [nstitle release];
    }
}
