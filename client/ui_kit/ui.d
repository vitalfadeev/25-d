/* client/ui_kit/ui.d — декларативная разметка виджетов без GC.
 *
 * Узлы-описания возвращаются по значению и раскрываются в вызовы
 * scene_writer во время ui.build(). Вложенные контейнеры — шаблоны
 * с кортежем детей, поэтому замыкания и динамическая память не нужны.
 */

module client.ui_kit.ui;

import cimports;
import client.runtime.types;
import client.runtime.scene_writer;

/* ======================== Семантические константы ======================== */

enum uint8_t START         = LAYOUT_ALIGN_START;
enum uint8_t CENTER        = LAYOUT_ALIGN_CENTER;
enum uint8_t END           = LAYOUT_ALIGN_END;
enum uint8_t STRETCH       = LAYOUT_ALIGN_STRETCH;
enum uint8_t SPACE_BETWEEN = LAYOUT_ALIGN_SPACE_BETWEEN;

enum uint32_t TEXT       = THEME_ROLE_TEXT;
enum uint32_t TEXT_SOFT  = THEME_ROLE_TEXT_SOFT;
enum uint32_t MUTED      = THEME_ROLE_TEXT_MUTED;
enum uint32_t ON_ACCENT  = THEME_ROLE_TEXT_ON_ACCENT;
enum uint32_t SUCCESS    = THEME_ROLE_SUCCESS;
enum uint32_t DANGER_TEXT = THEME_ROLE_DANGER;

enum uint32_t PRIMARY = THEME_ROLE_BUTTON_PRIMARY;
enum uint32_t DANGER  = THEME_ROLE_BUTTON_DANGER;
enum uint32_t NEUTRAL = THEME_ROLE_BUTTON_NEUTRAL;
enum uint32_t INFO    = THEME_ROLE_BUTTON_INFO;

enum uint32_t SURFACE = THEME_ROLE_SURFACE;
enum uint32_t INPUT   = THEME_ROLE_INPUT;
enum uint32_t LIST    = THEME_ROLE_LISTVIEW;

/* Размер по оси. Обычное значение — фиксированный размер в пикселях;
 * отрицательные значения кодируют wrap/fill/weight. */
alias SizeSpec = float;

enum SizeSpec wrap = -1.0f;
enum SizeSpec fill = -2.0f;

SizeSpec weight(float value) {
    if (value <= 0.0f) value = 1.0f;
    return -3.0f - value;
}

/* ======================== Конфигурация ======================== */

mixin template SizeFields() {
    SizeSpec w = 0.0f;          /* 0 = не задано (wrap), <0 = режим */
    SizeSpec h = 0.0f;
    SizeSpec size = 0.0f;       /* общий режим для обеих осей */
    float minW = 0.0f;
    float minH = 0.0f;
    float maxW = 0.0f;
    float maxH = 0.0f;
}

mixin template LayoutFields() {
    mixin SizeFields;

    float pad   = 0.0f;         /* все стороны */
    float pad_x = -1.0f;        /* левая и правая */
    float pad_y = -1.0f;        /* верхняя и нижняя */
    float pad_l = -1.0f;        /* конкретная сторона */
    float pad_t = -1.0f;
    float pad_r = -1.0f;
    float pad_b = -1.0f;

    uint8_t main = START;
    uint8_t cross = START;
    float gap = 0.0f;
}

struct Box {
    mixin LayoutFields;
}

struct Row {
    mixin LayoutFields;
}

struct Grid {
    mixin LayoutFields;
    int32_t columns = 0;
    float minColWidth = 0.0f;
}

struct Flex {
    mixin LayoutFields;
    float lineGap = 0.0f;
}

struct Text {
    mixin SizeFields;

    float scale = 1.0f;
    uint32_t style = TEXT;
    uint8_t textAlign = START;
    bool wrap = false;
}

struct Button {
    mixin SizeFields;

    uint32_t style = NEUTRAL;
    float glass = 1.0f;
}

struct ListView {
    mixin SizeFields;

    uint32_t style = LIST;
    int32_t selected = 0;
}

struct Rect {
    mixin SizeFields;

    uint32_t style = SURFACE;
    float radius = 0.0f;
}

struct Textline {
    mixin SizeFields;

    uint32_t style = INPUT;
    bool focused = false;
}

struct Image {
    mixin SizeFields;
}

struct Spacer {
    SizeSpec w = fill;
    SizeSpec h = 0.0f;
    SizeSpec size = 0.0f;
}

/* ======================== Узлы-описания ======================== */

struct TextNode {
    const(char)* value;
    Text cfg;
}

struct ButtonNode {
    int32_t id;
    const(char)* label;
    Button cfg;
}

struct ListViewNode {
    int32_t id;
    const(char)*[] items;
    ListView cfg;
}

struct RectNode {
    Rect cfg;
}

struct TextlineNode {
    int32_t id;
    const(char)* value;
    Textline cfg;
}

struct ImageNode {
    Image cfg;
}

struct SpacerNode {
    Spacer cfg;
}

struct ColumnNode(Children...) {
    Box cfg;
    Children children;
}

struct RowNode(Children...) {
    Row cfg;
    Children children;
}

struct StackNode(Children...) {
    Box cfg;
    Children children;
}

struct GridNode(Children...) {
    Grid cfg;
    Children children;
}

struct FlexNode(Children...) {
    Flex cfg;
    Children children;
}

/* Условная группа детей: при false не выводит ничего. */
struct OptionalNode(Children...) {
    bool enabled;
    Children children;
}

/* ======================== Конструкторы узлов ======================== */

TextNode text(const(char)* value, Text cfg) {
    return TextNode(value, cfg);
}

TextNode text(const(char)* value, float scale = 1.0f,
              uint32_t style = TEXT, uint8_t textAlign = START,
              SizeSpec w = 0.0f, SizeSpec h = 0.0f,
              bool wrap = false) {
    Text cfg;
    cfg.scale = scale;
    cfg.style = style;
    cfg.textAlign = textAlign;
    cfg.w = w;
    cfg.h = h;
    cfg.wrap = wrap;
    return TextNode(value, cfg);
}

ButtonNode button(int32_t id, const(char)* label,
                  Button cfg = Button.init) {
    return ButtonNode(id, label, cfg);
}

ButtonNode button(int32_t id, const(char)* label,
                  uint32_t style, SizeSpec w, SizeSpec h,
                  float glass = 1.0f) {
    Button cfg;
    cfg.style = style;
    cfg.w = w;
    cfg.h = h;
    cfg.glass = glass;
    return ButtonNode(id, label, cfg);
}

ListViewNode listView(int32_t id, const(char)*[] items,
                      ListView cfg = ListView.init) {
    return ListViewNode(id, items, cfg);
}

ListViewNode listView(int32_t id, const(char)*[] items,
                      int32_t selected, SizeSpec w, SizeSpec h,
                      float minH = 0.0f) {
    ListView cfg;
    cfg.selected = selected;
    cfg.w = w;
    cfg.h = h;
    cfg.minH = minH;
    return ListViewNode(id, items, cfg);
}

RectNode rect(Rect cfg = Rect.init) {
    return RectNode(cfg);
}

RectNode rect(uint32_t style, float radius = 0.0f,
              SizeSpec w = 0.0f, SizeSpec h = 0.0f) {
    Rect cfg;
    cfg.style = style;
    cfg.radius = radius;
    cfg.w = w;
    cfg.h = h;
    return RectNode(cfg);
}

TextlineNode textline(int32_t id, const(char)* value,
                      Textline cfg = Textline.init) {
    return TextlineNode(id, value, cfg);
}

TextlineNode textline(int32_t id, const(char)* value,
                      uint32_t style, bool focused,
                      SizeSpec w, SizeSpec h) {
    Textline cfg;
    cfg.style = style;
    cfg.focused = focused;
    cfg.w = w;
    cfg.h = h;
    return TextlineNode(id, value, cfg);
}

ImageNode image(Image cfg = Image.init) {
    return ImageNode(cfg);
}

ImageNode image(SizeSpec w, SizeSpec h) {
    Image cfg;
    cfg.w = w;
    cfg.h = h;
    return ImageNode(cfg);
}

SpacerNode spacer(Spacer cfg = Spacer.init) {
    return SpacerNode(cfg);
}

SpacerNode spacer(SizeSpec h) {
    Spacer cfg;
    cfg.h = h;
    return SpacerNode(cfg);
}

ColumnNode!(Children) column(Children...)(Box cfg, Children children)
        if (allUiNodes!Children) {
    return ColumnNode!(Children)(cfg, children);
}

ColumnNode!(Children) column(Children...)(SizeSpec size, uint8_t cross,
                                         Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.size = size;
    cfg.cross = cross;
    return ColumnNode!(Children)(cfg, children);
}

ColumnNode!(Children) column(Children...)(SizeSpec w, float gap,
                                         uint8_t cross,
                                         Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.gap = gap;
    cfg.cross = cross;
    return ColumnNode!(Children)(cfg, children);
}

ColumnNode!(Children) column(Children...)(SizeSpec size, uint8_t cross,
                                         float pad, float gap,
                                         Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.size = size;
    cfg.cross = cross;
    cfg.pad = pad;
    cfg.gap = gap;
    return ColumnNode!(Children)(cfg, children);
}

ColumnNode!(Children) column(Children...)(SizeSpec w, SizeSpec h,
                                         float pad, float gap,
                                         Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.h = h;
    cfg.pad = pad;
    cfg.gap = gap;
    return ColumnNode!(Children)(cfg, children);
}

ColumnNode!(Children) column(Children...)(SizeSpec w, SizeSpec h,
                                         uint8_t main, uint8_t cross,
                                         float pad_l, float pad_t,
                                         float pad_r, float pad_b,
                                         Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.h = h;
    cfg.main = main;
    cfg.cross = cross;
    cfg.pad_l = pad_l;
    cfg.pad_t = pad_t;
    cfg.pad_r = pad_r;
    cfg.pad_b = pad_b;
    return ColumnNode!(Children)(cfg, children);
}

RowNode!(Children) row(Children...)(Row cfg, Children children)
        if (allUiNodes!Children) {
    return RowNode!(Children)(cfg, children);
}

RowNode!(Children) row(Children...)(SizeSpec w, uint8_t cross,
                                    float pad_t, float pad_b,
                                    Children children)
        if (allUiNodes!Children) {
    Row cfg;
    cfg.w = w;
    cfg.cross = cross;
    cfg.pad_t = pad_t;
    cfg.pad_b = pad_b;
    return RowNode!(Children)(cfg, children);
}

RowNode!(Children) row(Children...)(SizeSpec w, float gap,
                                    Children children)
        if (allUiNodes!Children) {
    Row cfg;
    cfg.w = w;
    cfg.gap = gap;
    return RowNode!(Children)(cfg, children);
}

RowNode!(Children) row(Children...)(SizeSpec w, SizeSpec h,
                                    uint8_t main, uint8_t cross,
                                    float pad_x, float gap,
                                    Children children)
        if (allUiNodes!Children) {
    Row cfg;
    cfg.w = w;
    cfg.h = h;
    cfg.main = main;
    cfg.cross = cross;
    cfg.pad_x = pad_x;
    cfg.gap = gap;
    return RowNode!(Children)(cfg, children);
}

StackNode!(Children) stack(Children...)(Box cfg, Children children)
        if (allUiNodes!Children) {
    return StackNode!(Children)(cfg, children);
}

StackNode!(Children) stack(Children...)(SizeSpec w,
                                       uint8_t main, uint8_t cross,
                                       Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.main = main;
    cfg.cross = cross;
    return StackNode!(Children)(cfg, children);
}

StackNode!(Children) stack(Children...)(SizeSpec w, SizeSpec h,
                                       uint8_t main, uint8_t cross,
                                       Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.h = h;
    cfg.main = main;
    cfg.cross = cross;
    return StackNode!(Children)(cfg, children);
}

StackNode!(Children) stack(Children...)(SizeSpec w, SizeSpec h,
                                       uint8_t main, uint8_t cross,
                                       float pad, Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.h = h;
    cfg.main = main;
    cfg.cross = cross;
    cfg.pad = pad;
    return StackNode!(Children)(cfg, children);
}

private template isUiNode(T) {
    static if (is(T == TextNode) || is(T == ButtonNode) ||
               is(T == ListViewNode) || is(T == RectNode) ||
               is(T == TextlineNode) || is(T == ImageNode) ||
               is(T == SpacerNode)) {
        enum bool isUiNode = true;
    } else static if (is(T == ColumnNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else static if (is(T == RowNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else static if (is(T == StackNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else static if (is(T == GridNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else static if (is(T == FlexNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else static if (is(T == OptionalNode!Args, Args...)) {
        enum bool isUiNode = true;
    } else {
        enum bool isUiNode = false;
    }
}

private template allUiNodes(T...) {
    static if (T.length == 0) {
        enum bool allUiNodes = true;
    } else {
        enum bool allUiNodes = isUiNode!(T[0]) && allUiNodes!(T[1 .. $]);
    }
}

StackNode!(Children) stack(Children...)(SizeSpec w, SizeSpec h,
                                       Children children)
        if (allUiNodes!Children) {
    Box cfg;
    cfg.w = w;
    cfg.h = h;
    return StackNode!(Children)(cfg, children);
}

GridNode!(Children) grid(Children...)(Grid cfg, Children children)
        if (allUiNodes!Children) {
    return GridNode!(Children)(cfg, children);
}

FlexNode!(Children) flex(Children...)(Flex cfg, Children children)
        if (allUiNodes!Children) {
    return FlexNode!(Children)(cfg, children);
}

OptionalNode!(Children) when(Children...)(bool enabled, Children children)
        if (allUiNodes!Children) {
    return OptionalNode!(Children)(enabled, children);
}

/* ======================== Раскрытие в сцену ======================== */

private struct AxisSize {
    uint8_t mode;
    float value;
    float weight;
}

private struct EdgeInsets {
    float l, t, r, b;
}

private const float WEIGHT_BASE = -3.0f;

private AxisSize resolveAxis(SizeSpec axis, SizeSpec common) {
    SizeSpec v = axis != 0.0f ? axis : common;
    if (v == 0.0f) v = wrap;

    if (v <= WEIGHT_BASE) {
        return AxisSize(SIZE_WEIGHT, 0.0f, -v + WEIGHT_BASE);
    }
    if (v == fill) return AxisSize(SIZE_FILL, 0.0f, 0.0f);
    if (v == wrap || v < 0.0f) return AxisSize(SIZE_WRAP, 0.0f, 0.0f);
    return AxisSize(SIZE_FIXED, v, 0.0f);
}

private void applySize(T)(WidgetNode* node, const ref T cfg) {
    if (!node) return;

    AxisSize w = resolveAxis(cfg.w, cfg.size);
    AxisSize h = resolveAxis(cfg.h, cfg.size);
    scene_node_set_size(node, w.mode, w.value, h.mode, h.value);

    if (w.mode == SIZE_WEIGHT) scene_node_set_weight(node, w.weight);
    else if (h.mode == SIZE_WEIGHT) scene_node_set_weight(node, h.weight);

    if (cfg.minW != 0.0f || cfg.minH != 0.0f ||
        cfg.maxW != 0.0f || cfg.maxH != 0.0f) {
        scene_node_set_limits(node, cfg.minW, cfg.minH,
                              cfg.maxW, cfg.maxH);
    }
}

private EdgeInsets paddingOf(T)(const ref T cfg) {
    EdgeInsets p;
    p.l = cfg.pad_l >= 0.0f ? cfg.pad_l
          : (cfg.pad_x >= 0.0f ? cfg.pad_x : cfg.pad);
    p.t = cfg.pad_t >= 0.0f ? cfg.pad_t
          : (cfg.pad_y >= 0.0f ? cfg.pad_y : cfg.pad);
    p.r = cfg.pad_r >= 0.0f ? cfg.pad_r
          : (cfg.pad_x >= 0.0f ? cfg.pad_x : cfg.pad);
    p.b = cfg.pad_b >= 0.0f ? cfg.pad_b
          : (cfg.pad_y >= 0.0f ? cfg.pad_y : cfg.pad);
    return p;
}

private void emitChildren(Children...)(Client* cli, ref Children children) {
    static foreach (i; 0 .. Children.length) {
        emit(cli, children[i]);
    }
}

private void emitLayout(Cfg, Children...)(uint16_t kind, Client* cli,
                                            const ref Cfg cfg,
                                            ref Children children) {
    EdgeInsets p = paddingOf(cfg);
    WidgetNode* node = scene_layout_begin(
        cli, kind, cfg.main, cfg.cross,
        p.l, p.t, p.r, p.b, cfg.gap);
    if (!node) return;

    applySize(node, cfg);
    emitChildren(cli, children);
    scene_layout_end(cli);
}

void emit(Client* cli, ref TextNode node) {
    WidgetNode* w = scene_add_text_ex(
        cli, WIDGET_ID_NONE, node.value,
        node.cfg.scale, node.cfg.style, node.cfg.textAlign);
    if (!w) return;

    applySize(w, node.cfg);
    if (node.cfg.wrap)
        scene_node_set_text_mode(w, TEXT_MODE_WRAP);
}

void emit(Client* cli, ref ButtonNode node) {
    WidgetNode* w;
    if (node.cfg.glass != 1.0f) {
        w = scene_add_button_glass(
            cli, node.id, 0.0f, 0.0f, 0.0f, 0.0f,
            node.cfg.style, node.label, node.cfg.glass);
    } else {
        w = scene_add_button(
            cli, node.id, 0.0f, 0.0f, 0.0f, 0.0f,
            node.cfg.style, node.label);
    }
    if (w) applySize(w, node.cfg);
}

void emit(Client* cli, ref ListViewNode node) {
    WidgetNode* w = scene_add_listview(
        cli, node.id, 0.0f, 0.0f, 0.0f, 0.0f,
        node.cfg.style, node.cfg.selected,
        node.items.ptr, cast(int)node.items.length);
    if (w) applySize(w, node.cfg);
}

void emit(Client* cli, ref RectNode node) {
    WidgetNode* w = scene_add_rect(
        cli, WIDGET_ID_NONE, 0.0f, 0.0f, 0.0f, 0.0f,
        node.cfg.radius, node.cfg.style);
    if (w) applySize(w, node.cfg);
}

void emit(Client* cli, ref TextlineNode node) {
    WidgetNode* w = scene_add_textline(
        cli, node.id, 0.0f, 0.0f, 0.0f, 0.0f,
        node.cfg.style, node.cfg.focused ? 1 : 0, node.value);
    if (w) applySize(w, node.cfg);
}

void emit(Client* cli, ref ImageNode node) {
    WidgetNode* w = scene_add_image(cli, WIDGET_ID_NONE,
                                    0.0f, 0.0f, 0.0f, 0.0f);
    if (w) applySize(w, node.cfg);
}

void emit(Client* cli, ref SpacerNode node) {
    WidgetNode* w = scene_layout_begin(
        cli, LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
        0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    if (!w) return;

    AxisSize ws = resolveAxis(node.cfg.w, node.cfg.size);
    AxisSize hs = resolveAxis(node.cfg.h, node.cfg.size);
    scene_node_set_size(w, ws.mode, ws.value, hs.mode, hs.value);
    if (ws.mode == SIZE_WEIGHT) scene_node_set_weight(w, ws.weight);
    else if (hs.mode == SIZE_WEIGHT) scene_node_set_weight(w, hs.weight);
    scene_layout_end(cli);
}

void emit(Children...)(Client* cli, ref ColumnNode!(Children) node) {
    emitLayout(LAYOUT_COLUMN, cli, node.cfg, node.children);
}

void emit(Children...)(Client* cli, ref RowNode!(Children) node) {
    emitLayout(LAYOUT_ROW, cli, node.cfg, node.children);
}

void emit(Children...)(Client* cli, ref StackNode!(Children) node) {
    emitLayout(LAYOUT_STACK, cli, node.cfg, node.children);
}

void emit(Children...)(Client* cli, ref GridNode!(Children) node) {
    EdgeInsets p = paddingOf(node.cfg);
    WidgetNode* n = scene_layout_grid_begin(
        cli, node.cfg.main, node.cfg.cross,
        p.l, p.t, p.r, p.b, node.cfg.gap,
        node.cfg.columns, node.cfg.minColWidth);
    if (!n) return;

    applySize(n, node.cfg);
    emitChildren(cli, node.children);
    scene_layout_end(cli);
}

void emit(Children...)(Client* cli, ref FlexNode!(Children) node) {
    EdgeInsets p = paddingOf(node.cfg);
    WidgetNode* n = scene_layout_flex_begin(
        cli, node.cfg.main, node.cfg.cross,
        p.l, p.t, p.r, p.b, node.cfg.gap, node.cfg.lineGap);
    if (!n) return;

    applySize(n, node.cfg);
    emitChildren(cli, node.children);
    scene_layout_end(cli);
}

void emit(Children...)(Client* cli, ref OptionalNode!(Children) node) {
    if (!node.enabled) return;
    emitChildren(cli, node.children);
}

void build(Root)(Client* cli, auto ref Root root) {
    emit(cli, root);
}