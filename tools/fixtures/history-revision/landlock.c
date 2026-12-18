// Query the host independently of both ForeignCommand implementations.
// Only a known refusal of the required Landlock ABI predicts a launch error.
#include <errno.h>
#include <linux/landlock.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <unistd.h>

int main(void) {
    long abi = syscall(SYS_landlock_create_ruleset, NULL, 0, LANDLOCK_CREATE_RULESET_VERSION);
    if (abi < 0 && errno != ENOSYS && errno != EOPNOTSUPP && errno != EPERM) {
        perror("Landlock ABI query");
        return 1;
    }
    int refusal = abi < 0 ? errno : abi < 9 ? EOPNOTSUPP : 0;
    fprintf(stderr, "history-revision: Landlock ABI %ld, expected launch errno %d\n", abi, refusal);
    printf("%d\n", refusal);
    return 0;
}
