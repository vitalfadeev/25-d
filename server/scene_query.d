/* server/scene_query.d — hit-test и разворачивание сцены через ui_widget/ops. */

module server.scene_query;

import cimports;
import ui_core.scene;
import ui_core.canvas;
import ui_widget.ops;
import ui_widget.types;

/* Обход в обратном порядке отрисовки: более поздние узлы побеждают. */
private int hit_chain(Scene* scene, int32_t off, float mx, float my,
                      int depth, uint* budget) {
    if (depth > 64) return -1;
    int found = -1;
    while (off >= 0) {
        if (*budget == 0) break;
        (*budget)--;
        const(WidgetNode)* n;
        if (!scene_node_bounds(scene, cast(uint32_t)off, n)) break;
        int32_t next = n.next_sibling;
        if ((n.flags & NODE_FLAG_HIDDEN) != 0) {
            off = next;
            continue;
        }

        const(WidgetOps)* ops = widget_ops(n.type);
        if (ops && ops.hit && ops.hit(n, mx, my))
            found = off;

        if (n.first_child >= 0) {
            int h = hit_chain(scene, n.first_child, mx, my,
                              depth + 1, budget);
            if (h >= 0) found = h;
        }
        off = next;
    }
    return found;
}

int scene_hit_test(Scene* scene, float mx, float my) {
    if (!scene) return -1;
    uint budget = scene_widgets_used(scene) / WidgetNode.sizeof + 2;
    return hit_chain(scene, scene.first_root, mx, my, 0, &budget);
}

private struct ExpandCtx {
    UiCanvas* canvas;
    const(ServerFontInfo)* fi;
    const(ubyte)* strings;
    uint string_used;
    const(ListviewScroll)* scrolls;
    uint scroll_count;
}

private bool expand_cb(void* ctx, Scene* scene, uint32_t off, WidgetNode* n) {
    cast(void)scene; cast(void)off;
    ExpandCtx* ec = cast(ExpandCtx*)ctx;
    const(WidgetOps)* ops = widget_ops(n.type);
    if (ops && ops.expand)
        ops.expand(ec.canvas, ec.fi, ec.strings, ec.string_used, n,
                   ec.scrolls, ec.scroll_count);
    return false;
}

void scene_expand_widgets(UiCanvas* c, const(ServerFontInfo)* fi, Scene* scene,
                          const(ListviewScroll)* scrolls, uint scroll_count) {
    if (!c || !fi || !scene) return;
    ExpandCtx ec;
    ec.canvas = c;
    ec.fi = fi;
    ec.strings = scene_strings(scene);
    ec.string_used = scene.string_used;
    ec.scrolls = scrolls;
    ec.scroll_count = scroll_count;
    scene_walk_nodes(scene, &expand_cb, &ec);
}
