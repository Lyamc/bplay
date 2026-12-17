#pragma once
#define LOCK_EX 0
#define LOCK_UN 1
static __inline int flock(int fd, int op) { (void)fd; (void)op; return 0; }
