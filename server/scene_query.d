/* server/scene_query.d — hit-test и разворачивание сцены через ui_widget/ops. */

module server.scene_query;

import cimports;
import ui_core.scene;
import ui_core.canvas;
import ui_widget.ops;
import ui_widget.types;

int scene_hit_test(Scene* scene, float mx, float my) {
    if (!scene) return -1;
    uint used = scene_widgets_used(scene);
    int found = -1;
    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* w;
        if (!scene_widget_bounds(scene, off, w)) break;
        const(WidgetOps)* ops = widget_ops(w.type);
        if (ops && ops.hit && ops.hit(w, mx, my))
            found = cast(int)off; /* последний (верхний) победит */
        off += w.size;
    }
    return found;
}

void scene_expand_widgets(UiCanvas* c, const(ServerFontInfo)* fi, Scene* scene,
                          const(ListviewScroll)* scrolls, uint scroll_count) {
    if (!c || !fi || !scene) return;
    const(ubyte)* strings = scene_strings(scene);
    uint su = scene.string_used;
    uint used = scene_widgets_used(scene);

    uint off = 0;
    while (off + Widget.sizeof <= used) {
        const(Widget)* w;
        if (!scene_widget_bounds(scene, off, w)) break;
        const(WidgetOps)* ops = widget_ops(w.type);
        if (ops && ops.expand)
            ops.expand(c, fi, strings, su, w, scrolls, scroll_count);
        off += w.size;
    }
}
