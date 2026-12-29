module cimports;
extern(C): @nogc: nothrow:

alias uint8_t=ubyte; alias uint16_t=ushort; alias uint32_t=uint; alias uint64_t=ulong;
alias int8_t=byte; alias int16_t=short; alias int32_t=int; alias int64_t=long;
alias uintptr_t=size_t; alias intptr_t=ptrdiff_t;
version(D_LP64){ alias c_long=long; alias c_ulong=ulong; } else { alias c_long=int; alias c_ulong=uint; }
alias ssize_t=c_long; alias off_t=long; alias pid_t=int; alias uid_t=uint;
alias socklen_t=uint; alias nfds_t=c_ulong; alias time_t=c_long; alias suseconds_t=c_long;
alias mode_t=uint;

struct FILE; struct DIR;
// va_list not needed

enum int EOF = -1;
enum int SEEK_SET=0; enum int SEEK_CUR=1; enum int SEEK_END=2;
enum int O_RDWR=2; enum int O_CREAT=64; enum int O_CLOEXEC=0x80000;
enum int PROT_READ=1; enum int PROT_WRITE=2; enum int MAP_SHARED=1;
enum void* MAP_FAILED = cast(void*)-1;
enum int AF_UNIX=1; enum int SOCK_STREAM=1; enum int SOCK_NONBLOCK=0x800; enum int SOCK_CLOEXEC=0x80000;
enum int SOL_SOCKET=1; enum int SCM_RIGHTS=1; enum int MSG_NOSIGNAL=0x4000; enum int MSG_DONTWAIT=0x40;
enum int POLLIN=0x001; enum int POLLHUP=0x010; enum int POLLERR=0x008; enum int POLLOUT=0x0004; enum int POLLNVAL=0x0020; enum int POLLRDHUP=0x2000;
enum int EPOLLIN=0x001; enum int EPOLLERR=0x008; enum int EPOLLHUP=0x010; enum int EPOLLRDHUP=0x2000; enum uint EPOLLONESHOT=cast(uint)(1u<<30);
enum int EPOLL_CTL_ADD=1; enum int EPOLL_CTL_DEL=2; enum int EPOLL_CTL_MOD=3;
enum int EAGAIN=11;
enum int MFD_CLOEXEC=0x0001; enum int MFD_ALLOW_SEALING=0x0002; enum int EINTR=4; enum int ENOENT=2; enum int EWOULDBLOCK=11;
enum int CLOCK_MONOTONIC=1;
enum int SIGCHLD=17; enum int SIGTERM=15; enum int SIGPIPE=13; enum int SIG_IGN_ = 1;
alias sighandler_t = extern(C) void function(int);
sighandler_t SIG_IGN() { return cast(sighandler_t)1; }

struct pollfd { int fd; short events; short revents; }
struct sockaddr { ushort sa_family; char[14] sa_data; }
struct sockaddr_un { ushort sun_family; char[108] sun_path; }
struct iovec { void* iov_base; size_t iov_len; }
struct msghdr { void* msg_name; socklen_t msg_namelen; iovec* msg_iov; size_t msg_iovlen; void* msg_control; size_t msg_controllen; int msg_flags; }
struct cmsghdr { size_t cmsg_len; int cmsg_level; int cmsg_type; }
struct timespec { c_long tv_sec; c_long tv_nsec; }
struct timeval { c_long tv_sec; c_long tv_usec; }
struct c_stat_t { ulong[64] _pad; }
struct epoll_event { uint events; epoll_data_t data; }
union epoll_data_t { void* ptr; int fd; uint32_t u32; uint64_t u64; }

extern(C) int* cb_errno_ptr();
@property ref int errno() { return *cb_errno_ptr(); }

// libc
void* malloc(size_t); void* calloc(size_t,size_t); void* realloc(void*,size_t); void free(void*);
void* memcpy(void*, const void*, size_t); void* memmove(void*, const void*, size_t); void* memset(void*, int, size_t); int memcmp(const void*,const void*,size_t);
size_t strlen(const char*); char* strcpy(char*,const char*); char* strncpy(char*,const char*,size_t);
char* strcat(char*,const char*); char* strncat(char*,const char*,size_t);
int strcmp(const char*,const char*); int strncmp(const char*,const char*,size_t);
char* strchr(const char*,int); char* strrchr(const char*,int); char* strstr(const char*,const char*);
int atoi(const char*); long strtol(const char*,char**,int);
int snprintf(char*,size_t,const char*,...); int sprintf(char*,const char*,...);
int sscanf(const char*,const char*,...);
int printf(const char*,...); int fprintf(FILE*,const char*,...);
FILE* fopen(const char*,const char*); int fclose(FILE*); size_t fread(void*,size_t,size_t,FILE*);
size_t fwrite(const void*,size_t,size_t,FILE*); int fseek(FILE*,c_long,int); c_long ftell(FILE*); void rewind(FILE*);
char* fgets(char*,int,FILE*); int fputc(int,FILE*); int fputs(const char*,FILE*); int fflush(FILE*); int fileno(FILE*);
int puts(const char*); void perror(const char*);
void exit(int); void abort();
int close(int); int fstat(int, void*);
long cb_file_size(int fd); ssize_t read(int,void*,size_t); ssize_t write(int,const void*,size_t);
int unlink(const char*); int rename(const char*,const char*); int access(const char*,int); int mkdir(const char*, mode_t);
int ftruncate(int, off_t); off_t lseek(int, off_t, int);
void* mmap(void*,size_t,int,int,int,off_t); int munmap(void*,size_t);
int pipe(int[2]); int dup(int); int dup2(int,int);
int socket(int,int,int); int bind(int, const sockaddr*, socklen_t); int listen(int,int);
int accept(int, sockaddr*, socklen_t*); int connect(int, const sockaddr*, socklen_t);
ssize_t send(int,const void*,size_t,int); ssize_t recv(int,void*,size_t,int);
ssize_t sendmsg(int,const msghdr*,int); ssize_t recvmsg(int,msghdr*,int);
int setsockopt(int,int,int,const void*,socklen_t);
int getsockname(int, sockaddr*, socklen_t*); int getpeername(int, sockaddr*, socklen_t*);
int shutdown(int,int);
int poll(pollfd*, nfds_t, int);
int epoll_create1(int); int epoll_ctl(int,int,int,epoll_event*); int epoll_wait(int,epoll_event*,int,int);
int clock_gettime(int, timespec*); int nanosleep(const timespec*, timespec*); uint sleep(uint); int usleep(uint);
int kill(int,int); pid_t fork(); pid_t waitpid(pid_t,int*,int); int execv(const char*, char**); int execvp(const char*, char**);
int execl(const char*, const char*, ...); void _exit(int);
sighandler_t signal(int, sighandler_t);
int fcntl(int,int,...); int ioctl(int,c_ulong,...);
char* getenv(const char*); int setenv(const char*,const char*,int);

// stdio extras
extern __gshared FILE* stdin;
extern __gshared FILE* stdout;
extern __gshared FILE* stderr;
int remove(const char*);
int system(const char*);
int puts(const char*);
int snprintf(char*, size_t, const char*, ...);

// socket helpers (from cimports.c)
int cb_memfd_create(const char* name, uint flags);
int cb_accept4(int fd, int flags);
int cb_bind(int fd, sockaddr* addr, socklen_t len);
int cb_connect(int fd, sockaddr* addr, socklen_t len);
ulong cb_now_ms();
ssize_t cb_send_fd_buf(int sock_fd, const void* buf, size_t len, int fd);
ssize_t cb_recv_fd_buf(int sock_fd, void* buf, size_t len, int* out_fd);
const(char)* cb_android_storage_path();
int cb_native_lib_dir(char* buf, size_t cap);

enum uint CB_AF_UNIX = 1;
enum uint CB_EWOULDBLOCK = 11;

// protocol: ipc
enum uint PROTOCOL_VERSION = 2; enum uint IPC_MAX_PAYLOAD = 65536;
struct IpcHeader { uint type; uint length; }

// protocol: gui
enum SOCK_PATH_LEN = 108;
struct GuiHello { uint32_t cid; uint32_t proto_ver; uint32_t screen_w; uint32_t screen_h; }
struct GuiFontInfo { uint32_t cid; uint32_t proto_ver; }
struct GuiMouseClick { int32_t widget_id; uint8_t button; uint8_t[3] pad; float x; float y; }
struct GuiListviewChanged { int32_t widget_id; int32_t selected_index; }
struct GuiListItemActivated { int32_t widget_id; int32_t index; }
struct GuiButtonActivated { int32_t widget_id; }
struct GuiKeyEvent { uint32_t codepoint; uint32_t key; }
struct GuiImageInfo { uint32_t w; uint32_t h; uint32_t stride; uint32_t fmt; }

enum uint GUI_MSG_ATTACH_SCENE=1, GUI_MSG_ATTACH_IMAGE=2, GUI_MSG_COMMIT=3, GUI_MSG_FOCUS=4,
          GUI_MSG_FONT_INFO=5, GUI_MSG_MOUSE_CLICK=6, GUI_MSG_LISTVIEW_CHANGED=7,
          GUI_MSG_LIST_ITEM_ACTIVATED=8, GUI_MSG_KEY_EVENT=9, GUI_MSG_HELLO=10,
          GUI_MSG_REQUEST_FONT_INFO=11, GUI_MSG_BUTTON_ACTIVATED=12;
enum uint KEY_NONE=0, KEY_BACKSPACE=0x08, KEY_TAB=0x09, KEY_ESCAPE=0x1B;
enum int WIDGET_ID_NONE = -1;

// protocol: scene
enum uint MAX_CODEPOINT = 2048;
enum uint SCENE_MAGIC = 0x53434E45;
enum uint SCENE_VERSION = 1;
enum uint WIDGET_RECT=1, WIDGET_TEXT=2, WIDGET_IMAGE=3, WIDGET_BUTTON=4, WIDGET_LISTVIEW=5, WIDGET_TEXTLINE=6, WIDGET_LAYOUT=7;
enum ushort LAYOUT_ROW=1, LAYOUT_COLUMN=2, LAYOUT_STACK=3, LAYOUT_GRID=4, LAYOUT_FLEX=5, LAYOUT_ABSOLUTE=6;
enum ubyte LAYOUT_ALIGN_START=0, LAYOUT_ALIGN_CENTER=1, LAYOUT_ALIGN_END=2, LAYOUT_ALIGN_STRETCH=3, LAYOUT_ALIGN_SPACE_BETWEEN=4;
enum ushort SIZE_FIXED=0, SIZE_FILL=1, SIZE_WRAP=2, SIZE_WEIGHT=3;
enum ubyte TEXT_ALIGN_LEFT=0, TEXT_ALIGN_CENTER=1, TEXT_ALIGN_RIGHT=2;
enum ubyte TEXT_MODE_ELLIPSIS=0, TEXT_MODE_WRAP=1;
enum uint NODE_FLAG_HIDDEN=1, NODE_FLAG_MANUAL_POS=2;

struct Scene { uint32_t magic; uint32_t ver; uint32_t scene_id; uint32_t widget_count; uint32_t widget_capacity; uint32_t string_used; uint32_t string_capacity; int32_t first_root; int32_t last_root; uint32_t bg_color; uint32_t _pad; }
struct WidgetNode {
    uint32_t type;
    int32_t  widget_id;
    uint32_t size;
    int32_t  parent;
    int32_t  first_child;
    int32_t  next_sibling;
    uint8_t  w_mode;
    uint8_t  h_mode;
    uint8_t  flags;
    uint8_t  pad;
    float    x, y, w, h;
    float    w_value, h_value;
    float    x_value, y_value;
    float    weight;
    float    min_w, min_h;
    float    max_w, max_h;
}
struct LayoutHeader { ushort kind; ubyte main_align; ubyte cross_align; float[4] padding; float gap; }
struct GridParams { LayoutHeader h; int columns; float min_col_width; }
struct FlexParams { LayoutHeader h; float line_gap; }
struct LayoutWidget { WidgetNode node; LayoutHeader h; }
struct GridLayout { WidgetNode node; GridParams p; }
struct FlexLayout { WidgetNode node; FlexParams p; }
struct RectStyle { ubyte bg_r,bg_g,bg_b,bg_a; ubyte fg_r,fg_g,fg_b,fg_a; float border_width; float corner_radius; float shadow_radius; float shadow_opacity; float shadow_offset_x; float shadow_offset_y; }
struct RectWidget { WidgetNode node; RectStyle style; }
struct TextWidget { WidgetNode node; float scale; uint32_t style_role; uint8_t text_align; uint8_t text_mode; uint8_t[2] pad; uint32_t text_offset; uint32_t text_length; }
struct ImageWidgetNode { WidgetNode node; }
struct ButtonWidget { WidgetNode node; uint32_t fg,bg; uint32_t text_offset; uint32_t text_length; float glass_scale; }
struct ListviewWidget { WidgetNode node; uint32_t fg,bg; uint32_t selected_fg, selected_bg; int32_t selected_index; int32_t item_count; uint32_t text_offset; uint32_t text_length; }
struct TextlineWidget { WidgetNode node; uint32_t fg,bg; uint32_t border_fg; uint32_t border_focus; int32_t focused; uint32_t text_offset; uint32_t text_length; }
struct ImageWidget { float x,y,w,h; }
enum uint SCENE_WIDGET_MAX_SIZE = 256;
struct ClientImageBuffer { uint32_t img_width; uint32_t img_height; uint32_t img_stride; uint32_t img_format; }

// protocol: contact
enum int CONTACT_NAME_MAX=64; enum int CONTACT_PHONE_MAX=32; enum int CONTACT_MAX=256; enum int CONTACT_TEXT_MAX=128; enum int CONTACT_CLIENTS_MAX=32;
enum uint CONTACT_MSG_ADD=1, CONTACT_MSG_UPDATE=2, CONTACT_MSG_LIST=3, CONTACT_MSG_DELETE=4, CONTACT_MSG_RESULT=5, CONTACT_MSG_LIST_SNAPSHOT=6, CONTACT_MSG_CHANGED_SNAPSHOT=7;
struct ContactAdd { char[CONTACT_NAME_MAX] name; char[CONTACT_PHONE_MAX] phone; }
struct ContactUpdate { uint32_t index; uint32_t pad; char[CONTACT_NAME_MAX] name; char[CONTACT_PHONE_MAX] phone; }
struct ContactDelete { uint32_t index; uint32_t pad; }
struct ContactWire { char[CONTACT_NAME_MAX] name; char[CONTACT_PHONE_MAX] phone; }
struct ContactSnapshotHeader { uint64_t ver; uint32_t count; uint32_t pad; }
struct ContactResult { uint64_t ver; uint32_t index; uint32_t pad; char[CONTACT_TEXT_MAX] text; }

// protocol: phone
enum int PHONE_NUMBER_MAX=32; enum int PHONE_TEXT_MAX=128; enum int PHONE_CLIENTS_MAX=32;
enum uint PHONE_MSG_CALL=1, PHONE_MSG_ENDCALL=2, PHONE_MSG_RESULT=3;
enum uint PHONE_RESULT_OK=1, PHONE_RESULT_ERROR=2;
struct PhoneCall { char[PHONE_NUMBER_MAX] number; }
struct PhoneResult { uint32_t status; char[PHONE_TEXT_MAX] text; }

// socket_poller
alias SocketPoller = void;
struct cb_poller_event { int slot; uint gen; uint kind; }
enum uint CB_POLLER_READY=1;
void* cb_poller_create(uint gui_event_type, int max_slots);
int cb_poller_start(void* p);
int cb_poller_add(void* p, int fd, int slot, uint gen);
int cb_poller_rearm(void* p, int fd, int slot, uint gen);
int cb_poller_del(void* p, int fd, int slot, uint gen);
void cb_poller_destroy(void* p);

// font/glyph/scene helpers types expected by code
struct GlyphMetric { float u0,v0,u1,v1; float xoff,yoff; float w,h; float xadvance; uint32_t valid; }
struct ServerFontInfo { uint32_t screen_w; uint32_t screen_h; float line_height; float ascender; float descender; float scale; uint32_t atlas_w; uint32_t atlas_h; uint32_t _pad; GlyphMetric[2048] metrics; }

// utf8proc
alias utf8proc_int32_t = int;
alias utf8proc_ssize_t = ptrdiff_t;
alias utf8proc_uint8_t = ubyte;
utf8proc_ssize_t utf8proc_iterate(const utf8proc_uint8_t* str, utf8proc_ssize_t strlen, utf8proc_int32_t* codepoint);
utf8proc_ssize_t utf8proc_encode_char(utf8proc_int32_t uc, utf8proc_uint8_t* dst);
utf8proc_ssize_t utf8proc_decompose_char(utf8proc_int32_t uc, utf8proc_int32_t* dst, utf8proc_ssize_t bufsize, uint options, int* last_boundclass);

// csv
struct csv_parser { char[256] _data; }
enum int CSV_APPEND_NULL = 1;
int csv_init(csv_parser*, ubyte);
size_t csv_parse(csv_parser*, const void*, size_t, void function(void*, size_t, void*), void function(int, void*), void*);
int csv_fini(csv_parser*, void function(void*, size_t, void*), void function(int, void*), void*);
void csv_free(csv_parser*);
int csv_error(csv_parser*);
const(char)* csv_strerror(int);
size_t csv_write(void*, size_t, const void*, size_t);
int csv_fwrite(FILE*, const void*, size_t);
void csv_set_delim(csv_parser*, ubyte);
void csv_set_quote(csv_parser*, ubyte);

// GL ES2 minimal
alias GLenum=uint; alias GLboolean=ubyte; enum GLboolean GL_FALSE=0; enum GLboolean GL_TRUE=1; alias GLbitfield=uint; alias GLvoid=void; alias GLbyte=byte; alias GLubyte=ubyte;
alias GLshort=short; alias GLushort=ushort; alias GLint=int; alias GLuint=uint; alias GLsizei=int; alias GLfloat=float; alias GLclampf=float;
alias GLintptr=ptrdiff_t; alias GLsizeiptr=ptrdiff_t;
enum GLenum GL_TRIANGLES=0x0004, GL_TRIANGLE_STRIP=0x0005;
enum GLenum GL_TEXTURE_2D=0x0DE1, GL_RGBA=0x1908, GL_UNSIGNED_BYTE=0x1401, GL_FLOAT=0x1406;
enum GLenum GL_TEXTURE_MIN_FILTER=0x2801, GL_TEXTURE_MAG_FILTER=0x2800, GL_LINEAR=0x2601;
enum GLenum GL_TEXTURE_WRAP_S=0x2802, GL_TEXTURE_WRAP_T=0x2803, GL_CLAMP_TO_EDGE=0x812F;
enum GLenum GL_BLEND=0x0BE2, GL_SRC_ALPHA=0x0302, GL_ONE_MINUS_SRC_ALPHA=0x0303;
enum GLenum GL_COLOR_BUFFER_BIT=0x4000;
enum GLenum GL_ARRAY_BUFFER=0x8892, GL_STATIC_DRAW=0x88E4, GL_STREAM_DRAW=0x88E0;
enum GLenum GL_FRAGMENT_SHADER=0x8B30, GL_VERTEX_SHADER=0x8B31;
enum GLenum GL_COMPILE_STATUS=0x8B81, GL_LINK_STATUS=0x8B82;
enum GLenum GL_SCISSOR_TEST=0x0C11;
enum GLenum GL_UNPACK_ALIGNMENT=0x0CF5;
void glViewport(GLint,GLint,GLsizei,GLsizei); void glClearColor(GLfloat,GLfloat,GLfloat,GLfloat); void glClear(GLbitfield);
void glEnable(GLenum); void glDisable(GLenum); void glBlendFunc(GLenum,GLenum);
void glGenTextures(GLsizei,GLuint*); void glBindTexture(GLenum,GLuint); void glTexParameteri(GLenum,GLenum,GLint);
void glTexImage2D(GLenum,GLint,GLint,GLsizei,GLsizei,GLint,GLenum,GLenum,const void*); void glTexSubImage2D(GLenum,GLint,GLint,GLint,GLsizei,GLsizei,GLenum,GLenum,const void*);
void glDeleteTextures(GLsizei,const GLuint*); void glPixelStorei(GLenum,GLint);
GLuint glCreateShader(GLenum); void glShaderSource(GLuint,GLsizei,const(char*)*,const GLint*); void glCompileShader(GLuint);
void glGetShaderiv(GLuint,GLenum,GLint*); void glGetShaderInfoLog(GLuint,GLsizei,GLsizei*,char*);
GLuint glCreateProgram(); void glAttachShader(GLuint,GLuint); void glBindAttribLocation(GLuint,GLuint,const char*); void glLinkProgram(GLuint);
void glGetProgramiv(GLuint,GLenum,GLint*); void glGetProgramInfoLog(GLuint,GLsizei,GLsizei*,char*);
void glUseProgram(GLuint); void glDeleteShader(GLuint); void glDeleteProgram(GLuint);
GLint glGetUniformLocation(GLuint,const char*); void glUniform1i(GLint,GLint); void glUniform2f(GLint,GLfloat,GLfloat); void glUniform4f(GLint,GLfloat,GLfloat,GLfloat,GLfloat);
void glGenBuffers(GLsizei,GLuint*); void glBindBuffer(GLenum,GLuint); void glBufferData(GLenum,GLsizeiptr,const void*,GLenum); void glBufferSubData(GLenum,GLintptr,GLsizeiptr,const void*);
void glDeleteBuffers(GLsizei,const GLuint*);
void glEnableVertexAttribArray(GLuint); void glVertexAttribPointer(GLuint,GLint,GLenum,GLboolean,GLsizei,const void*);
void glDrawArrays(GLenum,GLint,GLsizei); void glScissor(GLint,GLint,GLsizei,GLsizei);
void glActiveTexture(GLenum); enum GLenum GL_TEXTURE0=0x84C0;
GLubyte* glGetString(GLenum); enum GLenum GL_VERSION=0x1F02; enum GLenum GL_RENDERER=0x1F01;

// SDL3 minimal
alias SDL_Window = void; alias SDL_GLContext = void*; alias SDL_WindowFlags = ulong;
struct SDL_CommonEvent { uint type; uint reserved; ulong timestamp; }
struct SDL_QuitEvent { uint type; uint reserved; ulong timestamp; }
struct SDL_WindowEvent { uint type; uint reserved; ulong timestamp; uint windowID; int data1,data2; }
struct SDL_KeyboardEvent { uint type; uint reserved; ulong timestamp; uint windowID; uint which; uint scancode; uint key; ushort mod; ushort raw; bool down; bool repeat; }
struct SDL_TextInputEvent { uint type; uint reserved; ulong timestamp; uint windowID; const(char)* text; }
struct SDL_MouseButtonEvent { uint type; uint reserved; ulong timestamp; uint windowID; uint which; ubyte button; bool down; ubyte clicks; ubyte padding; float x,y; }
struct SDL_TouchFingerEvent { uint type; uint reserved; ulong timestamp; ulong touchID; ulong fingerID; float x,y,dx,dy,pressure; }
struct SDL_UserEvent { uint type; uint reserved; ulong timestamp; uint windowID; int code; void* data1; void* data2; }
union SDL_Event {
    uint type;
    SDL_CommonEvent common;
    SDL_WindowEvent window;
    SDL_KeyboardEvent key;
    SDL_TextInputEvent text;
    SDL_MouseButtonEvent button;
    SDL_TouchFingerEvent tfinger;
    SDL_UserEvent user;
    ubyte[128] padding;
}
enum uint SDL_INIT_VIDEO=0x00000020u; enum uint SDL_INIT_EVENTS=0x00004000u;
enum uint SDL_EVENT_QUIT=0x100; enum uint SDL_EVENT_WINDOW_RESIZED=0x205; enum uint SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED=0x206;
enum uint SDL_EVENT_KEY_DOWN=0x300; enum uint SDL_EVENT_TEXT_INPUT=0x303;
enum uint SDL_EVENT_MOUSE_BUTTON_DOWN=0x401; enum uint SDL_EVENT_MOUSE_BUTTON_UP=0x402;
enum uint SDL_EVENT_FINGER_DOWN=0x700; enum uint SDL_EVENT_FINGER_UP=0x701; enum uint SDL_EVENT_FINGER_MOTION=0x702;
enum uint SDL_EVENT_DID_ENTER_BACKGROUND=0x105; enum uint SDL_EVENT_WILL_ENTER_FOREGROUND=0x108;
enum uint SDL_EVENT_USER=0x8000;
enum uint SDL_WINDOW_FULLSCREEN=0x0000000000000001;
enum uint SDL_WINDOW_OPENGL=0x0000000000000002;
enum uint SDL_WINDOW_RESIZABLE=0x0000000000000020;
enum int SDL_GL_CONTEXT_PROFILE_ES=0x0004;
enum int SDL_GL_CONTEXT_PROFILE_MASK=21; enum int SDL_GL_CONTEXT_MAJOR_VERSION=17; enum int SDL_GL_CONTEXT_MINOR_VERSION=18;
enum int SDL_GL_RED_SIZE=0; enum int SDL_GL_GREEN_SIZE=1; enum int SDL_GL_BLUE_SIZE=2; enum int SDL_GL_ALPHA_SIZE=3;
enum int SDL_BUTTON_LEFT=1;
enum uint SDLK_ESCAPE=0x1B; enum uint SDLK_BACKSPACE=0x08; enum uint SDLK_TAB=0x09; enum uint SDLK_RETURN=0x0D;
enum uint SDLK_SPACE=0x20; enum uint SDLK_UP=0x40000052; enum uint SDLK_DOWN=0x40000051; enum uint SDLK_RIGHT=0x4000004F; enum uint SDLK_LEFT=0x40000050;
enum uint SDLK_HOME=0x4000004A; enum uint SDLK_END=0x4000004D; enum uint SDLK_KP_ENTER=0x40000058;
enum uint SDLK_INSERT=0x40000049;

bool SDL_Init(uint flags); void SDL_Quit(); const(char)* SDL_GetError();
SDL_Window* SDL_CreateWindow(const char*, int, int, ulong); void SDL_DestroyWindow(SDL_Window*);
SDL_GLContext SDL_GL_CreateContext(SDL_Window*); bool SDL_GL_DestroyContext(SDL_GLContext); bool SDL_GL_MakeCurrent(SDL_Window*, SDL_GLContext);
bool SDL_GL_SetAttribute(int,int); bool SDL_GL_SetSwapInterval(int); void* SDL_GL_GetProcAddress(const char*);
void SDL_GL_SwapWindow(SDL_Window*);
bool SDL_PollEvent(SDL_Event*); bool SDL_WaitEvent(SDL_Event*); bool SDL_WaitEventTimeout(SDL_Event*, int);
uint SDL_RegisterEvents(int); void SDL_PushEvent(SDL_Event*);
bool SDL_StartTextInput(SDL_Window*); bool SDL_StopTextInput(SDL_Window*);
bool SDL_GetWindowSize(SDL_Window*, int*, int*); bool SDL_GetWindowSizeInPixels(SDL_Window*, int*, int*);
const(char)* SDL_GetCurrentVideoDriver(); void SDL_Delay(uint);
ulong SDL_GetTicks();
ulong cb_SDL_WINDOW_FULLSCREEN(); ulong cb_SDL_WINDOW_OPENGL(); ulong cb_SDL_WINDOW_RESIZABLE(); int cb_SDL_GL_CONTEXT_PROFILE_ES();
int strcasecmp(const char*, const char*);
pid_t getpid();
int fsync(int);
int chmod(const char*, uint);

// png minimal
alias png_structp = void*; alias png_infop = void*; alias png_bytep = ubyte*; alias png_const_bytep = const(ubyte)*;
alias png_byte = ubyte; alias png_uint_32 = uint; alias png_size_t = size_t;
enum png_byte PNG_COLOR_TYPE_PALETTE=3, PNG_COLOR_TYPE_RGB=2, PNG_COLOR_TYPE_RGBA=6, PNG_COLOR_TYPE_GRAY=0, PNG_COLOR_TYPE_GA=4;
enum int PNG_COLOR_MASK_ALPHA=4;
alias png_error_ptr = void*; alias png_longjmp_ptr = void*;
png_structp png_create_read_struct(const char*, void*, void*, void*);
png_infop png_create_info_struct(png_structp);
void png_destroy_read_struct(png_structp*, png_infop*, png_infop*);
void png_init_io(png_structp, FILE*);
void png_read_info(png_structp, png_infop);
png_uint_32 png_get_image_width(png_structp, png_infop);
png_uint_32 png_get_image_height(png_structp, png_infop);
png_byte png_get_color_type(png_structp, png_infop);
png_byte png_get_bit_depth(png_structp, png_infop);
void png_set_strip_16(png_structp);
void png_set_palette_to_rgb(png_structp);
void png_set_expand_gray_1_2_4_to_8(png_structp);
void png_set_gray_to_rgb(png_structp);
void png_set_filler(png_structp, uint, int);
void png_set_add_alpha(png_structp, uint, int);
void png_read_update_info(png_structp, png_infop);
void png_read_image(png_structp, ubyte**);
void png_read_end(png_structp, png_infop);
alias jmp_buf = void*; // placeholder
void* png_get_io_ptr(png_structp);
void png_set_longjmp_fn(png_structp, void* function(void*, size_t), size_t);
int setjmp(void*);

int feof(FILE*);

enum int PNG_FILLER_AFTER = 1;
enum png_byte PNG_COLOR_TYPE_GRAY_ALPHA=4;
int png_get_valid(png_structp, png_infop, uint); void png_set_tRNS_to_alpha(png_structp);

void* cb_png_jmpbuf(void*);

enum string PNG_LIBPNG_VER_STRING = "1.6.43";
enum uint PNG_INFO_tRNS = 0x0010;

struct tm { int tm_sec,tm_min,tm_hour,tm_mday,tm_mon,tm_year,tm_wday,tm_yday,tm_isdst; c_long tm_gmtoff; const(char)* tm_zone; }
tm* localtime(const time_t*);
time_t time(time_t*);

