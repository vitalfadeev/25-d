/* client/ui_kit/theme.d — цвета больше не хранятся на клиенте.
 * Цветовая тема хранится на сервере: protocol/theme.h + server/theme.d.
 * Клиент передаёт только семантическую роль (THEME_ROLE_*). */

module client.ui_kit.theme;
