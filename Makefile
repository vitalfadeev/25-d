# Makefile для ES 3.0 GUI-сервера (сцена + ui_core/gfx/ui_widget + сервисы + клиенты)
# Проект написан на D в режиме betterC; C-заголовки и системные API
# подключаются через ImportC (cimports.c).

DC      ?= ldc2
CC      ?= cc
DFLAGS  ?= -O2
CFLAGS  ?= -O2
LDFLAGS ?=

BUILD_LINUX_DIR := build/linux
$(shell mkdir -p $(BUILD_LINUX_DIR))
# Все .o кладём в build/linux
DFLAGS  += -od=$(BUILD_LINUX_DIR)

PKG_CONFIG  ?= pkg-config
PNG_CFLAGS  := $(shell $(PKG_CONFIG) --cflags libpng 2>/dev/null)
PNG_LIBS    := $(shell $(PKG_CONFIG) --libs   libpng 2>/dev/null || echo -lpng)
SDL3_CFLAGS := $(shell $(PKG_CONFIG) --cflags sdl3  2>/dev/null)
SDL3_LIBS   := $(shell $(PKG_CONFIG) --libs   sdl3  2>/dev/null || echo -lSDL3)

# Флаги препроцессора для C-модуля ImportC (LDC передаёт их через -P=...)
IMPORTC_CPPFLAGS := $(foreach f,$(SDL3_CFLAGS) $(PNG_CFLAGS),-P=$(f))

GUI_SERVER_LIBS := $(SDL3_LIBS) -lGLESv2 $(PNG_LIBS) -l:libutf8proc.so.3 -lpthread
GUI_SERVER_LIBS_LDC := $(addprefix -L,$(GUI_SERVER_LIBS))

GUI_SERVER_BIN := server/gui_server
SERVICE_BIN := service/contact_service
PHONE_BIN   := service/phone_service
CLIENT_BIN  := app_client
CLIENT2_BIN := app_client2
CLIENT3_BIN := app_client3
CLIENT4_BIN := app_client4

SYS_SRCS := sys/ipc.d sys/utf8.d sys/net.d sys/paths.d
CORE_SRCS := ui_core/text.d ui_core/color.d ui_core/canvas.d ui_core/scene.d
WIDGET_SRCS := ui_widget/style.d ui_widget/types.d ui_widget/rect.d \
               ui_widget/text.d ui_widget/image.d ui_widget/button.d \
               ui_widget/textline.d ui_widget/listview.d ui_widget/ops.d
LAYOUT_SRCS := ui_layout/types.d ui_layout/column.d ui_layout/row.d \
               ui_layout/stack.d ui_layout/grid.d ui_layout/flex.d \
               ui_layout/absolute.d ui_layout/ops.d ui_layout/engine.d
SERVER_SRCS := server/theme.d server/font_loader.d server/client_slots.d server/client_protocol.d \
               server/scene_layout.d server/scene_query.d \
               server/listview_controller.d server/input.d \
               server/server.d server/frame.d server/main.d
GUI_SERVER_SRCS := $(SERVER_SRCS) $(LAYOUT_SRCS) $(WIDGET_SRCS) $(CORE_SRCS) \
                   gfx/renderer.d $(SYS_SRCS) cimports.c
GUI_SERVER_HEADERS := $(wildcard protocol/*.h) server/socket_poller.h cimports.c
SOCKET_POLLER_OBJ := $(BUILD_LINUX_DIR)/socket_poller.o

SERVICE_RUNTIME_SRCS := service/runtime/service_runtime.d sys/ipc.d sys/net.d sys/paths.d cimports.c
SERVICE_SRCS   := service/contact/service.d service/contact/store.d $(SERVICE_RUNTIME_SRCS)
PHONE_SRCS     := service/phone/service.d service/phone/state.d $(SERVICE_RUNTIME_SRCS)
SERVICE_HEADERS := $(wildcard protocol/*.h) cimports.c

CLIENT_RUNTIME_SRCS := client/runtime/types.d client/runtime/scene_writer.d \
                       client/runtime/session.d client/runtime/loop.d \
                       $(CORE_SRCS) $(SYS_SRCS) cimports.c
CLIENT_LINKS_SRCS := client/links/contact.d client/links/phone.d
UIKIT_SRCS := client/ui_kit/theme.d client/ui_kit/layout.d client/ui_kit/ui.d
CLIENT_HEADERS := $(wildcard protocol/*.h) cimports.c

# Клиенты — с оптимизацией под размер
DFLAGS_CLIENT   := -Os -od=$(BUILD_LINUX_DIR)
LDFLAGS_CLIENT  := -L=--gc-sections -L=--as-needed \
                   -L=--strip-all -L=--build-id=none

LIBS_CLIENT  := $(PNG_LIBS) -l:libutf8proc.so.3 -lrt
LIBS_CLIENT2 := -l:libutf8proc.so.3 -lrt
LIBS_CLIENT3 := -l:libutf8proc.so.3 -lrt
LIBS_CLIENT4 := -l:libutf8proc.so.3 -lrt
SERVICE_LIBS := -lcsv -lrt
PHONE_LIBS   := -lrt
LIBS_CLIENT_LDC  := $(addprefix -L,$(LIBS_CLIENT))
LIBS_CLIENT2_LDC := $(addprefix -L,$(LIBS_CLIENT2))
LIBS_CLIENT3_LDC := $(addprefix -L,$(LIBS_CLIENT3))
LIBS_CLIENT4_LDC := $(addprefix -L,$(LIBS_CLIENT4))
SERVICE_LIBS_LDC := $(addprefix -L,$(SERVICE_LIBS))
PHONE_LIBS_LDC   := $(addprefix -L,$(PHONE_LIBS))

.PHONY: all gui_server service phone client client2 client3 client4 clean run help

all: $(GUI_SERVER_BIN) $(SERVICE_BIN) $(PHONE_BIN) $(CLIENT_BIN) $(CLIENT2_BIN) $(CLIENT3_BIN) $(CLIENT4_BIN)
gui_server: $(GUI_SERVER_BIN)
service: $(SERVICE_BIN) $(PHONE_BIN)
phone: $(PHONE_BIN)
client: $(CLIENT_BIN)
client2: $(CLIENT2_BIN)
client3: $(CLIENT3_BIN)
client4: $(CLIENT4_BIN)

$(SOCKET_POLLER_OBJ): server/socket_poller.c server/socket_poller.h
	$(CC) $(CFLAGS) -std=c11 -pthread -c server/socket_poller.c -o $@ $(SDL3_CFLAGS)

$(GUI_SERVER_BIN): $(GUI_SERVER_SRCS) $(GUI_SERVER_HEADERS) $(SOCKET_POLLER_OBJ)
	$(DC) $(DFLAGS) -betterC $(GUI_SERVER_SRCS) -I. $(IMPORTC_CPPFLAGS) \
	    $(LDFLAGS) -of=$@ $(SOCKET_POLLER_OBJ) $(GUI_SERVER_LIBS_LDC)

$(SERVICE_BIN): $(SERVICE_SRCS) $(SERVICE_HEADERS)
	$(DC) $(DFLAGS) -betterC $(SERVICE_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) $(LDFLAGS) -of=$@ $(SERVICE_LIBS_LDC)

$(PHONE_BIN): $(PHONE_SRCS) $(SERVICE_HEADERS)
	$(DC) $(DFLAGS) -betterC $(PHONE_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) $(LDFLAGS) -of=$@ $(PHONE_LIBS_LDC)

$(CLIENT_BIN): client/screen/demo.d client/runtime/image.d client/runtime/loop.d \
               $(CLIENT_RUNTIME_SRCS) $(UIKIT_SRCS) $(CLIENT_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client/screen/demo.d client/runtime/image.d \
	    $(CLIENT_RUNTIME_SRCS) $(UIKIT_SRCS) -I. $(IMPORTC_CPPFLAGS) -of=$@ \
	    $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT_LDC)

$(CLIENT2_BIN): client/screen/contacts.d $(CLIENT_RUNTIME_SRCS) $(CLIENT_LINKS_SRCS) \
                $(UIKIT_SRCS) $(CLIENT_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client/screen/contacts.d $(CLIENT_RUNTIME_SRCS) \
	    $(CLIENT_LINKS_SRCS) $(UIKIT_SRCS) -I. $(IMPORTC_CPPFLAGS) -of=$@ \
	    $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT2_LDC)

$(CLIENT3_BIN): client/screen/call.d $(CLIENT_RUNTIME_SRCS) $(CLIENT_LINKS_SRCS) \
                $(UIKIT_SRCS) $(CLIENT_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client/screen/call.d $(CLIENT_RUNTIME_SRCS) \
	    $(CLIENT_LINKS_SRCS) $(UIKIT_SRCS) -I. $(IMPORTC_CPPFLAGS) -of=$@ \
	    $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT3_LDC)

$(CLIENT4_BIN): client/screen/new_contact.d $(CLIENT_RUNTIME_SRCS) $(CLIENT_LINKS_SRCS) \
                $(UIKIT_SRCS) $(CLIENT_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client/screen/new_contact.d $(CLIENT_RUNTIME_SRCS) \
	    $(CLIENT_LINKS_SRCS) $(UIKIT_SRCS) -I. $(IMPORTC_CPPFLAGS) -of=$@ \
	    $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT4_LDC)

FNT ?= my_font.fnt
run: all
	@if [ ! -f "$(FNT)" ]; then \
	    echo "Ошибка: $(FNT) не найден."; exit 1; \
	fi
	./$(GUI_SERVER_BIN) "$(FNT)" &
	./$(SERVICE_BIN) &
	./$(PHONE_BIN) &
	@sleep 1
	./$(CLIENT2_BIN)

run_demo: all
	@if [ ! -f "$(FNT)" ]; then \
	    echo "Ошибка: $(FNT) не найден."; exit 1; \
	fi
	./$(GUI_SERVER_BIN) "$(FNT)" &
	@sleep 1
	./$(CLIENT_BIN) my_font_0.png

clean:
	rm -f $(GUI_SERVER_BIN) $(GUI_SERVER_BIN).o $(SERVICE_BIN) $(SERVICE_BIN).o $(PHONE_BIN) $(PHONE_BIN).o $(CLIENT_BIN) $(CLIENT_BIN).o $(CLIENT2_BIN) $(CLIENT2_BIN).o $(CLIENT3_BIN) $(CLIENT3_BIN).o $(CLIENT4_BIN) $(CLIENT4_BIN).o $(SOCKET_POLLER_OBJ) $(BUILD_LINUX_DIR)/*.o *.o

help:
	@echo "Цели:"
	@echo "  make            — GUI-сервер + сервисы contact/phone + app_client…app_client4"
	@echo "  make gui_server — только GUI-сервер server/gui_server"
	@echo "  make service    — сервисы service/contact_service и service/phone_service"
	@echo "  make phone      — только сервис телефона service/phone_service"
	@echo "  make client     — только app_client (демо-сцена)"
	@echo "  make client2    — только app_client2 (ListView контактов через сервис)"
	@echo "  make client3    — только app_client3 (экран звонка)"
	@echo "  make client4    — только app_client4 (форма добавления контакта)"
	@echo "  make run FNT=…  — запустить сервер, сервисы и app_client2"
	@echo "  make clean      — удалить бинарники и .o"
