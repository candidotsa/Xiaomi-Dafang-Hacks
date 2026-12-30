# Building the programs in `firmware_mod/bin`

Fixed by AI (Claude). `build.sh` downloads the sources, applies the patches
in `patches/` and builds static MIPS32r2 (hard float) programs with the zig
compiler and its musl C library.

| Program | Version | Before |
| --- | --- | --- |
| BusyBox | 1.37.0 | 1.32.0 (git) |
| Dropbear (SSH) | 2026.95 | 2019.78 |
| lighttpd (web server) | 1.4.85 | 1.4.56 (devel) |
| OpenSSL | 3.5.10 (LTS) | LibreSSL 3.1.0 |
| curl | 8.24.0 | 7.59.0 (dev) |
| mosquitto_pub / _sub | 2.0.23 | 1.4.14 |
| jq | 1.8.2 | older |
| rtsptalk (two-way audio) | `src/rtsptalk.c` | new |
| recorder (recording all the time) | `src/recorder.c` | new |

Patches:

* `musl-etc-tz.patch` - without `$TZ`, read the time zone from `/etc/TZ`, as the
  uClibc programs of the camera do. **Without it every time would be in UTC.**
* `busybox.patch` - keep `tc` CBQ definitions for the camera's kernel; linker option.
* `lighttpd.patch` - static module list; false "OpenSSL is end of life" warning.

`patch-v4l2rtspserver.py` changes one instruction of the video server, which
sometimes started without the microphone. The reason is in the file.

BusyBox is GPL-2.0: its source is the commit pinned in `build.sh`, plus
`patches/busybox.patch` and `busybox.config`.

The old libraries in `firmware_mod/lib` (LibreSSL, libmosquitto) are no longer
used by these programs. They are kept in case your own scripts use them.
