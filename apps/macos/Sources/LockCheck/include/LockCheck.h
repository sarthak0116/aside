#include <stdbool.h>
#include <sys/types.h>

/// True if this process runs in a sandbox whose rules allow it to look up `service`, but not every service.
bool isLocked(pid_t process, const char *service);
