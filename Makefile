# Makefile для ES 3.0 GUI-сервера (scene-модель + ui_scene + сервисы + клиенты)
# Проект переведён на D в режиме betterC; C-заголовки и системные библиотеки
# подключаются через ImportC (cimports.c).
#
# Зависимости (Debian/Ubuntu):
#   sudo apt install ldc libsdl3-dev libgles2-mesa-dev \
#                    libpng-dev libcsv-dev pkg-config

DC      ?= ldc2
CC      ?= cc
DFLAGS  ?= -O2
CFLAGS  ?= -O2
LDFLAGS ?=

PKG_CONFIG  ?= pkg-config
PNG_CFLAGS  := $(shell $(PKG_CONFIG) --cflags libpng 2>/dev/null)
PNG_LIBS    := $(shell $(PKG_CONFIG) --libs   libpng 2>/dev/null || echo -lpng)
SDL3_CFLAGS := $(shell $(PKG_CONFIG) --cflags sdl3  2>/dev/null)
SDL3_LIBS   := $(shell $(PKG_CONFIG) --libs   sdl3  2>/dev/null || echo -lSDL3)

# Флаги препроцессора для C-модуля ImportC (LDC передаёт их через -P=...)
IMPORTC_CPPFLAGS := $(foreach f,$(SDL3_CFLAGS) $(PNG_CFLAGS),-P=$(f))

GUI_SERVER_LIBS := $(SDL3_LIBS) -lGLESv2 $(PNG_LIBS) -l:libutf8proc.so.3 -lpthread
GUI_SERVER_LIBS_LDC := $(addprefix -L,$(GUI_SERVER_LIBS))

GUI_SERVER_BIN := service/gui_server
SERVICE_BIN := service/contact
PHONE_BIN   := service/phone
CLIENT_BIN  := app_client
CLIENT2_BIN := app_client2
CLIENT3_BIN := app_client3
CLIENT4_BIN := app_client4

GUI_SERVER_SRCS    := service/gui_server.d ui_scene.d ui_low.d ui_widgets.d cimports.c
GUI_SERVER_HEADERS := service/gui_server_protocol.h service/socket_poller.h ui_low.h ui_widgets.h ui_scene.h
SOCKET_POLLER_OBJ := service/socket_poller.o
SERVICE_SRCS   := service/contact.d cimports.c
SERVICE_HEADERS := service/contact_protocol.h contact_client.h
PHONE_SRCS     := service/phone.d cimports.c
PHONE_HEADERS  := service/phone_protocol.h phone_client.h
COMMON_SRCS    := client_common.d cimports.c
CONTACT_SRCS   := contact_client.d
PHONE_CLIENT_SRCS := phone_client.d
COMMON_HEADERS := client_common.h service/gui_server_protocol.h ui_low.h ui_widgets.h ui_scene.h \
                  contact_client.h service/contact_protocol.h \
                  phone_client.h service/phone_protocol.h

# Клиент — с оптимизацией под размер
DFLAGS_CLIENT   := -Os
LDFLAGS_CLIENT  := -L=--gc-sections -L=--as-needed \
                   -L=--strip-all -L=--build-id=none

# app_client = client.d + client_common.d (+ -lpng)
LIBS_CLIENT  := $(PNG_LIBS) -lrt
# app_client2 = client2.d + contact_client.d + client_common.d
LIBS_CLIENT2 := -lrt
# app_client3 = client3.d + client_common.d (без PNG и CSV)
# app_client4 = client4.d + contact_client.d + client_common.d (+ libutf8proc)
LIBS_CLIENT3 := -lrt
LIBS_CLIENT4 := -lrt -l:libutf8proc.so.3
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

$(SOCKET_POLLER_OBJ): service/socket_poller.c service/socket_poller.h
	$(CC) $(CFLAGS) -std=c11 -pthread -c service/socket_poller.c -o $@ $(SDL3_CFLAGS)

$(GUI_SERVER_BIN): $(GUI_SERVER_SRCS) $(GUI_SERVER_HEADERS) $(SOCKET_POLLER_OBJ)
	$(DC) $(DFLAGS) -betterC $(GUI_SERVER_SRCS) -I. $(IMPORTC_CPPFLAGS) \
	    $(LDFLAGS) -of=$@ $(SOCKET_POLLER_OBJ) $(GUI_SERVER_LIBS_LDC)

$(CLIENT_BIN): client.d $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client.d $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT_LDC)

$(SERVICE_BIN): $(SERVICE_SRCS) $(SERVICE_HEADERS) contact_client.d
	$(DC) $(DFLAGS) -betterC service/contact.d cimports.c -I. \
	    $(IMPORTC_CPPFLAGS) $(LDFLAGS) -of=$@ $(SERVICE_LIBS_LDC)

$(PHONE_BIN): $(PHONE_SRCS) $(PHONE_HEADERS) phone_client.d
	$(DC) $(DFLAGS) -betterC service/phone.d cimports.c -I. \
	    $(IMPORTC_CPPFLAGS) $(LDFLAGS) -of=$@ $(PHONE_LIBS_LDC)

$(CLIENT2_BIN): client2.d $(CONTACT_SRCS) $(PHONE_CLIENT_SRCS) $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client2.d $(CONTACT_SRCS) $(PHONE_CLIENT_SRCS) $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT2_LDC)

$(CLIENT3_BIN): client3.d $(PHONE_CLIENT_SRCS) $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client3.d $(PHONE_CLIENT_SRCS) $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT3_LDC)

$(CLIENT4_BIN): client4.d $(CONTACT_SRCS) $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client4.d $(CONTACT_SRCS) $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT4_LDC)

FNT ?= my_font.fnt
run: all
	@if [ ! -f "$(FNT)" ]; then \
	    echo "Ошибка: $(FNT) не найден."; exit 1; \
	fi
	./$(GUI_SERVER_BIN) "$(FNT)" &
	./$(SERVICE_BIN) &
	./$(PHONE_BIN) &
	@sleep 1
	#./$(CLIENT_BIN) &
	#./$(CLIENT_BIN) my_font_0.png &
	./$(CLIENT2_BIN)
	#./$(CLIENT3_BIN)

clean:
	rm -f $(GUI_SERVER_BIN) $(SERVICE_BIN) $(PHONE_BIN) $(CLIENT_BIN) $(CLIENT2_BIN) $(CLIENT3_BIN) $(CLIENT4_BIN) $(SOCKET_POLLER_OBJ) *.o

help:
	@echo "Цели:"
	@echo "  make            — GUI-сервер + сервисы contact/phone + app_client…app_client4"
	@echo "  make gui_server — только GUI-сервер service/gui_server (gui_server + ui_scene + ui_low + ui_widgets)"
	@echo "  make service    — сервисы service/contact и service/phone"
	@echo "  make phone      — только сервис телефона service/phone"
	@echo "  make client     — только app_client (полная демо-сцена)"
	@echo "  make client2    — только app_client2 (ListView контактов через сервис)"
	@echo "  make client3    — только app_client3 (экран звонка)"
	@echo "  make client4    — только app_client4 (форма добавления контакта)"
	@echo "  make run FNT=…  — запустить сервер и все клиенты"
	@echo "  make clean      — удалить бинарники и .o"
