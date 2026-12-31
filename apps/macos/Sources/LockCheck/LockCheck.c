#include "LockCheck.h"
#include <stdio.h>

// In libSystem, but in no public header. Swift cannot call it, because it has a variable number of arguments.
extern int sandbox_check(pid_t process, const char *operation, int filter, ...);

static int canLookUp(pid_t process, const char *service) {
    const int globalName = 2, noReport = 0x40000000;
    return sandbox_check(process, "mach-lookup", globalName | noReport, service);
}

bool isLocked(pid_t process, const char *service) {
    char other[256];
    snprintf(other, sizeof other, "%s.other", service);
    return canLookUp(process, service) == 0 && canLookUp(process, other) == 1;
}
