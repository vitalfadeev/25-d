/* server/scene_layout.d — валидация декларативной сцены, серверный снимок
 * и пересчёт layout по размеру viewport/картинки. */

module server.scene_layout;

import cimports;
import ui_core.scene;
import ui_layout.ops;
import ui_layout.types;
import ui_layout.engine;
import server.server;
import server.client_slots;

private const(ubyte)* scene_string_bytes(const(Scene)* s) {
    return cast(const(ubyte)*)s + Scene.sizeof + s.widget_capacity;
}

private bool valid_cstr(const(Scene)* s, uint32_t off, uint32_t len) {
    if (len == 0) return false;
    if (cast(uint64_t)off + len > s.string_used) return false;
    const(ubyte)* bytes = scene_string_bytes(s);
    return bytes[off + len - 1] == 0;
}

private bool valid_string_list(const(Scene)* s, uint32_t off, uint32_t len,
                               int32_t item_count) {
    if (!valid_cstr(s, off, len)) return false;
    const(ubyte)* bytes = scene_string_bytes(s) + off;
    int32_t nuls = 0;
    for (uint32_t i = 0; i < len; i++)
        if (bytes[i] == 0) nuls++;
    return nuls >= item_count;
}

private bool validate_node(const(Scene)* s, uint32_t off, int32_t parent,
                           int depth, uint* budget) {
    if (depth > 64 || *budget == 0) return false;
    (*budget)--;
    const(WidgetNode)* n;
    if (!scene_node_bounds(s, off, n)) return false;
    if (n.parent != parent) return false;

    switch (n.type) {
        case WIDGET_RECT:
            if (n.size < RectWidget.sizeof) return false;
            break;
        case WIDGET_TEXT: {
            if (n.size < TextWidget.sizeof) return false;
            const(TextWidget)* t = cast(const(TextWidget)*)n;
            if (!valid_cstr(s, t.text_offset, t.text_length)) return false;
            if (t.text_mode != TEXT_MODE_ELLIPSIS &&
                t.text_mode != TEXT_MODE_WRAP)
                return false;
            break;
        }
        case WIDGET_BUTTON: {
            if (n.size < ButtonWidget.sizeof) return false;
            const(ButtonWidget)* b = cast(const(ButtonWidget)*)n;
            if (!valid_cstr(s, b.text_offset, b.text_length)) return false;
            break;
        }
        case WIDGET_LISTVIEW: {
            if (n.size < ListviewWidget.sizeof) return false;
            const(ListviewWidget)* lv = cast(const(ListviewWidget)*)n;
            if (lv.item_count < 0) return false;
            if (!valid_string_list(s, lv.text_offset, lv.text_length,
                                   lv.item_count))
                return false;
            break;
        }
        case WIDGET_IMAGE:
            if (n.size < ImageWidgetNode.sizeof) return false;
            break;
        case WIDGET_TEXTLINE: {
            if (n.size < TextlineWidget.sizeof) return false;
            const(TextlineWidget)* t = cast(const(TextlineWidget)*)n;
            if (!valid_cstr(s, t.text_offset, t.text_length)) return false;
            break;
        }
        case WIDGET_LAYOUT: {
            if (n.size < LayoutWidget.sizeof) return false;
            const(LayoutWidget)* lw = cast(const(LayoutWidget)*)n;
            const(LayoutOps)* ops = layout_ops(lw.h.kind);
            if (ops) {
                if (n.size < cast(uint32_t)WidgetNode.sizeof + ops.min_payload)
                    return false;
                if (ops.validate && !ops.validate(n, n.size)) return false;
            }
            /* Неизвестный kind допустим: движок предупредит и откатится в STACK. */
            break;
        }
        default:
            return false;
    }

    if (n.first_child >= 0) {
        int32_t child = n.first_child;
        uint guard = *budget + 1;
        while (child >= 0 && guard-- > 0) {
            const(WidgetNode)* cn;
            if (!scene_node_bounds(s, cast(uint32_t)child, cn)) return false;
            int32_t next = cn.next_sibling;
            if (!validate_node(s, cast(uint32_t)child, cast(int32_t)off,
                               depth + 1, budget))
                return false;
            child = next;
        }
        if (child >= 0) return false;
    }
    return true;
}

bool scene_validate(const(Scene)* s) {
    if (!s) return false;
    if (s.widget_count > s.widget_capacity) return false;
    if (s.string_used > s.string_capacity) return false;
    uint used = s.widget_count;
    uint budget = used / WidgetNode.sizeof + 2;
    int32_t off = s.first_root;
    int32_t last = -1;
    while (off >= 0) {
        const(WidgetNode)* n;
        if (!scene_node_bounds(s, cast(uint32_t)off, n)) return false;
        int32_t next = n.next_sibling;
        if (!validate_node(s, cast(uint32_t)off, -1, 0, &budget)) return false;
        last = off;
        off = next;
    }
    if ((s.first_root < 0) != (s.last_root < 0)) return false;
    if (s.last_root >= 0 && last != s.last_root) return false;
    return true;
}

/* Копирует сцену из SHM клиента в серверный снимок и валидирует её.
 * Возвращает 1 при валидной сцене. */
int server_snapshot_commit(ClientSlot* slot) {
    if (!slot || !slot.scene) return 0;
    if (slot.scene_shm_size < Scene.sizeof) return 0;
    Scene* src = slot.scene;
    size_t need = calc_scene_size(src.widget_capacity, src.string_capacity);
    if (need < Scene.sizeof || need > slot.scene_shm_size ||
        need > 64u * 1024u * 1024u)
        return 0;
    if (!slot.snapshot || slot.snapshot_size != need) {
        if (slot.snapshot) free(slot.snapshot);
        slot.snapshot = cast(Scene*)malloc(need);
        slot.snapshot_size = slot.snapshot ? need : 0;
        if (!slot.snapshot) return 0;
    }
    memcpy(cast(void*)slot.snapshot, cast(const(void)*)src, need);
    Scene* s = slot.snapshot;
    if (s.widget_count > s.widget_capacity) s.widget_count = s.widget_capacity;
    if (s.string_used > s.string_capacity) s.string_used = s.string_capacity;
    if (!scene_validate(s)) {
        fprintf(stderr, "[GuiServer] client #%u: invalid scene ignored\n",
                slot.id);
        s.first_root = -1;
        s.last_root = -1;
        slot.layout_dirty = 0;
        return 0;
    }
    slot.layout_dirty = 1;
    return 1;
}

void server_layout_scene(Scene* scene, const(ServerFontInfo)* fi,
                         float vw, float vh,
                         int has_image, uint32_t img_w, uint32_t img_h) {
    layout_scene(scene, fi, vw, vh, has_image, img_w, img_h);
}

void server_ensure_layout(Server* s, ClientSlot* slot) {
    if (!s || !slot || !slot.snapshot || !slot.layout_dirty) return;
    int has_image = 0;
    uint32_t iw = 0, ih = 0;
    if (slot.img_buf) {
        has_image = 1;
        iw = slot.img_buf.img_width;
        ih = slot.img_buf.img_height;
    }
    server_layout_scene(slot.snapshot, s.font_info,
                        cast(float)s.win_w, cast(float)s.win_h,
                        has_image, iw, ih);
    slot.layout_dirty = 0;
    s.need_upload = 1;
}

void server_invalidate_layouts(Server* s) {
    if (!s) return;
    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (s.clients[i].active && s.clients[i].snapshot)
            s.clients[i].layout_dirty = 1;
    }
    s.need_upload = 1;
    s.redraw = 1;
}
