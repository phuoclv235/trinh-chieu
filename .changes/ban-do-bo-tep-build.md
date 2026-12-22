patch
Bản đồ mã chỉ tính tệp git theo dõi hoặc tệp mới chưa bị `.gitignore` bỏ, nên bản build cũ trong thư mục mã (như `Tools/zoom-probe/build/`) không làm `check.sh --full` trên máy báo lệch giả. Thêm `scripts/do-cpu-truoc-sau.sh`: một lệnh dựng và đo CPU lúc đứng yên trước và sau T1.16.
