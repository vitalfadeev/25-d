/* ui_core/scene.d — доступ к арене сцены и обход дерева узлов. */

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

WidgetNode* scene_widgets(Scene* s) {
    return cast(WidgetNode*)scene_data(s);
}

ubyte* scene_strings(Scene* s) {
    return scene_data(s) + s.widget_capacity;
}

WidgetNode* scene_widget_at(Scene* s, uint32_t off) {
    return cast(WidgetNode*)(scene_data(s) + off);
}

const(WidgetNode)* scene_const_widget_at(const(Scene)* s, uint32_t off) {
    return cast(const(WidgetNode)*)(scene_const_data(s) + off);
}

uint scene_widgets_used(const(Scene)* s) {
    uint used = s.widget_count;
    if (used > s.widget_capacity) used = s.widget_capacity;
    return used;
}

/* Проверяет границы записи узла. Возвращает false на битых данных. */
bool scene_node_bounds(const(Scene)* s, uint32_t off,
                       ref const(WidgetNode)* n) {
    if (!s) return false;
    uint used = scene_widgets_used(s);
    if (off + WidgetNode.sizeof > used) return false;
    n = scene_const_widget_at(s, off);
    uint total = n.size;
    if (total < WidgetNode.sizeof || total > used - off) return false;
    return true;
}

alias SceneWalkFn = bool function(void* ctx, Scene* scene,
                                  uint32_t off, WidgetNode* node);

private bool walk_chain(Scene* scene, int32_t off, SceneWalkFn fn, void* ctx,
                        int depth) {
    if (depth > 64) return false;
    while (off >= 0) {
        const(WidgetNode)* cn;
        if (!scene_node_bounds(scene, cast(uint32_t)off, cn)) break;
        WidgetNode* n = scene_widget_at(scene, cast(uint32_t)off);
        if ((n.flags & NODE_FLAG_HIDDEN) != 0) {
            off = n.next_sibling;
            continue;
        }
        if (fn(ctx, scene, cast(uint32_t)off, n)) return true;
        if (n.first_child >= 0) {
            if (walk_chain(scene, n.first_child, fn, ctx, depth + 1))
                return true;
        }
        off = n.next_sibling;
    }
    return false;
}

/* Предобход дерева (родитель раньше детей). fn возвращает true — стоп. */
void scene_walk_nodes(Scene* scene, SceneWalkFn fn, void* ctx) {
    if (!scene || !fn) return;
    walk_chain(scene, scene.first_root, fn, ctx, 0);
}
