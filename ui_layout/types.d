/* ui_layout/types.d — контракт layout-движка: размеры, контекст, таблица операций. */

module ui_layout.types;

import cimports;

struct LayoutSize {
    float w, h;
}

alias LayoutMeasureChildFn = LayoutSize function(LayoutCtx* ctx,
                                                 const(WidgetNode)* node,
                                                 float avail_w, float avail_h);
alias LayoutArrangeChildFn = void function(LayoutCtx* ctx, WidgetNode* node,
                                           float x, float y, float w, float h);

/* Контекст раскладки: метрики шрифта, viewport, картинка и обратные
 * вызовы движка для рекурсивного measure/arrange дочерних узлов. */
struct LayoutCtx {
    Scene* scene;
    const(ServerFontInfo)* font;
    float viewport_w, viewport_h;
    int has_image;
    uint32_t image_w, image_h;
    LayoutMeasureChildFn measure_child;
    LayoutArrangeChildFn arrange_child;
}

alias LayoutValidateFn = bool function(const(WidgetNode)* node, uint32_t size);
alias LayoutMeasureFn = LayoutSize function(LayoutCtx* ctx,
                                            const(WidgetNode)* node,
                                            float avail_w, float avail_h);
alias LayoutArrangeFn = void function(LayoutCtx* ctx, WidgetNode* node,
                                      float x, float y, float w, float h);

struct LayoutOps {
    uint32_t min_payload;   /* минимум байт payload после WidgetNode */
    LayoutValidateFn validate;
    LayoutMeasureFn  measure;
    LayoutArrangeFn  arrange;
}

const(WidgetNode)* layout_node_const(const(LayoutCtx)* ctx, int32_t off) {
    if (!ctx || !ctx.scene || off < 0) return null;
    return cast(const(WidgetNode)*)(
        cast(const(ubyte)*)ctx.scene + Scene.sizeof + cast(size_t)off);
}

WidgetNode* layout_node(LayoutCtx* ctx, int32_t off) {
    if (!ctx || !ctx.scene || off < 0) return null;
    return cast(WidgetNode*)(
        cast(ubyte*)ctx.scene + Scene.sizeof + cast(size_t)off);
}

float layout_clamp(float v, float min_v, float max_v) {
    if (max_v > 0.0f && v > max_v) v = max_v;
    if (v < min_v) v = min_v;
    return v;
}

LayoutSize layout_size(float w, float h) {
    return LayoutSize(w, h);
}

bool layout_hidden(const(WidgetNode)* n) {
    return (n.flags & NODE_FLAG_HIDDEN) != 0;
}

bool layout_flexible(uint8_t mode) {
    return mode == SIZE_FILL || mode == SIZE_WEIGHT;
}

float layout_weight(const(WidgetNode)* n) {
    return n.weight > 0.0f ? n.weight : 1.0f;
}

uint8_t layout_align_cross(uint8_t mode) {
    if (mode == LAYOUT_ALIGN_SPACE_BETWEEN) return LAYOUT_ALIGN_START;
    return mode;
}

float layout_align_pos(uint8_t mode, float span, float size) {
    switch (mode) {
        case LAYOUT_ALIGN_CENTER: return (span - size) * 0.5f;
        case LAYOUT_ALIGN_END:    return span - size;
        default:                  return 0.0f;
    }
}
