XML_Node_Kind :: enum {
    ELEMENT;
    TEXT;
    DOCTYPE;
    PROCESSING_INSTRUCTION;
    COMMENT;
    CDATA;
}

XML_Attribute :: struct {
    key: string;
    value: string;
}

XML_Node :: struct {
    kind: XML_Node_Kind;
    name: string;
    attributes: [] XML_Attribute;
    #overlay (name) content: string;
    is_self_closed: bool;

    parent: s64;
    first_child: s64;
    next_sibling: s64;
}

XML :: struct {
    nodes: [..] XML_Node;
    pool: Flat_Pool;

    // This have no use at all in XML file. Just for for_expansion
    i: s64;
}

parse_xml :: (s: string) -> bool, XML {
    xml: XML;
    init(*xml);

    lexer: Lexer;
    lexer.document = s;

    // Parser states
    element_stack: [..] s64;
    array_add(*element_stack, 0);

    while true {
        token := next_token(*lexer);
        if token.kind == {
        case .EOF;
            break;
        case .UNKNOWN;
            if !is_all_spaces(token.text) {
                log("Unknown token = %;", token);
            }
            break;
        case .OPEN_TAG_START;
            node_index := make_node(*xml, .ELEMENT, peek(element_stack));
            ok := parse_element(*xml, *lexer, node_index);
            if !ok {
                return false, xml;
            }
            if !node_at(*xml, node_index).is_self_closed {
                array_add(*element_stack, node_index);
            }

        case .CLOSE_TAG_START;
            token1 := next_token(*lexer);
            if token1.kind != .NAME {
                log("Expecting a NAME in close tag, get %", token);
                return false, xml;
            }
            token2 := next_token(*lexer);
            if token2.kind != .TAG_END {
                log("Expecting a TAG_END in close tag, get %", token);
                return false, xml;
            }
            n := node_at(*xml, peek(element_stack)).name;
            if token1.text != n {
                log("Unmatching name in close tag, expect %, get %", n, token1);
                return false, xml;
            }
            pop(*element_stack);
        case .COMMENT;
            node_index := make_node(*xml, .COMMENT, peek(element_stack));
            node := node_at(*xml, node_index);
            node.content = make_string(*xml, slice(token.text, 4, token.text.count - 7));
        case .CDATA;
            node_index := make_node(*xml, .CDATA, peek(element_stack));
            node := node_at(*xml, node_index);
            node.content = make_string(*xml, slice(token.text, 9, token.text.count - 12));
        case .DOCTYPE;
            node_index := make_node(*xml, .DOCTYPE, peek(element_stack));
            node := node_at(*xml, node_index);
            node.content = make_string(*xml, slice(token.text, 9, token.text.count - 10));
        case .TEXT;
            if !is_all_spaces(token.text) {
                node_index := make_node(*xml, .TEXT, peek(element_stack));
                node := node_at(*xml, node_index);
                node.content = make_string(*xml, token.text, UNESCAPE=true);
            }

        case .PROCESSING_INSTRUCTION_START;
            node_index := make_node(*xml, .PROCESSING_INSTRUCTION, peek(element_stack));
            ok := parse_processing_instruction(*xml, *lexer, node_index);
            if !ok {
                return false, xml;
            }
        case;
            log("Unexpected token in outside, %", token);
            return false, xml;
        }
    }

    return true, xml;
}

// Walk the children of the node, where you modify the i member in the XML directly.
for_expansion :: (xml: XML, body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
    #assert(!(flags & .REVERSE)); // We don't handle the reverse flag.

    node := node_at(*xml, xml.i);
    child_index := node.first_child;
    while true {
        if child_index == 0 break;

        child_node := node_at(*xml, child_index);

        defer child_index = child_node.next_sibling;

        #if flags & .POINTER {
            it := child_node;
        } else {
            it := child_node.*;
        }

        it_index := child_index;

        #scope_bind(iterators)(it, it_index);

        #insert,scope(body_scope) body;
    }
}

find_attribute :: (xml: XML, node_index: s64, key: string) -> bool, value: string {
    node := node_at(*xml, node_index);
    if node.kind != .ELEMENT {
        return false, "";
    }

    for node.attributes {
        if it.key == key {
            return true, it.value;
        }
    }

    return false, "";
}

free :: (using xml: XML) {
    array_free(nodes);
    fini(*pool);
}

#scope_module

init :: (xml: *XML) {
    array_add(*xml.nodes, {});
}

make_node :: (xml: *XML, kind: XML_Node_Kind, parent: s64) -> s64 {
    array_add(*xml.nodes, {kind = kind, parent = parent});

    self := xml.nodes.count - 1;

    add_child(xml, parent, self);

    return self;
}

node_at :: (using xml: *XML, index: s64) -> *XML_Node {
    return *nodes[index];
}

add_child :: (using xml: *XML, self: s64, child: s64) {
    self_node := node_at(xml, self);

    if self_node.first_child == 0 {
        self_node.first_child = child;
    } else {
        last_child_node := node_at(xml, self_node.first_child);
        while last_child_node.next_sibling != 0 {
            last_child_node = node_at(xml, last_child_node.next_sibling);
        }

        last_child_node.next_sibling = child;
    }
}

// It doesn't really check the quotes, it just remove one char at head
// and tail respectively. UNESCAPE resolves the predefined entities
// (&lt; &gt; &amp; &apos; &quot;) and numeric character references
// (&#123; &#x1F600;); it is only for text content and attribute
// values, never for names, comments, CDATA or doctype, where the
// raw text is the content. An unrecognized or malformed reference
// is copied through as-is.
make_string :: (using xml: *XML, s: string, $REMOVE_QUOTE := false, $UNESCAPE := false) -> string {
    a := Allocator.{proc = flat_pool_allocator_proc, data = *xml.pool};

    input := s;
    #if REMOVE_QUOTE {
        input = slice(s, 1, s.count-2);
    }

    #if UNESCAPE {
        if contains(input, "&") {
            return unescape_string(input,, a);
        }
    }

    return copy_string(input,, a);
}

unescape_string :: (s: string) -> string {
    // Unescaping never grows the string: the shortest reference,
    // &#0;, is 4 bytes for at most 4 bytes of UTF-8.
    result := alloc_string(s.count);
    out := 0;

    i := 0;
    while i < s.count {
        if s[i] != #char "&" {
            result[out] = s[i];
            out += 1;
            i += 1;
            continue;
        }

        // Find the terminating ; of the reference.
        end := i + 1;
        while end < s.count && s[end] != #char ";" && s[end] != #char "&" {
            end += 1;
        }
        if end >= s.count || s[end] != #char ";" || end == i + 1 {
            result[out] = s[i];
            out += 1;
            i += 1;
            continue;
        }

        reference := slice(s, i + 1, end - i - 1);
        codepoint: u32;
        ok := true;
        if reference == {
        case "lt";   codepoint = #char "<";
        case "gt";   codepoint = #char ">";
        case "amp";  codepoint = #char "&";
        case "apos"; codepoint = #char "'";
        case "quot"; codepoint = #char "\"";
        case;
            if reference[0] == #char "#" {
                codepoint, ok = parse_character_reference(slice(reference, 1, reference.count - 1));
            } else {
                ok = false;
            }
        }

        if !ok {
            // Not a reference we know, copy it through as-is.
            for j: i..end {
                result[out] = s[j];
                out += 1;
            }
        } else {
            encoded: string = .{count = 4, data = result.data + out};
            character_utf32_to_utf8(codepoint, *encoded);
            out += encoded.count;
        }
        i = end + 1;
    }

    result.count = out;
    return result;
}

// The part after &#, either decimal or x-prefixed hexadecimal.
parse_character_reference :: (s: string) -> u32, bool {
    if s.count == 0 return 0, false;

    base := 10;
    digits := s;
    if s[0] == #char "x" || s[0] == #char "X" {
        base = 16;
        digits = slice(s, 1, s.count - 1);
        if digits.count == 0 return 0, false;
    }

    value: u32 = 0;
    for digits {
        digit: u32;
        if it >= #char "0" && it <= #char "9" {
            digit = cast(u32) (it - #char "0");
        } else if base == 16 && it >= #char "a" && it <= #char "f" {
            digit = cast(u32) (it - #char "a") + 10;
        } else if base == 16 && it >= #char "A" && it <= #char "F" {
            digit = cast(u32) (it - #char "A") + 10;
        } else {
            return 0, false;
        }
        if digit >= base return 0, false;

        value = value * cast(u32) base + digit;
        if value > 0x10FFFF return 0, false;
    }

    // Surrogates are not valid characters.
    if value >= 0xD800 && value <= 0xDFFF return 0, false;

    return value, true;
}

parse_element :: (using xml: *XML, lexer: *Lexer, node_index: s64) -> bool {
    token := next_token(lexer);
    if token.kind != .NAME {
        log("Expect NAME as the first token in an element, get %", token);
    }
    a := Allocator.{proc = flat_pool_allocator_proc, data = *xml.pool};

    node := node_at(xml, node_index);
    node.name = make_string(xml, token.text);

    token = next_token(lexer);

    auto_release_temp();
    attributes: [..] XML_Attribute;
    attributes.allocator = temp;
    attr: XML_Attribute;

    seen_equal: bool;

    while true {
        if token.kind == {
        case .EOF;
            log("Unexpected EOF in the middle of element, %", token);
            return false;

        case .TAG_END;
            if attr.key.count > 0 {
                array_add(*attributes, attr);
            }
            break;
        case .SELF_CLOSING_END;
            if attr.key.count > 0 {
                array_add(*attributes, attr);
            }
            node.is_self_closed = true;
            break;

        case .NAME;
            if attr.key.count > 0 {
                array_add(*attributes, attr);
                attr = {};
                seen_equal = false;
            }
            attr.key = make_string(xml, token.text);

        case .EQUALS;
            if attr.key.count == 0 {
                log("Unexpected EQUALS when there is no attribute name, %", token);
                return false;
            }
            seen_equal = true;
        case .ATTRIBUTE_VALUE;
            if !seen_equal {
                log("Unexpected attribute value when the last token is not EQUALS, %", token);
                return false;
            }
            attr.value = make_string(xml, token.text, true, true);
            array_add(*attributes, attr);
            attr = {};
            seen_equal = false;
        case;
            log("Unexpected token % inside an element", token);
            return false;
        }

        token = next_token(lexer);
    }

    if attributes.count > 0 {
        node.attributes = array_copy(attributes,, a);
    }

    return true;
}

// This is almost identical to parse_element
parse_processing_instruction :: (using xml: *XML, lexer: *Lexer, node_index: s64) -> bool {
    token := next_token(lexer);
    if token.kind != .NAME {
        log("Expect NAME as the first token in a processing instruction, get %", token);
    }
    a := Allocator.{proc = flat_pool_allocator_proc, data = *xml.pool};

    node := node_at(xml, node_index);
    node.name = make_string(xml, token.text);

    token = next_token(lexer);

    auto_release_temp();
    attributes: [..] XML_Attribute;
    attributes.allocator = temp;
    attr: XML_Attribute;

    seen_equal: bool;

    while true {
        if token.kind == {
        case .EOF;
            log("Unexpected EOF in the middle of processing instruction, %", token);
            return false;

        case .PROCESSING_INSTRUCTION_END;
            if attr.key.count > 0 {
                array_add(*attributes, attr);
            }
            break;
        case .NAME;
            if attr.key.count > 0 {
                array_add(*attributes, attr);
                attr = {};
                seen_equal = false;
            }
            attr.key = make_string(xml, token.text);

        case .EQUALS;
            if attr.key.count == 0 {
                log("Unexpected EQUALS when there is no attribute name, %", token);
                return false;
            }
            seen_equal = true;
        case .ATTRIBUTE_VALUE;
            if !seen_equal {
                log("Unexpected attribute value when the last token is not EQUALS, %", token);
                return false;
            }
            attr.value = make_string(xml, token.text, true, true);
            array_add(*attributes, attr);
            attr = {};
            seen_equal = false;
        case;
            log("Unexpected token % inside a processing instruction", token);
            return false;
        }

        token = next_token(lexer);
    }

    if attributes.count > 0 {
        node.attributes = array_copy(attributes,, a);
    }

    return true;
}

is_all_spaces :: (s: string) -> bool {
    for s {
        if !is_space(it) {
            return false;
        }
    }

    return true;
}

#load "lexer.jai";

#import "Basic";
#import "Flat_Pool";
#import "Unicode";
