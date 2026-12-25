/* client/ui_kit/layout.d — типовые операции раскладки поверх SceneWriter. */

module client.ui_kit.layout;

import cimports;
import client.runtime.types;
import client.runtime.scene_writer;

float ui_centered_x(const(Client)* cli, const(char)* text, float scale,
                    float container_x, float container_w) {
    float w = client_measure_text(cli, text, scale);
    return container_x + (container_w - w) * 0.5f;
}

void ui_add_centered_text(Client* cli, const(char)* text,
                          float container_x, float container_w,
                          float y, float scale, uint32_t style_role) {
    float x = ui_centered_x(cli, text, scale, container_x, container_w);
    scene_add_text(cli, WIDGET_ID_NONE, text, x, y, scale, style_role);
}
