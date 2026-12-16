#ifndef CURTAIN_SHM_H
#define CURTAIN_SHM_H

#include <stddef.h>

/// Vùng nhớ chung POSIX cho Màn chắn (TR.3). `shm_open` của macOS là hàm nhận số đối số thay đổi nên Swift không gọi
/// thẳng được; các hàm dưới bọc lại. Mọi hàm trả số âm `-errno` khi lỗi, không bao giờ dừng tiến trình.

/// Tạo mới (không ghi đè tên đã có), quyền 0600, đặt cỡ `size`. Trả mô tả tệp đọc ghi.
int tc_shm_create(const char *name, size_t size);

/// Mở tên đã có, chỉ đọc. Trả mô tả tệp.
int tc_shm_open_readonly(const char *name);

/// Bỏ tên. Vùng nhớ còn sống tới khi mọi bên đã ánh xạ gỡ ra.
int tc_shm_unlink(const char *name);

#endif
