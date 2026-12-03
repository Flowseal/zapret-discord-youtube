`bin/app-filter/winws2.exe` is built from [zapret2 v1.0.7, commit 038c97e](https://github.com/bol-van/zapret2/tree/038c97e5819df10f8e8c22a2f1fffe57f2f7379b).

To rebuild, apply `engine.patch` at the upstream source root and copy `winapp.c` and `winapp.h` into `nfq2`. Build [LuaJIT v2.1-20250826](https://github.com/openresty/luajit2/tree/v2.1-20250826) using the upstream Windows workflow. Build `make -C nfq2 cygwin64` with the resulting static LuaJIT library, Cygwin `gcc-core`, `make`, and `zlib-devel`. Use the `cygwin1.dll` from that toolchain with the built executable and the WinDivert files from this release.

`--app-filter-file` loads a UTF-8 list of Windows executable paths. `--filter-app` restricts the current profile to TCP connections or UDP endpoints owned by those executables. Missing or ambiguous socket ownership cannot match. A related ICMP packet uses the socket owner of the connection it refers to.
