# AGENTS.md

D (`ldc2 -betterC`) + ImportC project: an ES/GLES GUI server with Unix-socket IPC,
server-side layout, small services, and multiple native clients. Docs/comments are
mostly Russian. `doc/layout.md` is the canonical guide to the declarative scene/layout API;
`descript.ion` has a concise directory/binary map.

## Build & run

- `make` — builds `server/gui_server`, `service/contact_service`, `service/phone_service`,
  and `demo`/`contacts`/`call`/`new_contact` into the repo root.
- Targeted builds: `make gui_server`, `make service`, `make phone`, `make contacts`
  (or `demo`, `call`, `new_contact`).
- `make run` starts gui_server + both services + `contacts`; `make run_demo`
  starts gui_server + `demo` (image demo). Scripts `run.sh`/`run_demo.sh` wrap these
  and `killall` the processes afterward.
- Linux build deps (via `pkg-config`/dynamic linker): `ldc2`, `cc`, SDL3, GLESv2, libpng,
  `libutf8proc.so.3`, `libcsv` (contact service only). `build-sdl3.sh` builds SDL3 from source.
- No test suite, linter, typecheck target, or CI. Verify changes by compiling the affected
  make target(s) and, for runtime changes, smoke-testing with `make run` or `make run_demo`.

## Architecture facts that affect edits

- Everything is compiled with `-betterC`: no D runtime/GC, classes, exceptions, or `new`;
  use `malloc`/`free` and explicit initialization. All source files must be listed in the
  Makefile target recipes (there is no globbing for `.d` files).
- C/OS headers are imported through `cimports.c` (ImportC); D modules should not call
  libc/OS APIs directly except via `cimports`. `server/socket_poller.c` is the only separate
  C object and runs epoll in a background thread, posting SDL events to the main thread;
  socket accept/recv/close stay on the main thread.
- Layout is computed on the **server** at COMMIT/resize using `ui_layout/*.d`. Clients only
  build declarative trees (`client/runtime/scene_writer.d`) and must not calculate geometry.
  `client/runtime/scene_writer.d`, `protocol/scene.h`, and `ui_layout/` are the sync points
  for scene API changes.
- Protocol structs/constants live in `protocol/*.h` and are included by both server and
  clients via ImportC. `PROTOCOL_VERSION` (`protocol/ipc.h`) is checked at handshake, so
  bump it for incompatible wire changes. Clients hardcode `IpReader<N>` buffer sizes; keep
  them consistent with `IPC_MAX_PAYLOAD`.
- Android builds do not use ImportC headers: `android/cimports.d` manually mirrors the
  needed C declarations/protocol constants. Any change to `protocol/*.h` or C interfaces must
  also be reflected there (it can silently drift from the headers).
- Client binaries map to screens: `client/screen/demo.d` -> `demo`,
  `contacts.d` -> `contacts`, `call.d` -> `call`, `new_contact.d` -> `new_contact`.
  Shared client UI lives in `client/runtime/`, `client/ui_kit/`, `ui_core/`, `ui_widget/`.
- Runtime paths (`sys/paths.d`): sockets go in `$APP_RUN_DIR`/`$TMPDIR` (default `/tmp`);
  `contact.csv` is read/written from `$APP_DATA_DIR` (default `.`), so run services from
  the repo root or set those env vars. Socket names are `25-d.service.*.sock`.

## Android

- Toolchain/device target is armv7a/API 24 (MT6580, GLES2-capable GPU) under
  `deps/android-ndk-r30` and `deps/sdk`.
- `scripts/android/build.sh` builds SDL3/utf8proc/libcsv/libpng deps plus native binaries
  into `build/android/armeabi-v7a/bin/` (`gui_server` plus `libmain.so` for SDLActivity).
- `android/build-apk.sh` packages the APK (`build/android/armeabi-v7a/gui25d.apk`); it
  requires `ANDROID_JAR`/API 34 for SDL3 Java and a full SDL3 source tree with
  `android-project`. Build scripts prefer JDK 17 for `d8`.
- Android versioned code uses `version (Android)` branches in D sources.
