#include <errno.h>
#pragma once
#include <windows.h>
#include <time.h>
#include <stdlib.h>
static __inline int test_clock_gettime(int clk, struct timespec *ts) {
  (void)clk;
  static LARGE_INTEGER freq = {0};
  static LARGE_INTEGER start = {0};
  if (!freq.QuadPart) { QueryPerformanceFrequency(&freq); QueryPerformanceCounter(&start); }
  LARGE_INTEGER now; QueryPerformanceCounter(&now);
  long long ns = (now.QuadPart - start.QuadPart) * 1000000000LL / freq.QuadPart;
  ts->tv_sec = (time_t)(ns / 1000000000LL);
  ts->tv_nsec = (long)(ns % 1000000000LL);
  return 0;
}
#define clock_gettime test_clock_gettime
#define CLOCK_MONOTONIC 0
#define CLOCK_REALTIME 0
#define strdup _strdup


#include <io.h>
#include <fcntl.h>
typedef long ssize_t;
#ifndef O_NONBLOCK
#define O_NONBLOCK 0
#endif
#ifndef F_GETFL
#define F_GETFL 3
#define F_SETFL 4
#define F_SETFD 2
#define FD_CLOEXEC 1
#endif
static int test_wake_bytes = 0;
static __inline int test_pipe(int fds[2]) { fds[0] = 100; fds[1] = 101; test_wake_bytes = 0; return 0; }
static __inline int test_write(int fd, const void *b, unsigned n) { (void)fd; (void)b; test_wake_bytes += (int)n; return (int)n; }
static __inline int test_read(int fd, void *b, unsigned n) { (void)fd; (void)n; if (test_wake_bytes > 0) { test_wake_bytes--; ((char *)b)[0] = 1; return 1; } errno = EAGAIN; return -1; }
static __inline int test_fcntl(int fd, int cmd, int arg) { (void)fd; (void)cmd; (void)arg; return 0; }
#define pipe test_pipe
#define fcntl test_fcntl
#define write test_write
#define read test_read

