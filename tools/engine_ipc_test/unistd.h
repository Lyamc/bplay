#pragma once
#include <io.h>
#include <process.h>
#ifndef _MSC_VER
#endif
static __inline int test_setenv(const char *k, const char *v, int o) { return _putenv_s(k, v); }
#define setenv test_setenv
#define close _close
#define open _open
