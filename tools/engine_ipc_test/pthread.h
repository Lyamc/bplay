#pragma once
#include <windows.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef SRWLOCK pthread_mutex_t;
#define PTHREAD_MUTEX_INITIALIZER SRWLOCK_INIT
#define pthread_mutex_init(m,a) (0)
#define pthread_mutex_destroy(m) (0)
#define pthread_mutex_lock(m) AcquireSRWLockExclusive(m)
#define pthread_mutex_unlock(m) ReleaseSRWLockExclusive(m)
typedef CONDITION_VARIABLE pthread_cond_t;
#define PTHREAD_COND_INITIALIZER CONDITION_VARIABLE_INIT
#define pthread_cond_init(c,a) (0)
#define pthread_cond_destroy(c) (0)
#define pthread_cond_signal(c) WakeConditionVariable(c)
#define pthread_cond_broadcast(c) WakeAllConditionVariable(c)
static __inline int pthread_cond_wait(pthread_cond_t *c, pthread_mutex_t *m) {
  SleepConditionVariableSRW(c, m, INFINITE, 0); return 0;
}
static __inline int pthread_cond_timedwait(pthread_cond_t *c, pthread_mutex_t *m, const struct timespec *ts) {
  SYSTEMTIME st; GetSystemTime(&st);
  FILETIME ft; SystemTimeToFileTime(&st, &ft);
  ULARGE_INTEGER now; now.LowPart = ft.dwLowDateTime; now.HighPart = ft.dwHighDateTime;
  unsigned long long sec = (unsigned long long)now.QuadPart / 10000000ULL - 11644473600ULL;
  long long rem = ((long long)ts->tv_sec - (long long)sec) * 1000 + (ts->tv_nsec / 1000000);
  DWORD ms = rem > 0 ? (DWORD)rem : 0;
  SleepConditionVariableSRW(c, m, ms, 0); return 0;
}
typedef DWORD pthread_t;
static __inline pthread_t pthread_self(void) { return GetCurrentThreadId(); }
static __inline int pthread_equal(pthread_t a, pthread_t b) { return a == b; }
typedef struct { int dummy; } pthread_attr_t;
static __inline int pthread_attr_init(pthread_attr_t *a) { a->dummy = 0; return 0; }
static __inline int pthread_attr_destroy(pthread_attr_t *a) { (void)a; return 0; }
static __inline int pthread_attr_setstacksize(pthread_attr_t *a, size_t n) { (void)a; (void)n; return 0; }
typedef void *(*test_thread_fn)(void *);
typedef struct { test_thread_fn fn; void *arg; } test_thread_ctx;
static __inline DWORD WINAPI test_thread_tramp(LPVOID p) {
  test_thread_ctx *c = (test_thread_ctx *)p;
  c->fn(c->arg);
  return 0;
}
static __inline int pthread_create(pthread_t *t, const pthread_attr_t *a, void *(*fn)(void *), void *arg) {
  (void)a;
  test_thread_ctx *c = (test_thread_ctx *)malloc(sizeof(test_thread_ctx));
  c->fn = fn; c->arg = arg;
  HANDLE h = CreateThread(NULL, 0, test_thread_tramp, c, 0, NULL);
  if (!h) return -1;
  *t = (pthread_t)h;
  CloseHandle(h);
  return 0;
}
static __inline int pthread_join(pthread_t t, void **r) {
  (void)r;
  HANDLE h = OpenThread(SYNCHRONIZE, FALSE, t);
  if (h) { WaitForSingleObject(h, INFINITE); CloseHandle(h); }
  return 0;
}
