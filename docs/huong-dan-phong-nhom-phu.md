# Hướng dẫn: phòng nhóm phụ ở nơi khác nối qua VPN

Dùng khi máy con đặt ở một phòng nhóm khác, không cùng mạng với máy chủ, và hai nơi đã có VPN nối với nhau (TM.14). Máy con ở cùng mạng nội bộ thì không cần gì trong tài liệu này.

## 1. Quy tắc an toàn bắt buộc

- **Chỉ đi trong VPN.** Đường giữa máy chủ và máy con chưa được mã hoá riêng; VPN (WireGuard, IPsec) là lớp giữ kín hình, tiếng và mã thiết bị.
- **Không mở cổng 8717 đến 8726 ra Internet.** Không đặt chuyển tiếp cổng, UPnP hay DMZ trên bộ định tuyến tới máy chủ.
- **Khai dải hẹp nhất có thể.** Tốt nhất là đúng địa chỉ VPN của máy con (`/32`). Không khai dải của mạng Wi-Fi hay mạng nội bộ của hội trường: máy trong dải đã khai không dùng được remote web, trang phụ đề hay OSC.
- **Khoá VPN là bí mật.** Mỗi máy một khoá; máy mất hay thôi dùng thì xoá khoá của nó khỏi VPN và gỡ máy con ở Cài đặt › Máy con.
- Hệ thống không kiểm được VPN có mã hoá hay không. Người cài mạng chịu trách nhiệm phần này.

Khi bật, máy ở dải đã khai chỉ vào được đường của máy con và vẫn phải ghép bằng mã 6 số. Trang điều khiển từ xa, trang phụ đề, trang hội chúng, Bộ điều khiển và OSC đều đóng với dải đó.

## 2. Chuẩn bị mạng

1. Lập VPN giữa hai nơi, hoặc cài VPN thẳng trên hai máy. Ghi lại địa chỉ VPN của máy chủ và của máy con.
2. Bộ định tuyến VPN nên giữ địa chỉ gốc của máy con. Nếu nó đổi địa chỉ (NAT) thành một địa chỉ của mạng nội bộ hội trường thì máy chủ coi máy con như máy nội bộ, không đo và không hãm đường.
3. Từ máy con, `ping` địa chỉ VPN của máy chủ. Nên dưới 100 ms và không mất gói. Khứ hồi quá 250 ms, dao động quá 60 ms hay mất nhiều gói thì Hệ thống coi là đường yếu.
4. Tường lửa của máy chủ cho Hệ thống nhận kết nối.

## 3. Bật ở máy chủ

Mở Cài đặt › Máy con, khối "Máy chủ", ô **Cho nối từ xa qua VPN**: gõ dải địa chỉ VPN rồi bấm Return, ví dụ `100.64.0.0/24`. Nhiều dải thì cách nhau dấu phẩy, tối đa 4 dải.

- IPv4 từ `/16` đến `/32`, IPv6 từ `/48` đến `/128`. Dải viết sai hay quá rộng thì ô báo đỏ kèm lý do và **giữ nguyên dải đang dùng**.
- Có hiệu lực ngay khi "Cho máy con nối vào" đang bật.
- Tắt: xoá trống ô rồi bấm Return. Còn máy con đường xa đang nối thì Hệ thống hỏi trước khi ngắt.

Dự phòng khi không mở được giao diện, dùng Terminal ở máy chủ. **Có khoá này thì một mình nó quyết định, ô trên giao diện không có tác dụng**; đã từng thử bằng khoá thì xoá khoá trước khi dùng ô:

```bash
defaults write app.trinhchieu.TrinhChieu TCNodeRemoteRanges "100.64.0.0/24"
```

Bản thử dùng mã ứng dụng khác thì thay `app.trinhchieu.TrinhChieu` bằng mã đó (ví dụ `app.trinhchieu.TrinhChieu.thu`).

- Có một dải sai thì **cả khoá coi như tắt**.
- "Cho máy con nối vào" đang bật thì khoá có hiệu lực trong khoảng 1 giây; không thì từ lần mở ứng dụng sau.
- Xoá khoá để về ô trên giao diện: `defaults delete app.trinhchieu.TrinhChieu TCNodeRemoteRanges`.

## 4. Nối máy con

1. Ở máy chủ, mở Cài đặt › Máy con và bật "Cho máy con nối vào".
2. Ở máy con, mở "Nhập địa chỉ máy chủ…", gõ địa chỉ VPN của máy chủ kèm cổng, ví dụ `100.64.0.1:8717`. Tự tìm (Bonjour) không đi qua VPN.
3. Gõ mã 6 số hiện ở máy con vào máy chủ, rồi gán vai cho màn như máy con nội bộ.
4. Mở máy con sớm, trước buổi nhóm, để media chép xong: khi không chiếu chép tối đa 16 Mb/s, khi LIVE chỉ 2 Mb/s và dừng hẳn nếu đường yếu.

### Độ trễ phát

Phòng phụ ở xa phát chậm hơn hội trường chính một khoảng cố định để hình, lời và tiếng ra cùng lúc. Hệ thống tự chọn (ít nhất 1 giây) và khi đang LIVE chỉ tăng. Muốn đặt tay: Cài đặt › Máy con, dòng **Độ trễ phát** của máy đó, kéo thanh trượt (0,5 đến 3 giây) rồi thả; bấm **Tự chỉnh** để Hệ thống lo lại. Đổi mức làm hình, tiếng ở phòng phụ có thể khựng một nhịp, nên chỉnh trước buổi nhóm.

Dự phòng bằng Terminal ở **máy chủ**, áp cho mọi máy con đường xa và lấn thanh trượt (mili giây, từ 0 đến 3000, có hiệu lực trong khoảng 5 giây): `defaults write app.trinhchieu.TrinhChieu TCNodePlayoutMs -int 1000`. Về tự chỉnh: `defaults delete app.trinhchieu.TrinhChieu TCNodePlayoutMs`. Máy con trong mạng nội bộ không bị ảnh hưởng.

### Hình gửi đi

Phòng phụ ở xa nhận hình camera, Zoom bằng một bản riêng nét tới 1080p; máy con trong mạng nội bộ vẫn nhận 720p như trước. Đường yếu thì Hệ thống tự hạ hình và tạm dừng ô nhỏ trước, chữ và tiếng không đổi; đường tốt lại khoảng một phút là hình tự nét lại. Thẻ của phòng phụ ghi đang gửi nguồn nào, bậc nào.

Nên để **Tự động**. Mạng của một trong hai nơi có hạn mức thì đặt trần: Cài đặt › Máy con, dòng **Hình gửi đi** của máy đó, chọn "Tối đa 8, 6, 4, 2,5 hay 1,5 Mb/s" (tính cả tiếng). Các mức tốc độ này còn là giả định, chờ đo trên đường thật.

Hình chỉ lên 1080p khi nguồn gốc là 1080p (hình Zoom thường là 720p). Máy con cần giải nén được HEVC; có một máy con đường xa không giải nén được thì cả nhóm dùng H.264, tốn đường gấp rưỡi.

Dự phòng bằng Terminal ở **máy chủ**, áp cho mọi máy con đường xa và lấn ô chọn (Mb/s, có hiệu lực trong vài giây): `defaults write app.trinhchieu.TrinhChieu TCNodeFarMaxMbps -float 2.5`. Bỏ: `defaults delete app.trinhchieu.TrinhChieu TCNodeFarMaxMbps`.

### Tiếng chương trình

1. Ở máy chủ, Cài đặt › Máy con, khối "Tiếng chương trình": chọn thiết bị và cặp kênh ở **Lấy tiếng từ** (mặc định như "Tiếng gửi lên Zoom"), rồi bật **Gửi tiếng chương trình**. Lúc nhóm thì bấm nút "Gửi tiếng" trên thanh công cụ hay `⌃⌘G`.
2. Ở thẻ của từng máy con, dòng **Tiếng**: chọn "Tiếng chương trình" cho phòng ở xa. Phòng nghe được loa hội trường thì chọn "Tắt" hoặc "Tự phát" để không vọng.
3. Ở máy con, mục **Tiếng của máy này**: chọn loa ở **Phát ra**, bấm **Thử loa** để nghe tiếng bíp. Rút loa rồi cắm lại là tự phát tiếp.

Khoá cũ `TCNodeProgramAudioDevice` ở máy con chỉ còn dùng khi chưa chọn "Phát ra" trên giao diện.

## 5. Khi có trục trặc

| Hiện tượng | Xem |
| --- | --- |
| Máy con báo không nối được | VPN đã lên chưa, địa chỉ và cổng đúng chưa, dải đã khai có chứa địa chỉ VPN **của máy con** không. Nhật ký máy chủ (nhóm `node`) ghi "Cho nối từ xa qua VPN: bật" kèm số dải |
| Nhật ký ghi "Khoá thử dải VPN rỗng hay không hợp lệ" | Có dải viết sai hay quá rộng |
| VPN rớt giữa buổi nhóm | Màn của máy con giữ hình cuối, quá 30 giây thì hiện Trang chờ (mục 6), có mạng lại thì tự nối, không ghép lại |
| Camera, Zoom ở phòng phụ mờ hay ô nhỏ đứng hình | Đường đang yếu: xem dòng "Mạng", "Hình gửi đi" và "Nguồn vào" trên thẻ của phòng phụ. Ô nhỏ "tạm dừng" quá 1 phút thì mờ đi, đường tốt lại là chạy tiếp |
| Máy chủ báo "Hình đường xa của … đang dùng bản 720p" | Bộ nén của máy chủ bận hay lỗi; phòng phụ vẫn có hình 720p, Hệ thống tự thử lại sau 30 giây. Lặp lại thì tắt bớt việc nén khác (ghi hình) |
| Remote web, trang phụ đề hay OSC không dùng được từ một máy | Máy đó nằm trong dải VPN đã khai: thu hẹp dải |
| Tắt mà máy con vẫn nối được | Dải VPN thuộc địa chỉ nội bộ (`10.x`, `172.16.x` đến `172.31.x`, `192.168.x`): máy con nối lại như máy nội bộ, đúng như trước khi có tính năng này. Muốn chặn hẳn thì gỡ máy con hoặc tắt "Cho máy con nối vào" |

## 6. Kiểm tra trước giờ, Trang chờ và nhật ký

### Kiểm tra và thử phòng phụ

1. Ở máy chủ, trước buổi nhóm và khi **chưa bật LIVE**, bấm "Kiểm tra" (`⌥⌘P`). Mục **Phòng phụ** có 11 dòng: Đạt, Lưu ý, Lỗi. Dòng có nút thì bấm để sửa ngay, ví dụ "Bật gửi tiếng".
2. Bấm **Thử phòng phụ**: trong 30 giây, màn phòng phụ hiện Ảnh thử và loa phát tiếng bíp. Nhờ người phụ trách xác nhận thấy và nghe. Đợi thử xong rồi mới bật LIVE.
3. Tiếng bíp chỉ có khi "Gửi tiếng chương trình" đang bật; mọi máy con đang nhận tiếng chương trình đều nghe, loa hội trường chính thì không.

### Trang chờ

Mặc định đã bật: phòng phụ mất liên lạc quá 30 giây thì màn hiện ảnh nền tối có dòng "Đang nối lại với hội trường chính". Không cần chọn ảnh trước. Nối lại là tự về cảnh đang chiếu.

Muốn đổi: Cài đặt › Máy con, dòng **Trang chờ** ở thẻ của phòng phụ.

- Ô thời gian: 10, 30, 60, 120 giây, hoặc "Không bao giờ, giữ hình cuối".
- **Chọn ảnh…** để dùng ảnh trong thư viện. Chọn sớm để máy con chép xong; ảnh chưa chép xong hay hỏng thì Hệ thống hiện ảnh cấp sẵn. "Dùng ảnh cấp sẵn" để bỏ ảnh đã chọn.

### Theo dõi và nhật ký

- Thẻ của phòng phụ có dòng "Đang phát" (hình, tiếng, chữ) và "Gần đây" (5 việc mới nhất kể từ lúc bật LIVE). Mất liên lạc thì thẻ hiện khung đỏ kèm nút "Xem hướng dẫn dự phòng".
- **Nhật ký phòng phụ…** mở khối nhật ký 10 buổi gần nhất; bấm **Chép** để gửi cho người lo mạng. Nhật ký không có địa chỉ mạng. Tệp nằm ở máy chủ: `~/Library/Application Support/TrinhChieu/nhat-ky-phong-phu.json`.
- Cửa sổ của máy con có khối tình trạng lớn, đọc được từ xa: xanh là đang nhận, vàng chanh là đường yếu, đỏ là mất liên lạc.
- Hệ thống tự giữ máy con phòng phụ không ngủ và không tắt màn. Vẫn cần cắm sạc và không gập nắp máy.

### Dự phòng bằng Terminal

Dùng ở **máy chủ** khi không mở được giao diện. Bản thử dùng mã ứng dụng khác thì thay như ở mục 3.

```bash
# Thử phòng phụ một lượt 30 giây
defaults write app.trinhchieu.TrinhChieu TCNodeFarRoomProbe -bool true
# Trang chờ cho mọi phòng phụ, kể cả video đã nhập vào thư viện; lấn lựa chọn trên giao diện tới khi xoá khoá
defaults write app.trinhchieu.TrinhChieu TCNodeStandbyMedia "trang-cho.png"
defaults write app.trinhchieu.TrinhChieu TCNodeStandbyAfter -int 30
# Tắt mục "Phòng phụ" trong Kiểm tra trước buổi nhóm
defaults write app.trinhchieu.TrinhChieu TCNodeFarRoomChecks -bool false
```

Bỏ một khoá: `defaults delete app.trinhchieu.TrinhChieu <tên khoá>`.

## 7. Dành cho người phụ trách phòng phụ: thấy gì thì làm gì

In bảng này và để cạnh máy con.

| Thấy gì | Làm gì |
| --- | --- |
| Hình và tiếng bình thường | Không bấm gì |
| Trước giờ nhóm, màn hiện Ảnh thử và có tiếng bíp | Nhắn hội trường chính: "Thấy hình, nghe tiếng" (hoặc nói rõ thiếu gì) |
| Hình đứng yên, tiếng im | Chờ 30 giây. Hệ thống tự nối lại, không cần bấm gì |
| Màn hiện Trang chờ | Phòng phụ đang mất liên lạc. Xem mạng và VPN của phòng còn chạy không; có mạng lại thì hình tự về |
| Mất quá 1 phút | Nhắn người điều khiển ở hội trường chính. Nếu được báo chuyển, mở Zoom dự phòng trên máy khác hay điện thoại rồi nối ra màn và loa |
| Hình mờ hay giật | Tắt bớt máy đang dùng mạng ở phòng phụ; dùng dây mạng thay Wi-Fi nếu được |
| Có hình mà không có tiếng | Kiểm tra loa và dây tiếng ở phòng phụ, rồi nhắn hội trường chính |
| Có tiếng mà màn đen | Kiểm tra dây hình và nguồn của màn hay máy chiếu; cắm lại là tự nhận |
| Hệ thống trên máy con bị đóng | Mở lại Hệ thống. Máy tự nối, không phải ghép lại |
| Hình và tiếng về lại sau khi đã mở Zoom | Tắt tiếng Zoom trước, rồi đưa màn và loa về máy con |
