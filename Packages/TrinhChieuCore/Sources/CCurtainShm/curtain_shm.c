#include "curtain_shm.h"

#include <errno.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

int tc_shm_create(const char *name, size_t size) {
    if (name == NULL || size == 0) return -EINVAL;
    int fd = shm_open(name, O_RDWR | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR);
    if (fd < 0) return -errno;
    if (ftruncate(fd, (off_t)size) != 0) {
        int err = errno;
        close(fd);
        shm_unlink(name);
        return -err;
    }
    return fd;
}

int tc_shm_open_readonly(const char *name) {
    if (name == NULL) return -EINVAL;
    int fd = shm_open(name, O_RDONLY, 0);
    return fd < 0 ? -errno : fd;
}

int tc_shm_unlink(const char *name) {
    if (name == NULL) return -EINVAL;
    return shm_unlink(name) == 0 ? 0 : -errno;
}
