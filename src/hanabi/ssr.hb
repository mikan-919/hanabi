// hanabi::ssr — Automatic XSS-proof HTML5 SSR renderer for VNode and full HTML documents.

use std -> *
use jsx -> *

pub fn escape_html(s: String) -> String with {} {
    let cs = s.chars()
    let mut out = ''
    for i in 0..cs.len() {
        let ch = cs[i]
        if ch == '&' {
            out = out + '&amp;'
        } else if ch == '<' {
            out = out + '&lt;'
        } else if ch == '>' {
            out = out + '&gt;'
        } else if ch == '"' {
            out = out + '&quot;'
        } else if ch == '\'' {
            out = out + '&#39;'
        } else {
            out = out + ch
        }
    }
    out
}

pub fn normalize_attr_name(name: String) -> String with {} {
    if name == 'class_name' {
        'class'
    } else if name == 'html_for' {
        'for'
    } else {
        name.replace('_', '-')
    }
}

pub fn is_void_element(tag: String) -> bool with {} {
    tag == 'area' ||
        tag == 'base' ||
        tag == 'br' ||
        tag == 'col' ||
        tag == 'embed' ||
        tag == 'hr' ||
        tag == 'img' ||
        tag == 'input' ||
        tag == 'link' ||
        tag == 'meta' ||
        tag == 'source' ||
        tag == 'track' ||
        tag == 'wbr'
}

pub fn render_attr(attr: Attr) -> String with {} {
    let norm = normalize_attr_name(attr.name)
    match attr.val {
        AttrVal::Str(v) -> ' ' + norm + '="' + escape_html(v) + '"',
        AttrVal::Bool(b) -> if b { ' ' + norm } else { '' },
        AttrVal::Event(kind, hid) -> {
            ' data-hb-on-' + escape_html(kind) + '="' + escape_html(hid) + '"'
        },
    }
}

pub fn render_attrs(attrs: Vec<Attr>) -> String with {} {
    attrs.map(render_attr).join_str('')
}

pub fn render_to_html(node: VNode) -> String with {} {
    match node {
        VNode::Text(s) -> escape_html(s),
        VNode::RawUnsafe(raw) -> raw,
        VNode::Frag(cs) -> cs.map(render_to_html).join_str(''),
        VNode::Elem(tag, attrs, cs) -> {
            let safe_tag = escape_html(tag)
            let a = render_attrs(attrs)
            if is_void_element(tag) {
                '<' + safe_tag + a + '>'
            } else {
                let inner = cs.map(render_to_html).join_str('')
                '<' + safe_tag + a + '>' + inner + '</' + safe_tag + '>'
            }
        },
    }
}

pub struct DocumentMeta {
    lang: String,
    title: String,
    description: String,
    head_extra: Vec<VNode>,
    scripts: Vec<String>,
    inline_css: String,
}

pub fn render_document(meta: DocumentMeta, body_node: VNode) -> String with {} {
    let style_node = if meta.inline_css.len() > 0 {
        <style>{raw_unsafe(meta.inline_css)}</style>
    } else {
        empty_node()
    }
    let script_nodes = meta.scripts.map({ src ->
            VNode::Elem(
                'script',
                [
                    Attr { name: 'type', val: AttrVal::Str('module') },
                    Attr { name: 'src', val: AttrVal::Str(src) },
                ],
                [],
        )
    }).frag()
    let doc = <html lang={meta.lang}>
        <head>
            <meta charset='utf-8' />
            <meta name='viewport' content='width=device-width, initial-scale=1' />
            <title>{txt(meta.title)}</title>
            <meta name='description' content={meta.description} />
            {style_node}
            {frag(meta.head_extra)}
        </head>
        <body>
            {body_node}
            {script_nodes}
        </body>
    </html>
    '<!DOCTYPE html>' + render_to_html(doc)
}
