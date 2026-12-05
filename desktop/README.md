# BPlay Desktop Runner

`desktop/main.c` links the same `core/effs/` effects used by Android and drives
the in-process engine:

```powershell
# Linux/macOS host with libmpv + libsmb2 installed
clang -O2 -o bplay-desktop desktop/main.c core/effs/*.c \
  -Icore/effs -I/path/to/mpv/include -lsmb2 -lmpv -lpthread -ldl -lm

./bplay-desktop <data-dir> <cache-dir> [url] [seconds]
```

On Windows, build with MSYS2/MinGW or WSL and the same flags. The runner starts
`bplay_init`, optionally loads a URL headlessly (`vo=null`, `ao=null`), prints one
coalesced snapshot every 100 ms, and exits after the requested seconds.

This is the fast iteration path for stream/engine work: no Gradle, no APK, no
wireless ADB. It uses the same `stream_smb.c`, `stream_fd.c`, `stream_ftp.c`,
`stream_dav.c`, `mpv_host.c`, `host_abi.c` and Bend storage as the phone.
