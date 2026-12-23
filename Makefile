# Makefile для ES 3.0 композитора (scene-модель + ui_scene + 4 клиента + client_common)
# Проект переведён на D в режиме betterC; C-заголовки и системные библиотеки
# подключаются через ImportC (cimports.c).
#
# Зависимости (Debian/Ubuntu):
#   sudo apt install ldc libsdl3-dev libgles2-mesa-dev \
#                    libpng-dev libcsv-dev pkg-config

DC      ?= ldc2
DFLAGS  ?= -O2
LDFLAGS ?=

PKG_CONFIG  ?= pkg-config
PNG_CFLAGS  := $(shell $(PKG_CONFIG) --cflags libpng 2>/dev/null)
PNG_LIBS    := $(shell $(PKG_CONFIG) --libs   libpng 2>/dev/null || echo -lpng)
SDL3_CFLAGS := $(shell $(PKG_CONFIG) --cflags sdl3  2>/dev/null)
SDL3_LIBS   := $(shell $(PKG_CONFIG) --libs   sdl3  2>/dev/null || echo -lSDL3)

# Флаги препроцессора для C-модуля ImportC (LDC передаёт их через -P=...)
IMPORTC_CPPFLAGS := $(foreach f,$(SDL3_CFLAGS) $(PNG_CFLAGS),-P=$(f))

SERVER_LIBS := $(SDL3_LIBS) -lGLESv2 $(PNG_LIBS) -l:libutf8proc.so.3
SERVER_LIBS_LDC := $(addprefix -L,$(SERVER_LIBS))

SERVER_BIN  := compositor
CLIENT_BIN  := app_client
CLIENT2_BIN := app_client2
CLIENT3_BIN := app_client3
CLIENT4_BIN := app_client4

SERVER_SRCS    := server.d ui_scene.d ui_low.d ui_widgets.d cimports.c
SERVER_HEADERS := protocol.h ui_low.h ui_widgets.h ui_scene.h
COMMON_SRCS    := client_common.d cimports.c
COMMON_HEADERS := client_common.h protocol.h ui_low.h ui_widgets.h ui_scene.h

# Клиент — с оптимизацией под размер
DFLAGS_CLIENT   := -Os
LDFLAGS_CLIENT  := -L=--gc-sections -L=--as-needed \
                   -L=--strip-all -L=--build-id=none

# app_client = client.d + client_common.d (+ -lpng)
LIBS_CLIENT  := $(PNG_LIBS) -lrt
# app_client2 = client2.d + client_common.d (+ -lcsv)
LIBS_CLIENT2 := -lcsv -lrt
# app_client3 = client3.d + client_common.d (без PNG и CSV)
LIBS_CLIENT3 := -lrt
LIBS_CLIENT4 := -lcsv -lrt -l:libutf8proc.so.3
LIBS_CLIENT_LDC  := $(addprefix -L,$(LIBS_CLIENT))
LIBS_CLIENT2_LDC := $(addprefix -L,$(LIBS_CLIENT2))
LIBS_CLIENT3_LDC := $(addprefix -L,$(LIBS_CLIENT3))
LIBS_CLIENT4_LDC := $(addprefix -L,$(LIBS_CLIENT4))

.PHONY: all server client client2 client3 client4 clean run help

all: $(SERVER_BIN) $(CLIENT_BIN) $(CLIENT2_BIN) $(CLIENT3_BIN) $(CLIENT4_BIN)
server: $(SERVER_BIN)
client: $(CLIENT_BIN)
client2: $(CLIENT2_BIN)
client3: $(CLIENT3_BIN)
client4: $(CLIENT4_BIN)

$(SERVER_BIN): $(SERVER_SRCS) $(SERVER_HEADERS)
	$(DC) $(DFLAGS) -betterC $(SERVER_SRCS) -I. $(IMPORTC_CPPFLAGS) \
	    $(LDFLAGS) -of=$@ $(SERVER_LIBS_LDC)

$(CLIENT_BIN): client.d $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client.d $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT_LDC)

$(CLIENT2_BIN): client2.d $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client2.d $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT2_LDC)

$(CLIENT3_BIN): client3.d $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client3.d $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT3_LDC)

$(CLIENT4_BIN): client4.d $(COMMON_SRCS) $(COMMON_HEADERS)
	$(DC) $(DFLAGS_CLIENT) -betterC client4.d $(COMMON_SRCS) -I. \
	    $(IMPORTC_CPPFLAGS) -of=$@ $(LDFLAGS) $(LDFLAGS_CLIENT) $(LIBS_CLIENT4_LDC)

FNT ?= my_font.fnt
run: all
	@if [ ! -f "$(FNT)" ]; then \
	    echo "Ошибка: $(FNT) не найден."; exit 1; \
	fi
	./$(SERVER_BIN) "$(FNT)" &
	@sleep 1
	#./$(CLIENT_BIN) &
	#./$(CLIENT_BIN) my_font_0.png &
	./$(CLIENT2_BIN)
	#./$(CLIENT3_BIN)

clean:
	rm -f $(SERVER_BIN) $(CLIENT_BIN) $(CLIENT2_BIN) $(CLIENT3_BIN) $(CLIENT4_BIN) *.o

help:
	@echo "Цели:"
	@echo "  make            — сервер + app_client + app_client2 + app_client3 + app_client4"
	@echo "  make server     — только compositor (server + ui_scene + ui_low + ui_widgets)"
	@echo "  make client     — только app_client (полная демо-сцена)"
	@echo "  make client2    — только app_client2 (ListView с контактами из CSV)"
	@echo "  make client3    — только app_client3 (экран звонка)"
	@echo "  make client4    — только app_client4 (форма добавления контакта)"
	@echo "  make run FNT=…  — запустить сервер и все клиенты"
	@echo "  make clean      — удалить бинарники и .o"
