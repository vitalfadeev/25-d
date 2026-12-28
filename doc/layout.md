# Layout (серверная раскладка): краткий гайд

В этой версии геометрию считает **сервер**. Клиент строит декларативное дерево узлов (контейнеры + виджеты) и задаёт ограничения размеров; координаты `x/y/w/h` заполняются на сервере при `COMMIT`/resize/изменении intrinsic-данных.

## Базовая идея

```d
scene_begin(cli);

WidgetNode* root = scene_layout_begin(
    cli,
    LAYOUT_COLUMN,            // вид layout
    LAYOUT_ALIGN_START,       // main_align
    LAYOUT_ALIGN_STRETCH,     // cross_align
    16, 16, 16, 16,           // padding: left, top, right, bottom
    12                        // gap
);
scene_node_set_size(root, SIZE_FILL, 0, SIZE_FILL, 0); // занять весь viewport

scene_add_text_ex(cli, WIDGET_ID_NONE, "Заголовок", 1.0f, 0xFFFFFFFFu, 1);

WidgetNode* btn = scene_add_button(cli, 1, 0,0,0,0, 0xFFFFFFFFu, 0x2563EBFFu, "OK");
scene_node_set_size(btn, SIZE_FIXED, 220, SIZE_FIXED, 52);

scene_layout_end(cli); // закрыть root
client_commit(cli);
```

Важно: каждый `scene_layout_begin*` должен быть закрыт `scene_layout_end()`.

## Узел (общие свойства)

У всех узлов есть:
- `w_mode / w_value` — размер по ширине
- `h_mode / h_value` — размер по высоте
- `weight` — вес для `SIZE_WEIGHT`
- `min_w/min_h/max_w/max_h` — ограничения (`max_* = 0` значит “без лимита”)
- `x_value/y_value` — позиция для `LAYOUT_ABSOLUTE` (и ручная позиция корня)

Режимы размера:

```d
SIZE_FIXED   // точный размер = *_value
SIZE_WRAP    // по содержимому (intrinsic/children)
SIZE_FILL    // занять доступное место родителя
SIZE_WEIGHT  // доля свободного места (вместе с weight)
```

API:

```d
scene_node_set_size(node, SIZE_FILL, 0.0f, SIZE_FIXED, 56.0f);
scene_node_set_weight(node, 1.0f);
scene_node_set_limits(node, 0.0f, 120.0f, 640.0f, 0.0f);
scene_node_set_pos(node, 10.0f, 20.0f); // для ABSOLUTE/ручной позиции
```

## Контейнеры

Общий конструктор:

```d
WidgetNode* scene_layout_begin(
    Client* cli,
    uint16_t kind,
    uint8_t main_align,
    uint8_t cross_align,
    float pad_l, float pad_t, float pad_r, float pad_b,
    float gap
);
```

Выравнивание:
- `LAYOUT_ALIGN_START`
- `LAYOUT_ALIGN_CENTER`
- `LAYOUT_ALIGN_END`
- `LAYOUT_ALIGN_STRETCH`
- `LAYOUT_ALIGN_SPACE_BETWEEN` (по главной оси)

### 1) Column (вертикально)

```d
WidgetNode* col = scene_layout_begin(cli,
    LAYOUT_COLUMN, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
    24, 24, 24, 24, 12);
scene_node_set_size(col, SIZE_FILL, 0, SIZE_FILL, 0);

WidgetNode* title = scene_add_text_ex(cli, -1, "Настройки", 1.2f, 0xFFFFFFFFu, 0);

WidgetNode* list = scene_add_listview(cli, 100, 0,0,0,0,
    0xF97316FFu, 0x1A222EFFu, 0xFFFFFFFFu, 0xF97316FFu,
    0, items.ptr, item_count);
scene_node_set_size(list, SIZE_FILL, 0, SIZE_WEIGHT, 0);
scene_node_set_weight(list, 1.0f); // забирает остаток высоты

WidgetNode* ok = scene_add_button(cli, 1, 0,0,0,0, 0xFFFFFFFFu, 0x059669FFu, "Сохранить");
scene_node_set_size(ok, SIZE_FILL, 0, SIZE_FIXED, 56);

scene_layout_end(cli);
```

### 2) Row (горизонтально)

```d
WidgetNode* row = scene_layout_begin(cli,
    LAYOUT_ROW, LAYOUT_ALIGN_START, LAYOUT_ALIGN_CENTER,
    0, 0, 0, 0, 12);
scene_node_set_size(row, SIZE_FILL, 0, SIZE_WRAP, 0);

WidgetNode* cancel = scene_add_button(cli, 1, 0,0,0,0, 0xFFFFFFFFu, 0x334155FFu, "Отмена");
scene_node_set_size(cancel, SIZE_WEIGHT, 0, SIZE_FIXED, 52);
scene_node_set_weight(cancel, 1.0f);

WidgetNode* save = scene_add_button(cli, 2, 0,0,0,0, 0xFFFFFFFFu, 0x059669FFu, "Сохранить");
scene_node_set_size(save, SIZE_WEIGHT, 0, SIZE_FIXED, 52);
scene_node_set_weight(save, 1.0f);

scene_layout_end(cli);
```

### 3) Stack (наложение слоёв)

Удобно для “фон + контент”.

```d
WidgetNode* card = scene_layout_begin(cli,
    LAYOUT_STACK, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
    0, 0, 0, 0, 0);
scene_node_set_size(card, SIZE_FILL, 0, SIZE_FIXED, 200);

WidgetNode* bg = scene_add_rect(cli, -1, 0,0,0,0,
    0x1A222EFFu, 0x334155FFu, 2, 16, 0,0,0,0);
scene_node_set_size(bg, SIZE_FILL, 0, SIZE_FILL, 0);

WidgetNode* content = scene_layout_begin(cli,
    LAYOUT_COLUMN, LAYOUT_ALIGN_CENTER, LAYOUT_ALIGN_CENTER,
    16, 16, 16, 16, 8);
scene_node_set_size(content, SIZE_FILL, 0, SIZE_FILL, 0);
scene_add_text_ex(cli, -1, "Контент поверх фона", 1.0f, 0xFFFFFFFFu, 1);
scene_layout_end(cli);

scene_layout_end(cli);
```

### 4) Grid (сетка)

```d
WidgetNode* grid = scene_layout_grid_begin(
    cli,
    LAYOUT_ALIGN_START,    // main_align (по строкам)
    LAYOUT_ALIGN_STRETCH,  // cross_align (внутри ячейки)
    8, 8, 8, 8,            // padding
    8,                     // gap
    2,                     // columns (0 = auto-fill по min_col_width)
    0.0f                   // min_col_width
);
scene_node_set_size(grid, SIZE_FILL, 0, SIZE_WRAP, 0);

for (int i = 0; i < 4; i++) {
    WidgetNode* cell = scene_add_button(cli, 100 + i, 0,0,0,0,
        0xFFFFFFFFu, 0x2563EBFFu, labels[i]);
    scene_node_set_size(cell, SIZE_FILL, 0, SIZE_FIXED, 48); // растянуть по ячейке
}

scene_layout_end(cli);
```

`auto-fill`:

```d
scene_layout_grid_begin(cli, LAYOUT_ALIGN_START, LAYOUT_ALIGN_STRETCH,
    0,0,0,0, 8,
    0,      // auto-fill
    160.0f  // мин. ширина колонки
);
```

### 5) Flex (перенос по строкам)

```d
WidgetNode* flex = scene_layout_flex_begin(
    cli,
    LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
    0,0,0,0,
    8.0f,   // gap между элементами в строке
    8.0f    // line_gap между строками
);
scene_node_set_size(flex, SIZE_FILL, 0, SIZE_WRAP, 0);

WidgetNode* a = scene_add_button(cli, 1, 0,0,0,0, 0xFFFFFFFFu, 0x334155FFu, "Короткая");
scene_node_set_size(a, SIZE_FIXED, 120, SIZE_FIXED, 44);

WidgetNode* b = scene_add_button(cli, 2, 0,0,0,0, 0xFFFFFFFFu, 0x334155FFu, "Очень длинная кнопка");
scene_node_set_size(b, SIZE_FIXED, 240, SIZE_FIXED, 44);

scene_layout_end(cli);
```

### 6) Absolute (ручные координаты внутри контейнера)

```d
WidgetNode* abs = scene_layout_begin(cli,
    LAYOUT_ABSOLUTE, LAYOUT_ALIGN_START, LAYOUT_ALIGN_START,
    0,0,0,0, 0);
scene_node_set_size(abs, SIZE_FILL, 0, SIZE_FIXED, 300);

WidgetNode* box = scene_add_rect(cli, -1, 0,0,0,0, 0x2563EBFFu, 0,0,8,0,0,0,0);
scene_node_set_size(box, SIZE_FIXED, 120, SIZE_FIXED, 80);
scene_node_set_pos(box, 40, 30); // x/y относительно контейнера (с учётом padding)

scene_layout_end(cli);
```

## Текст и измерения

- `scene_add_text_ex(..., text_align)` задаёт выравнивание текста внутри его бокса (`0=left,1=center,2=right`).
- Для текста по умолчанию удобно `WRAP/WRAP` (так и делает `scene_add_text_ex`).
- Ширина текста считается на сервере по метрикам шрифта; клиенту не нужно вызывать `client_measure_text` для обычной вёрстки.
- Режим переполнения задаётся `scene_node_set_text_mode(node, TEXT_MODE_ELLIPSIS | TEXT_MODE_WRAP)`:
  - `TEXT_MODE_ELLIPSIS` (по умолчанию) — одна строка, не влезающий текст обрезается с `"..."` в конце;
  - `TEXT_MODE_WRAP` — перенос по словам/символам на новые строки; при `SIZE_WRAP` по высоте высота растёт под число строк; если высота фиксирована, лишние строки не рисуются, а в конце последней видимой строки ставится `"..."`.

```d
WidgetNode* t = scene_add_text_ex(cli, -1, "По центру", 1.0f, 0xFFFFFFFFu, 1);
scene_node_set_size(t, SIZE_FILL, 0, SIZE_WRAP, 0); // центрирование в ширине контейнера

WidgetNode* wrap = scene_add_text_ex(cli, -1, "Длинный текст...", 1.0f, 0xFFFFFFFFu, 0);
scene_node_set_size(wrap, SIZE_FIXED, 180, SIZE_WRAP, 0);
scene_node_set_text_mode(wrap, TEXT_MODE_WRAP);
```

## Практические советы

- Для экрана обычно корень: `STACK` или `COLUMN` + `SIZE_FILL/SIZE_FILL`.
- Для “шапка + контент + низ”: `COLUMN`, средний блок `SIZE_WEIGHT`.
- Для фона карточки: `STACK` (первый слой — rect с `FILL/FILL`, второй — column с padding).
- Для одинаковых кнопок в ряд: `Row` + детям `SIZE_WEIGHT`.
- `scene_begin()` очищает сцену и начинает новый кадр; после построения дерева — `client_commit()`.
- Неизвестный `layout kind` сервер не ломает: пишет warning и раскладывает как `STACK`.

Файлы-ориентиры в коде: `client/runtime/scene_writer.d` (API построения), `protocol/scene.h` (ABI/константы), `ui_layout/*.d` (поведение контейнеров), пример — `client/screen/call.d`.
