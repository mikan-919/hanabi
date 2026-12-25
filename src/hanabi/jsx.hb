// hanabi::jsx — Hygienic Atom-based JSX & Fragment syntax macros and recursive VNode ADT.

use std -> *

pub enum AttrVal {
    Str(s: String),
    Bool(b: bool),
    Event(kind: String, handler_id: String),
}

impl Eq for AttrVal {
    fn eq(self, other: AttrVal) -> bool {
        match self {
            AttrVal::Str(a) -> match other {
                AttrVal::Str(b) -> a == b,
                _ -> false,
            },
            AttrVal::Bool(a) -> match other {
                AttrVal::Bool(b) -> a == b,
                _ -> false,
            },
            AttrVal::Event(k1, h1) -> match other {
                AttrVal::Event(k2, h2) -> k1 == k2 && h1 == h2,
                _ -> false,
            },
        }
    }
}

impl Display for AttrVal {
    fn to_string(self) -> String {
        match self {
            AttrVal::Str(s) -> 'Str(' + s + ')',
            AttrVal::Bool(b) -> 'Bool(' + b.to_string() + ')',
            AttrVal::Event(k, h) -> 'Event(' + k + ',' + h + ')',
        }
    }
}

pub struct Attr {
    name: String,
    val: AttrVal,
}

impl Eq for Attr {
    fn eq(self, other: Attr) -> bool {
        self.name == other.name && self.val.eq(other.val)
    }
}

impl Display for Attr {
    fn to_string(self) -> String {
        self.name + '=' + self.val.to_string()
    }
}

pub enum VNode {
    Elem(tag: String, attrs: Vec<Attr>, children: Vec<VNode>),
    Frag(children: Vec<VNode>),
    Text(s: String),
    RawUnsafe(html: String),
}

impl Eq for VNode {
    fn eq(self, other: VNode) -> bool {
        match self {
            VNode::Elem(t1, a1, c1) -> match other {
                VNode::Elem(t2, a2, c2) -> t1 == t2 && a1.eq(a2) && c1.eq(c2),
                _ -> false,
            },
            VNode::Frag(c1) -> match other {
                VNode::Frag(c2) -> c1.eq(c2),
                _ -> false,
            },
            VNode::Text(s1) -> match other {
                VNode::Text(s2) -> s1 == s2,
                _ -> false,
            },
            VNode::RawUnsafe(h1) -> match other {
                VNode::RawUnsafe(h2) -> h1 == h2,
                _ -> false,
            },
        }
    }
}

pub fn vnode_debug(node: VNode) -> String with {} {
    match node {
        VNode::Elem(tag, attrs, cs) -> {
            let a_str = attrs.map({ a -> a.to_string() }).join_str(', ')
            let c_str = cs.map(vnode_debug).join_str(', ')
            'Elem(' + tag + ', [' + a_str + '], [' + c_str + '])'
        },
        VNode::Frag(cs) -> 'Frag([' + cs.map(vnode_debug).join_str(', ') + '])',
        VNode::Text(s) -> 'Text(' + s + ')',
        VNode::RawUnsafe(h) -> 'RawUnsafe(' + h + ')',
    }
}

impl Display for VNode {
    fn to_string(self) -> String {
        vnode_debug(self)
    }
}

pub trait IntoAttrVal {
    fn into_attr_val(self) -> AttrVal with {}
}

impl IntoAttrVal for String {
    fn into_attr_val(self) -> AttrVal {
        AttrVal::Str(self)
    }
}

impl IntoAttrVal for bool {
    fn into_attr_val(self) -> AttrVal {
        AttrVal::Bool(self)
    }
}

impl IntoAttrVal for int {
    fn into_attr_val(self) -> AttrVal {
        AttrVal::Str(self.to_string())
    }
}

impl IntoAttrVal for AttrVal {
    fn into_attr_val(self) -> AttrVal {
        self
    }
}

pub fn txt(s: String) -> VNode with {} {
    VNode::Text(s)
}

pub fn raw_unsafe(html: String) -> VNode with {} {
    VNode::RawUnsafe(html)
}

pub fn frag(children: Vec<VNode>) -> VNode with {} {
    VNode::Frag(children)
}

pub fn empty_node() -> VNode with {} {
    let empty: Vec<VNode> = []
    VNode::Frag(empty)
}

pub fn when(cond: bool, node: VNode) -> VNode with {} {
    if cond {
        node
    } else {
        empty_node()
    }
}

pub fn on_event(kind: String, handler_id: String) -> AttrVal with {} {
    AttrVal::Event(kind, handler_id)
}

pub fn on_click(handler_id: String) -> AttrVal with {} {
    AttrVal::Event('click', handler_id)
}

pub fn on_input(handler_id: String) -> AttrVal with {} {
    AttrVal::Event('input', handler_id)
}

pub fn on_submit(handler_id: String) -> AttrVal with {} {
    AttrVal::Event('submit', handler_id)
}

syntax JsxAttrName = name:Ident | name:'type' | name:'for' | name:'in' | name:'match' | name:'use' | name:'with'
syntax JsxAttr = key:JsxAttrName '=' val:Atom

macro JsxElem('<' ~ open:Ident attrs:JsxAttr* '>' children:Atom* '</' ~ close:Ident ~ '>') {
    if str_of(open) != str_of(close) {
        error('JSX closing tag mismatch: <' + str_of(open) + '> vs </' + str_of(close) + '>')
    }
    quote {
        VNode::Elem(
            ${str_of(open)},
            [$( Attr { name: ${str_of(attrs.key.name)}, val: ($attrs.val).into_attr_val() } ),*],
            [$( $children ),*],
        )
    }
}

macro JsxVoid('<' ~ tag:Ident attrs:JsxAttr* '/>') {
    quote {
        VNode::Elem(
            ${str_of(tag)},
            [$( Attr { name: ${str_of(attrs.key.name)}, val: ($attrs.val).into_attr_val() } ),*],
            [],
        )
    }
}

macro JsxFrag('<' ~ '>' children:Atom* '</' ~ '>') {
    quote {
        VNode::Frag([$( $children ),*])
    }
}
