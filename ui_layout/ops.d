/* ui_layout/ops.d — реестр видов layout.
 * Новый layout = константа/структура в protocol/scene.h + модуль
 * ui_layout/<kind>.d + строка в этой таблице. */

module ui_layout.ops;

import cimports;
import ui_layout.types;
import ui_layout.column;
import ui_layout.row;
import ui_layout.stack;
import ui_layout.grid;
import ui_layout.flex;
import ui_layout.absolute;

private immutable LayoutOps OPS_COLUMN = LayoutOps(
    LayoutHeader.sizeof, &column_validate, &column_measure, &column_arrange);
private immutable LayoutOps OPS_ROW = LayoutOps(
    LayoutHeader.sizeof, &row_validate, &row_measure, &row_arrange);
private immutable LayoutOps OPS_STACK = LayoutOps(
    LayoutHeader.sizeof, &stack_validate, &stack_measure, &stack_arrange);
private immutable LayoutOps OPS_GRID = LayoutOps(
    GridParams.sizeof, &grid_validate, &grid_measure, &grid_arrange);
private immutable LayoutOps OPS_FLEX = LayoutOps(
    FlexParams.sizeof, &flex_validate, &flex_measure, &flex_arrange);
private immutable LayoutOps OPS_ABSOLUTE = LayoutOps(
    LayoutHeader.sizeof, &absolute_validate, &absolute_measure, &absolute_arrange);

const(LayoutOps)* layout_ops(uint32_t kind) {
    switch (kind) {
        case LAYOUT_COLUMN:   return &OPS_COLUMN;
        case LAYOUT_ROW:      return &OPS_ROW;
        case LAYOUT_STACK:    return &OPS_STACK;
        case LAYOUT_GRID:     return &OPS_GRID;
        case LAYOUT_FLEX:     return &OPS_FLEX;
        case LAYOUT_ABSOLUTE: return &OPS_ABSOLUTE;
        default:              return null;
    }
}
