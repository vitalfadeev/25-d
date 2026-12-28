/* ui_widget/types.d — контракт операций виджета для таблицы ui_widget/ops.d. */

module ui_widget.types;

import cimports;
import ui_core.canvas;
import ui_layout.types;

struct ListviewScroll {
    int32_t widget_id;
    float   visual_index;
}

alias WidgetHitFn = bool function(const(WidgetNode)* w, float mx, float my);
alias WidgetExpandFn = void function(UiCanvas* c, const(ServerFontInfo)* fi,
                                     const(ubyte)* strings, uint string_used,
                                     const(WidgetNode)* w,
                                     const(ListviewScroll)* scrolls,
                                     uint scroll_count);
alias WidgetMeasureFn = LayoutSize function(LayoutCtx* ctx,
                                            const(WidgetNode)* w,
                                            float avail_w, float avail_h);

struct WidgetOps {
    WidgetHitFn     hit;
    WidgetExpandFn  expand;
    WidgetMeasureFn measure;
}
