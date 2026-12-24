/* ui_widget/ops.d — таблица операций виджетов.
 * Новый виджет = запись в protocol/scene.h + модуль с hit/expand/measure + строка здесь. */

module ui_widget.ops;

import cimports;
import ui_widget.types;
import ui_widget.rect;
import ui_widget.text;
import ui_widget.button;
import ui_widget.listview;
import ui_widget.image;
import ui_widget.textline;

private immutable WidgetOps OPS_RECT = WidgetOps(
    &rect_widget_hit, &rect_widget_expand, &rect_widget_measure);
private immutable WidgetOps OPS_TEXT = WidgetOps(
    &text_widget_hit, &text_widget_expand, &text_widget_measure);
private immutable WidgetOps OPS_BUTTON = WidgetOps(
    &button_widget_hit, &button_widget_expand, &button_widget_measure);
private immutable WidgetOps OPS_LISTVIEW = WidgetOps(
    &listview_widget_hit, &listview_widget_expand, &listview_widget_measure);
private immutable WidgetOps OPS_IMAGE = WidgetOps(
    &image_widget_hit, &image_widget_expand, &image_widget_measure);
private immutable WidgetOps OPS_TEXTLINE = WidgetOps(
    &textline_widget_hit, &textline_widget_expand, &textline_widget_measure);

const(WidgetOps)* widget_ops(uint type) {
    switch (type) {
        case WIDGET_RECT:     return &OPS_RECT;
        case WIDGET_TEXT:     return &OPS_TEXT;
        case WIDGET_BUTTON:   return &OPS_BUTTON;
        case WIDGET_LISTVIEW: return &OPS_LISTVIEW;
        case WIDGET_IMAGE:    return &OPS_IMAGE;
        case WIDGET_TEXTLINE: return &OPS_TEXTLINE;
        default:              return null;
    }
}
