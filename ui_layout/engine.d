/* ui_layout/engine.d — два прохода раскладки: measure снизу вверх и
 * arrange сверху вниз. Работает по серверному снимку сцены. */

module ui_layout.engine;

import cimports;
import ui_core.scene;
import ui_widget.ops;
import ui_widget.types;
import ui_layout.types;
import ui_layout.ops;

private LayoutSize measure_node(LayoutCtx* ctx, const(WidgetNode)* node,
                                float avail_w, float avail_h);
private void arrange_node(LayoutCtx* ctx, WidgetNode* node,
                          float x, float y, float w, float h);

private LayoutSize measure_child_cb(LayoutCtx* ctx, const(WidgetNode)* node,
                                    float avail_w, float avail_h) {
    return measure_node(ctx, node, avail_w, avail_h);
}

private void arrange_child_cb(LayoutCtx* ctx, WidgetNode* node,
                              float x, float y, float w, float h) {
    arrange_node(ctx, node, x, y, w, h);
}

private const(LayoutOps)* node_layout_ops(const(WidgetNode)* node, int warn) {
    if (!node || node.size < cast(uint32_t)LayoutWidget.sizeof) return null;
    const(LayoutWidget)* lw = cast(const(LayoutWidget)*)node;
    const(LayoutOps)* ops = layout_ops(lw.h.kind);
    if (!ops) {
        if (warn)
            fprintf(stderr, "[layout] неизвестный kind=%u — fallback STACK\n",
                    cast(uint)lw.h.kind);
        ops = layout_ops(LAYOUT_STACK);
    }
    if (!ops) return null;
    if (node.size < cast(uint32_t)WidgetNode.sizeof + ops.min_payload)
        return null;
    if (ops.validate && !ops.validate(node, node.size)) return null;
    return ops;
}

private LayoutSize measure_node(LayoutCtx* ctx, const(WidgetNode)* node,
                                float avail_w, float avail_h) {
    if (!node || layout_hidden(node)) return layout_size(0.0f, 0.0f);

    LayoutSize content = layout_size(0.0f, 0.0f);
    if (node.type == WIDGET_LAYOUT) {
        const(LayoutOps)* ops = node_layout_ops(node, 1);
        float mw = node.w_mode == SIZE_FIXED ? node.w_value : avail_w;
        float mh = node.h_mode == SIZE_FIXED ? node.h_value : avail_h;
        if (mw < 0.0f) mw = 0.0f;
        if (mh < 0.0f) mh = 0.0f;
        if (ops && ops.measure)
            content = ops.measure(ctx, node, mw, mh);
    } else {
        const(WidgetOps)* wops = widget_ops(node.type);
        if (wops && wops.measure)
            content = wops.measure(ctx, node, avail_w, avail_h);
    }

    float w, h;
    switch (node.w_mode) {
        case SIZE_FIXED:  w = node.w_value; break;
        case SIZE_WRAP:   w = content.w; break;
        case SIZE_FILL:   w = content.w; break;
        case SIZE_WEIGHT: w = content.w; break;
        default:          w = content.w; break;
    }
    switch (node.h_mode) {
        case SIZE_FIXED:  h = node.h_value; break;
        case SIZE_WRAP:   h = content.h; break;
        case SIZE_FILL:   h = content.h; break;
        case SIZE_WEIGHT: h = content.h; break;
        default:          h = content.h; break;
    }
    w = layout_clamp(w, node.min_w, node.max_w);
    h = layout_clamp(h, node.min_h, node.max_h);

    WidgetNode* mut = cast(WidgetNode*)node;
    mut.w = w;
    mut.h = h;
    return layout_size(w, h);
}

private void arrange_node(LayoutCtx* ctx, WidgetNode* node,
                          float x, float y, float w, float h) {
    if (!node) return;
    node.x = x;
    node.y = y;
    node.w = w;
    node.h = h;
    if (node.type == WIDGET_LAYOUT) {
        const(LayoutOps)* ops = node_layout_ops(node, 0);
        if (ops && ops.arrange)
            ops.arrange(ctx, node, x, y, w, h);
    }
}

void layout_scene(Scene* scene, const(ServerFontInfo)* fi,
                  float viewport_w, float viewport_h,
                  int has_image, uint32_t image_w, uint32_t image_h) {
    if (!scene) return;
    if (viewport_w < 0.0f) viewport_w = 0.0f;
    if (viewport_h < 0.0f) viewport_h = 0.0f;

    LayoutCtx ctx;
    memset(&ctx, 0, LayoutCtx.sizeof);
    ctx.scene = scene;
    ctx.font = fi;
    ctx.viewport_w = viewport_w;
    ctx.viewport_h = viewport_h;
    ctx.has_image = has_image;
    ctx.image_w = image_w;
    ctx.image_h = image_h;
    ctx.measure_child = &measure_child_cb;
    ctx.arrange_child = &arrange_child_cb;

    for (int32_t off = scene.first_root; off >= 0; ) {
        const(WidgetNode)* node = layout_node_const(&ctx, off);
        if (!node) break;
        int32_t next = node.next_sibling;
        if (layout_hidden(node)) {
            WidgetNode* mut = cast(WidgetNode*)node;
            mut.w = 0.0f;
            mut.h = 0.0f;
            off = next;
            continue;
        }
        LayoutSize pref = measure_node(&ctx, node, viewport_w, viewport_h);
        float w, h;
        if (node.w_mode == SIZE_FILL || node.w_mode == SIZE_WEIGHT)
            w = viewport_w;
        else
            w = pref.w;
        if (node.h_mode == SIZE_FILL || node.h_mode == SIZE_WEIGHT)
            h = viewport_h;
        else
            h = pref.h;
        w = layout_clamp(w, node.min_w, node.max_w);
        h = layout_clamp(h, node.min_h, node.max_h);
        float x = 0.0f, y = 0.0f;
        if ((node.flags & NODE_FLAG_MANUAL_POS) != 0) {
            x = node.x_value;
            y = node.y_value;
        }
        arrange_node(&ctx, cast(WidgetNode*)node, x, y, w, h);
        off = next;
    }
}
