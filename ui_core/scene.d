/* ui_core/scene.d — доступ к арене сцены и обход виджетов. */

module ui_core.scene;

import cimports;

size_t calc_scene_size(uint32_t widget_cap, uint32_t str_cap) {
    return Scene.sizeof + cast(size_t)widget_cap + cast(size_t)str_cap;
}

private ubyte* scene_data(Scene* s) {
    return cast(ubyte*)s + Scene.sizeof;
}

private const(ubyte)* scene_const_data(const(Scene)* s) {
    return cast(const(ubyte)*)s + Scene.sizeof;
}

Widget* scene_widgets(Scene* s) {
    return cast(Widget*)scene_data(s);
}

ubyte* scene_strings(Scene* s) {
    return scene_data(s) + s.widget_capacity;
}

Widget* scene_widget_at(Scene* s, uint32_t off) {
    return cast(Widget*)(scene_data(s) + off);
}

const(Widget)* scene_const_widget_at(const(Scene)* s, uint32_t off) {
    return cast(const(Widget)*)(scene_const_data(s) + off);
}

uint scene_widgets_used(const(Scene)* s) {
    uint used = s.widget_count;
    if (used > s.widget_capacity) used = s.widget_capacity;
    return used;
}

/* Проверяет границы записи виджета. Возвращает false на битых данных. */
bool scene_widget_bounds(const(Scene)* s, uint32_t off,
                         ref const(Widget)* w) {
    uint used = scene_widgets_used(s);
    if (off + Widget.sizeof > used) return false;
    w = scene_const_widget_at(s, off);
    uint total = w.size;
    if (total < Widget.sizeof || off + total > used) return false;
    return true;
}
