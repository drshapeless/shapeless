// Generates the Wayland client binding from protocol XML, the
// Jai equivalent of wayland-scanner client-header + private-code.
// Run inside this directory: jai generate.jai -import_dir ..
// (import_dir must include modules, for the XML module).

AT_COMPILE_TIME :: true;

WAYLAND_XML    :: "/usr/share/wayland/wayland.xml";
XDG_SHELL_XML  :: "/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml";
TEXT_INPUT_XML :: "/usr/share/wayland-protocols/unstable/text-input/text-input-unstable-v3.xml";
CURSOR_SHAPE_XML :: "/usr/share/wayland-protocols/staging/cursor-shape/cursor-shape-v1.xml";

Protocol_Arg :: struct {
    name:      string;
    type:      string; // int uint fixed string object new_id array fd
    iface: string; // for object/new_id, may be empty
    allow_null: bool;
}

Protocol_Message :: struct {
    name:       string;
    since:      string;
    destructor: bool;
    args:       [..] Protocol_Arg;
}

Protocol_Enum_Entry :: struct {
    name:  string;
    value: string;
}

Protocol_Enum :: struct {
    name:     string;
    bitfield: bool;
    entries:  [..] Protocol_Enum_Entry;
}

Protocol_Interface :: struct {
    name:     string;
    version:  string;
    requests: [..] Protocol_Message;
    events:   [..] Protocol_Message;
    enums:    [..] Protocol_Enum;
}

generate :: (xml_path: string, out_path: string) {
    begin := current_time_monotonic();

    ok, xml := parse_xml(read_entire_file(xml_path));
    assert(ok, "failed to parse %", xml_path);

    xml_parse_time := current_time_monotonic();
    log("Finished parsing % in % seconds", xml_path, to_float64_seconds(xml_parse_time - begin));

    interfaces: [..] Protocol_Interface;
    protocol_name := "";

    for xml {
        if it.kind != .ELEMENT || it.name != "protocol" continue;
        _, protocol_name = find_attribute(xml, it_index, "name");

        xml.i = it_index;
        for node, node_index: xml {
            if node.kind != .ELEMENT || node.name != "interface" continue;
            array_add(*interfaces, parse_interface(*xml, node_index));
        }
    }

    sb: String_Builder;
    init_sb: String_Builder;
    print_to_builder(*sb, "// Generated from % by generate.jai. Do not edit.\n\n", xml_path);

    for * interfaces emit_interface(*sb, *init_sb, it);

    // Interface globals are filled here, not by initializer:
    // types arrays point at interface globals whose methods point
    // back at the types arrays, which Jai rejects as a cycle.
    print_to_builder(*sb, "init_%_interfaces :: () {\n", protocol_name);
    append(*sb, builder_to_string(*init_sb));
    append(*sb, "}\n");

    generation_time := current_time_monotonic();
    log("Finished generation in % seconds", to_float64_seconds(generation_time - xml_parse_time));

    write_entire_file(out_path, builder_to_string(*sb));

    end_time := current_time_monotonic();
    log("Finished writing to file in % seconds", to_float64_seconds(end_time - generation_time));
    log("% generated in % seconds (% interfaces)", out_path, to_float64_seconds(end_time - begin), interfaces.count);
}

parse_interface :: (xml: *XML, index: s64) -> Protocol_Interface {
    result: Protocol_Interface;
    _, result.name    = find_attribute(xml.*, index, "name");
    _, result.version = find_attribute(xml.*, index, "version");

    xml.i = index;
    for node, node_index: xml.* {
        if node.kind != .ELEMENT continue;
        if node.name == {
        case "request"; array_add(*result.requests, parse_message(xml, node_index));
        case "event";   array_add(*result.events,   parse_message(xml, node_index));
        case "enum";    array_add(*result.enums,    parse_enum(xml, node_index));
        }
    }
    return result;
}

parse_message :: (xml: *XML, index: s64) -> Protocol_Message {
    result: Protocol_Message;
    _, result.name = find_attribute(xml.*, index, "name");
    _, result.since = find_attribute(xml.*, index, "since");
    _, type := find_attribute(xml.*, index, "type");
    result.destructor = type == "destructor";

    xml.i = index;
    for node, node_index: xml.* {
        if node.kind != .ELEMENT || node.name != "arg" continue;
        arg: Protocol_Arg;
        _, arg.name      = find_attribute(xml.*, node_index, "name");
        if arg.name == "interface" arg.name = "iface"; // Jai keyword
        _, arg.type      = find_attribute(xml.*, node_index, "type");
        _, arg.iface = find_attribute(xml.*, node_index, "interface");
        _, allow_null    := find_attribute(xml.*, node_index, "allow-null");
        arg.allow_null = allow_null == "true";
        array_add(*result.args, arg);
    }
    return result;
}

parse_enum :: (xml: *XML, index: s64) -> Protocol_Enum {
    result: Protocol_Enum;
    _, result.name = find_attribute(xml.*, index, "name");
    _, bitfield := find_attribute(xml.*, index, "bitfield");
    result.bitfield = bitfield == "true";

    xml.i = index;
    for node, node_index: xml.* {
        if node.kind != .ELEMENT || node.name != "entry" continue;
        entry: Protocol_Enum_Entry;
        _, entry.name  = find_attribute(xml.*, node_index, "name");
        _, entry.value = find_attribute(xml.*, node_index, "value");
        array_add(*result.entries, entry);
    }
    return result;
}

signature_char :: (type: string) -> string {
    if type == {
    case "int";    return "i";
    case "uint";   return "u";
    case "fixed";  return "f";
    case "string"; return "s";
    case "object"; return "o";
    case "new_id"; return "n";
    case "array";  return "a";
    case "fd";     return "h";
    }
    assert(false, "unknown arg type %", type);
    return "";
}

// The signature string libwayland marshals by: optional since
// version, then one char per arg, '?' before nullable args, and
// a generic new_id expands to "sun" (interface name, version, id).
message_signature :: (message: *Protocol_Message) -> string {
    sb: String_Builder;
    if message.since.count && message.since != "1" {
        append(*sb, message.since);
    }
    for * message.args {
        if it.type == "new_id" && !it.iface.count {
            append(*sb, "sun");
            continue;
        }
        if it.allow_null append(*sb, "?");
        append(*sb, signature_char(it.type));
    }
    return builder_to_string(*sb);
}

jai_arg_type :: (arg: *Protocol_Arg) -> string {
    if arg.type == {
    case "int";    return "s32";
    case "uint";   return "u32";
    case "fixed";  return "wl_fixed";
    case "string"; return "*u8";
    case "array";  return "*wl_array";
    case "fd";     return "s32";
    case "object";
        if arg.iface.count return tprint("*%", arg.iface);
        return "*void";
    case "new_id"; return tprint("*%", arg.iface);
    }
    assert(false, "unknown arg type %", arg.type);
    return "";
}

to_pascal_case :: (s: string) -> string {
    result := copy_string(s);
    capitalize_next := true;
    for * result {
        if it.* == #char "_" {
            capitalize_next = true;
        } else if capitalize_next {
            if it.* >= #char "a" && it.* <= #char "z" it.* -= 32;
            capitalize_next = false;
        }
    }
    return result;
}

to_upper :: (s: string) -> string {
    result := copy_string(s);
    for * result {
        if it.* >= #char "a" && it.* <= #char "z" it.* -= 32;
    }
    return result;
}

emit_interface :: (sb: *String_Builder, init_sb: *String_Builder, iface: *Protocol_Interface) {
    name := iface.name;
    upper := to_upper(name);

    print_to_builder(sb, "% :: struct {};\n\n", name);

    // Enums. PascalCase type name: wl_shell_surface_resize the
    // enum would collide with wl_shell_surface_resize the request.
    for * iface.enums {
        enum_name := to_pascal_case(tprint("%_%", name, it.name));
        if it.bitfield {
            print_to_builder(sb, "% :: enum_flags u32 {\n", enum_name);
        } else {
            print_to_builder(sb, "% :: enum u32 {\n", enum_name);
        }
        for entry: it.entries {
            entry_name := to_upper(entry.name);
            if entry_name[0] >= #char "0" && entry_name[0] <= #char "9" {
                entry_name = tprint("_%", entry_name);
            }
            print_to_builder(sb, "    % :: %;\n", entry_name, entry.value);
        }
        append(sb, "}\n\n");
    }

    // Opcode constants
    for request, i: iface.requests {
        print_to_builder(sb, "%_% :: %;\n", upper, to_upper(request.name), i);
    }
    if iface.requests.count append(sb, "\n");

    // Descriptor tables
    emit_message_table(sb, iface, iface.requests, "methods");
    emit_message_table(sb, iface, iface.events, "events");

    print_to_builder(sb, "%_interface: wl_interface;\n\n", name);

    print_to_builder(init_sb, "    %_interface = .{\n", name);
    print_to_builder(init_sb, "        name = \"%\".data,\n", name);
    print_to_builder(init_sb, "        version = %,\n", iface.version);
    print_to_builder(init_sb, "        method_count = %,\n", iface.requests.count);
    if iface.requests.count {
        print_to_builder(init_sb, "        methods = %_methods.data,\n", name);
    }
    print_to_builder(init_sb, "        event_count = %,\n", iface.events.count);
    if iface.events.count {
        print_to_builder(init_sb, "        events = %_events.data,\n", name);
    }
    append(init_sb, "    };\n");

    // Request wrappers
    for request, i: iface.requests {
        emit_request(sb, iface, *request, i);
    }

    // Listener
    if iface.events.count {
        print_to_builder(sb, "%_listener :: struct {\n", name);
        for * iface.events {
            print_to_builder(sb, "    %: #type (data: *void, self: *%", it.name, name);
            for * it.args {
                print_to_builder(sb, ", %: %", it.name, jai_arg_type(it));
            }
            append(sb, ") #c_call;\n");
        }
        append(sb, "}\n\n");

        print_to_builder(sb, "%_add_listener :: (self: *%, listener: *%_listener, data: *void) -> s32 {\n", name, name, name);
        append(sb, "    return wl_proxy_add_listener(xx self, xx listener, data);\n}\n\n");
    }
}

emit_message_table :: (sb: *String_Builder, iface: *Protocol_Interface, messages: [] Protocol_Message, kind: string) {
    if !messages.count return;
    name := iface.name;

    for * messages {
        print_to_builder(sb, "%_%_%_types := (*wl_interface).[\n", name, kind, it.name);
        for * it.args {
            if it.type == "new_id" && !it.iface.count {
                append(sb, "    null, null, null,\n");
            } else if (it.type == "object" || it.type == "new_id") && it.iface.count {
                print_to_builder(sb, "    *%_interface,\n", it.iface);
            } else {
                append(sb, "    null,\n");
            }
        }
        append(sb, "];\n");
    }

    print_to_builder(sb, "%_% := wl_message.[\n", name, kind);
    for * messages {
        print_to_builder(sb, "    .{name = \"%\".data, signature = \"%\".data, types = %_%_%_types.data},\n",
            it.name, message_signature(it), name, kind, it.name);
    }
    append(sb, "];\n\n");
}

emit_request :: (sb: *String_Builder, iface: *Protocol_Interface, request: *Protocol_Message, opcode: s64) {
    name := iface.name;

    // A typed new_id arg is the return value, not a parameter.
    // A generic new_id (wl_registry.bind) takes interface+version.
    return_type := "";
    new_id_interface := "";
    generic_new_id := false;
    for * request.args {
        if it.type == "new_id" {
            if it.iface.count {
                return_type = tprint(" -> *%", it.iface);
                new_id_interface = it.iface;
            } else {
                return_type = " -> *void";
                generic_new_id = true;
            }
        }
    }

    print_to_builder(sb, "%_% :: (self: *%", name, request.name, name);
    for * request.args {
        if it.type == "new_id" {
            if generic_new_id append(sb, ", iface: *wl_interface, version: u32");
            continue;
        }
        print_to_builder(sb, ", %: %", it.name, jai_arg_type(it));
    }
    print_to_builder(sb, ")% {\n", return_type);

    // Argument array
    if request.args.count {
        append(sb, "    args := wl_argument.[\n");
        for * request.args {
            if it.type == {
            case "int";    print_to_builder(sb, "        .{i = %},\n", it.name);
            case "uint";   print_to_builder(sb, "        .{u = %},\n", it.name);
            case "fixed";  print_to_builder(sb, "        .{f = %},\n", it.name);
            case "string"; print_to_builder(sb, "        .{s = %},\n", it.name);
            case "object"; print_to_builder(sb, "        .{o = xx %},\n", it.name);
            case "array";  print_to_builder(sb, "        .{a = %},\n", it.name);
            case "fd";     print_to_builder(sb, "        .{h = %},\n", it.name);
            case "new_id";
                if generic_new_id {
                    append(sb, "        .{s = iface.name},\n        .{u = version},\n        .{n = 0},\n");
                } else {
                    append(sb, "        .{n = 0},\n");
                }
            }
        }
        append(sb, "    ];\n");
    }

    flags := "0";
    if request.destructor flags = "WL_MARSHAL_FLAG_DESTROY";

    args_expr := "null";
    if request.args.count args_expr = "args.data";

    if new_id_interface.count {
        print_to_builder(sb, "    return xx wl_proxy_marshal_array_flags(xx self, %, *%_interface, wl_proxy_get_version(xx self), %, %);\n",
            opcode, new_id_interface, flags, args_expr);
    } else if generic_new_id {
        print_to_builder(sb, "    return wl_proxy_marshal_array_flags(xx self, %, iface, version, %, %);\n",
            opcode, flags, args_expr);
    } else if return_type.count {
        print_to_builder(sb, "    return xx wl_proxy_marshal_array_flags(xx self, %, null, wl_proxy_get_version(xx self), %, %);\n",
            opcode, flags, args_expr);
    } else {
        print_to_builder(sb, "    wl_proxy_marshal_array_flags(xx self, %, null, wl_proxy_get_version(xx self), %, %);\n",
            opcode, flags, args_expr);
    }
    append(sb, "}\n\n");
}

#if AT_COMPILE_TIME {
    #run {
        set_build_options_dc(.{do_output = false});
        generate(WAYLAND_XML, "wayland.jai");
        generate(XDG_SHELL_XML, "xdg_shell.jai");
        generate(TEXT_INPUT_XML, "text_input.jai");
        generate(CURSOR_SHAPE_XML, "cursor_shape.jai");
    }
} else {
    main :: () {
        generate(WAYLAND_XML, "wayland.jai");
        generate(XDG_SHELL_XML, "xdg_shell.jai");
        generate(TEXT_INPUT_XML, "text_input.jai");
        generate(CURSOR_SHAPE_XML, "cursor_shape.jai");
    }
}

#import "Basic";
#import "String";
#import "File";
#import "Compiler";
#import "XML";
