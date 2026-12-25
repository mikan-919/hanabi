// hanabi::vdom — Pure Hibana Virtual DOM Diff & Reconciler generating minimal DomPatch sequences.

use std -> *
use jsx -> *
use ssr -> *

pub enum DomPatch {
    ReplaceHtml(path: Vec<int>, html: String),
    SetText(path: Vec<int>, text: String),
    SetAttr(path: Vec<int>, name: String, value: String),
    RemoveAttr(path: Vec<int>, name: String),
    SetEvent(path: Vec<int>, kind: String, handler_id: String),
    RemoveEvent(path: Vec<int>, kind: String),
    AppendHtml(path: Vec<int>, html: String),
    RemoveChild(path: Vec<int>, index: int),
}

impl Eq for DomPatch {
    fn eq(self, other: DomPatch) -> bool {
        match self {
            DomPatch::ReplaceHtml(p1, h1) -> match other {
                DomPatch::ReplaceHtml(p2, h2) -> p1.eq(p2) && h1 == h2,
                _ -> false,
            },
            DomPatch::SetText(p1, t1) -> match other {
                DomPatch::SetText(p2, t2) -> p1.eq(p2) && t1 == t2,
                _ -> false,
            },
            DomPatch::SetAttr(p1, n1, v1) -> match other {
                DomPatch::SetAttr(p2, n2, v2) -> p1.eq(p2) && n1 == n2 && v1 == v2,
                _ -> false,
            },
            DomPatch::RemoveAttr(p1, n1) -> match other {
                DomPatch::RemoveAttr(p2, n2) -> p1.eq(p2) && n1 == n2,
                _ -> false,
            },
            DomPatch::SetEvent(p1, k1, h1) -> match other {
                DomPatch::SetEvent(p2, k2, h2) -> p1.eq(p2) && k1 == k2 && h1 == h2,
                _ -> false,
            },
            DomPatch::RemoveEvent(p1, k1) -> match other {
                DomPatch::RemoveEvent(p2, k2) -> p1.eq(p2) && k1 == k2,
                _ -> false,
            },
            DomPatch::AppendHtml(p1, h1) -> match other {
                DomPatch::AppendHtml(p2, h2) -> p1.eq(p2) && h1 == h2,
                _ -> false,
            },
            DomPatch::RemoveChild(p1, i1) -> match other {
                DomPatch::RemoveChild(p2, i2) -> p1.eq(p2) && i1 == i2,
                _ -> false,
            },
        }
    }
}

impl Display for DomPatch {
    fn to_string(self) -> String {
        match self {
            DomPatch::ReplaceHtml(p, h) -> 'ReplaceHtml(' + p.to_string() + ', ' + h + ')',
            DomPatch::SetText(p, t) -> 'SetText(' + p.to_string() + ', ' + t + ')',
            DomPatch::SetAttr(p, n, v) -> 'SetAttr(' + p.to_string() + ', ' + n + '=' + v + ')',
            DomPatch::RemoveAttr(p, n) -> 'RemoveAttr(' + p.to_string() + ', ' + n + ')',
            DomPatch::SetEvent(p, k, h) -> 'SetEvent(' + p.to_string() + ', ' + k + '->' + h + ')',
            DomPatch::RemoveEvent(p, k) -> 'RemoveEvent(' + p.to_string() + ', ' + k + ')',
            DomPatch::AppendHtml(p, h) -> 'AppendHtml(' + p.to_string() + ', ' + h + ')',
            DomPatch::RemoveChild(p, idx) -> 'RemoveChild(' + p.to_string() + ', #' + idx.to_string() + ')',
        }
    }
}

pub struct RawDomPatch {
    op: String,
    path: Vec<int>,
    name: String,
    value: String,
    index: int,
}

pub fn patch_to_raw(p: DomPatch) -> RawDomPatch with {} {
    match p {
        DomPatch::ReplaceHtml(path, html) -> RawDomPatch {
            op: 'replace_html',
            path: path,
            name: '',
            value: html,
            index: 0,
        },
        DomPatch::SetText(path, text) -> RawDomPatch {
            op: 'set_text',
            path: path,
            name: '',
            value: text,
            index: 0,
        },
        DomPatch::SetAttr(path, name, value) -> RawDomPatch {
            op: 'set_attr',
            path: path,
            name: name,
            value: value,
            index: 0,
        },
        DomPatch::RemoveAttr(path, name) -> RawDomPatch {
            op: 'remove_attr',
            path: path,
            name: name,
            value: '',
            index: 0,
        },
        DomPatch::SetEvent(path, kind, hid) -> RawDomPatch {
            op: 'set_event',
            path: path,
            name: kind,
            value: hid,
            index: 0,
        },
        DomPatch::RemoveEvent(path, kind) -> RawDomPatch {
            op: 'remove_event',
            path: path,
            name: kind,
            value: '',
            index: 0,
        },
        DomPatch::AppendHtml(path, html) -> RawDomPatch {
            op: 'append_html',
            path: path,
            name: '',
            value: html,
            index: 0,
        },
        DomPatch::RemoveChild(path, index) -> RawDomPatch {
            op: 'remove_child',
            path: path,
            name: '',
            value: '',
            index: index,
        },
    }
}

pub fn flatten_children(nodes: Vec<VNode>) -> Vec<VNode> with {} {
    let mut out: Vec<VNode> = []
    for i in 0..nodes.len() {
        let child = nodes[i]
        match child {
            VNode::Frag(inner) -> {
                let sub = flatten_children(inner)
                for j in 0..sub.len() {
                    out = out.push(sub[j])
                }
            },
            _ -> {
                out = out.push(child)
            },
        }
    }
    out
}

fn collect_attr_maps(attrs: Vec<Attr>) -> Pair<Map<String, String>, Map<String, String>> {
    let mut regular = Map::empty<String, String>()
    let mut events = Map::empty<String, String>()
    for i in 0..attrs.len() {
        let a = attrs[i]
        let norm = normalize_attr_name(a.name)
        match a.val {
            AttrVal::Str(s) -> {
                regular = regular.insert(norm, s)
            },
            AttrVal::Bool(b) -> {
                if b {
                    regular = regular.insert(norm, 'true')
                } else {
                    regular = regular.remove(norm)
                }
            },
            AttrVal::Event(kind, hid) -> {
                events = events.insert(kind, hid)
            },
        }
    }
    Pair { first: regular, second: events }
}

fn diff_attrs_at(path: Vec<int>, old_attrs: Vec<Attr>, new_attrs: Vec<Attr>) -> Vec<DomPatch> {
    let old_maps = collect_attr_maps(old_attrs)
    let new_maps = collect_attr_maps(new_attrs)
    let old_reg = old_maps.first
    let new_reg = new_maps.first
    let old_ev = old_maps.second
    let new_ev = new_maps.second

    let mut patches: Vec<DomPatch> = []

    let old_keys = old_reg.keys()
    for i in 0..old_keys.len() {
        let k = old_keys[i]
        if !new_reg.contains_key(k) {
            patches = patches.push(DomPatch::RemoveAttr(path, k))
        }
    }

    let new_entries = new_reg.entries()
    for i in 0..new_entries.len() {
        let entry = new_entries[i]
        match old_reg.get(entry.first) {
            Some(prev_val) -> {
                if prev_val != entry.second {
                    patches = patches.push(DomPatch::SetAttr(path, entry.first, entry.second))
                }
            },
            None -> {
                patches = patches.push(DomPatch::SetAttr(path, entry.first, entry.second))
            },
        }
    }

    let old_ev_keys = old_ev.keys()
    for i in 0..old_ev_keys.len() {
        let k = old_ev_keys[i]
        if !new_ev.contains_key(k) {
            patches = patches.push(DomPatch::RemoveEvent(path, k))
        }
    }

    let new_ev_entries = new_ev.entries()
    for i in 0..new_ev_entries.len() {
        let entry = new_ev_entries[i]
        match old_ev.get(entry.first) {
            Some(prev_hid) -> {
                if prev_hid != entry.second {
                    patches = patches.push(DomPatch::SetEvent(path, entry.first, entry.second))
                }
            },
            None -> {
                patches = patches.push(DomPatch::SetEvent(path, entry.first, entry.second))
            },
        }
    }

    patches
}

fn diff_children_list(parent_path: Vec<int>, old_kids: Vec<VNode>, new_kids: Vec<VNode>) -> Vec<DomPatch> {
    let mut patches: Vec<DomPatch> = []
    let common = min(old_kids.len(), new_kids.len())

    let mut i: int[k -> k >= 0] = 0
    while i < common {
        if i < old_kids.len() && i < new_kids.len() {
            let sub = diff_node_at(parent_path.push(i), old_kids[i], new_kids[i])
            for j in 0..sub.len() {
                patches = patches.push(sub[j])
            }
        }
        i = i + 1
    }

    if new_kids.len() > old_kids.len() {
        let mut add_i: int[k -> k >= 0] = old_kids.len()
        while add_i < new_kids.len() {
            patches = patches.push(DomPatch::AppendHtml(parent_path, render_to_html(new_kids[add_i])))
            add_i = add_i + 1
        }
    } else if old_kids.len() > new_kids.len() {
        let mut rem_i = old_kids.len() - 1
        while rem_i >= new_kids.len() {
            patches = patches.push(DomPatch::RemoveChild(parent_path, rem_i))
            rem_i = rem_i - 1
        }
    }

    patches
}

fn diff_node_at(path: Vec<int>, old_node: VNode, new_node: VNode) -> Vec<DomPatch> {
    match old_node {
        VNode::Text(t1) -> match new_node {
            VNode::Text(t2) -> {
                if t1 == t2 {
                    []
                } else {
                    [DomPatch::SetText(path, t2)]
                }
            },
            _ -> [DomPatch::ReplaceHtml(path, render_to_html(new_node))],
        },
        VNode::RawUnsafe(h1) -> match new_node {
            VNode::RawUnsafe(h2) -> {
                if h1 == h2 {
                    []
                } else {
                    [DomPatch::ReplaceHtml(path, h2)]
                }
            },
            _ -> [DomPatch::ReplaceHtml(path, render_to_html(new_node))],
        },
        VNode::Elem(tag1, attrs1, cs1) -> match new_node {
            VNode::Elem(tag2, attrs2, cs2) -> {
                if tag1 != tag2 {
                    [DomPatch::ReplaceHtml(path, render_to_html(VNode::Elem(tag2, attrs2, cs2)))]
                } else {
                    let mut out = diff_attrs_at(path, attrs1, attrs2)
                    let flat1 = flatten_children(cs1)
                    let flat2 = flatten_children(cs2)
                    let child_patches = diff_children_list(path, flat1, flat2)
                    for i in 0..child_patches.len() {
                        out = out.push(child_patches[i])
                    }
                    out
                }
            },
            _ -> [DomPatch::ReplaceHtml(path, render_to_html(new_node))],
        },
        VNode::Frag(cs1) -> match new_node {
            VNode::Frag(cs2) -> {
                let root_path: Vec<int> = []
                if path.len() == 0 {
                    diff_children_list(root_path, flatten_children(cs1), flatten_children(cs2))
                } else {
                    [DomPatch::ReplaceHtml(path, render_to_html(VNode::Frag(cs2)))]
                }
            },
            _ -> [DomPatch::ReplaceHtml(path, render_to_html(new_node))],
        },
    }
}

pub fn diff_vnodes(old_node: VNode, new_node: VNode) -> Vec<DomPatch> with {} {
    let root_path: Vec<int> = []
    diff_node_at(root_path, old_node, new_node)
}
