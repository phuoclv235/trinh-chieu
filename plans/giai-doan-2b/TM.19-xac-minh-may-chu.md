# TM.19 Xác minh máy chủ và lấy lại trạng thái sau khi tràn hàng

Trạng thái: đặc tả code (Fable 5.2, 2026-12-25). Sửa hai mã C1 và C6 của báo cáo dò lỗi 25/12 (đợt 4, `plans/CHECKLIST.md` mục 1 dòng 2026-12-25). Chưa code. Phần code giao Opus 5.5. Làm theo phương án A ở mục 3 (coordinator chọn theo khuyến nghị 2026-12-25, Phuoc chưa bấm chọn; đổi lại sau được).

Đọc trước: `Packages/TrinhChieuCore/Sources/NodeSync/CLAUDE.md`, `docs/giao-thuc-may-con.md` (mục "Tìm máy chủ", "Ghép máy con", "Máy dự phòng", "Mức bảo vệ"), `plans/giai-doan-2b/TM.11-may-du-phong-nong.md` mục 5.4.

Repo công khai: tệp này chỉ mô tả chỗ thiếu ở mức cần để sửa. Không chép cách khai thác từng bước vào PR, test hay ghi chú thay đổi.

## 1. Việc cần giải

Hai lỗi đều có sẵn từ v0.9.34 và đụng hợp đồng giữa hai máy, nên cần chốt cách tương thích trước khi code.

| Mã | Hiện trạng (đã kiểm trong mã) | Hệ quả |
| --- | --- | --- |
| C1 | Máy con tin các số chưa xác thực: `masterID` và `term` trong TXT Bonjour (`NodeClient.masterFound`), `term` trong `hello`. Máy con gửi mã thiết bị cho bất kỳ địa chỉ nào quảng bá đúng `masterID`. Một trả lời `401` từ bất kỳ máy nào làm máy con xoá mã ghép (`credentialsRejected`) | Một máy khác trong mạng nội bộ có thể làm máy con rời máy chủ thật, nhận mã thiết bị, đưa hình của nó lên màn, hoặc làm máy con tự bỏ ghép giữa buổi nhóm. Không cần bật máy dự phòng |
| C1 | Máy chính lúc mở lại tin `term` trong TXT Bonjour và gửi mã của nó cho địa chỉ thấy qua Bonjour (`StandbyProbe.run`) | Máy lạ làm máy chính không chịu làm máy chủ lúc mở (hiện hộp hỏi), và nhận được mã |
| C6 | Hàng chờ sự kiện của một máy con quá 32 thì bị bỏ, thay bằng `resync` (`SSEFanout.enqueue`). Máy con chỉ gọi `GET /node/scene`, thân này không có `assign`, `config`, `testPattern`, `manifest` | Sau vài giây mạng nghẽn, máy con có thể giữ vai cũ, tuỳ chọn cũ, Ảnh thử cũ, hoặc không chép media sắp tới, cho tới lần nối mới |

Điều đã chốt từ trước và giữ nguyên: đường truyền chưa mã hoá (chưa TLS). Ai nghe lén được mạng (đứng giữa đường, giả địa chỉ ở tầng mạng) nằm ngoài phạm vi TM.19; xem mục 9.

## 2. Nguyên tắc sửa C1

1. **Bonjour chỉ là gợi ý nơi để hỏi.** Tên, `masterID`, `term` trong TXT không làm đổi trạng thái nào của máy con hay máy chính.
2. **Máy chủ phải chứng minh giữ bí mật đã ghép trước khi được tin.** Bí mật là mã thiết bị 32 byte đã cấp lúc ghép. Máy con chỉ gửi mã thiết bị (tiêu đề `Authorization`) tới địa chỉ đã chứng minh xong.
3. **Nhiệm kỳ chỉ lấy từ câu chứng minh.** `term` nằm trong phần được ký, nên máy con chỉ nâng `highestTerm` và chỉ đổi máy chủ theo số đã xác thực.
4. **Không tự xoá mã ghép theo lời chưa xác thực.** Chỉ xoá khi máy chủ chứng minh được là nó đã gỡ máy con này, hoặc khi người trực bấm "Rời máy chủ này…" ở máy con.
5. **Không hạ cấp.** Máy con đã từng thấy máy chủ của mình chứng minh được thì từ đó không nhận máy nào không chứng minh được.

## 3. Phương án về trải nghiệm (đang làm theo A)

Chỗ đổi trải nghiệm duy nhất là: máy con đã ghép có phải ghép lại sau khi cập nhật không.

| Phương án | Bạn phải làm gì | Ưu | Khuyết |
| --- | --- | --- | --- |
| **A. Giữ ghép cũ, tự nâng cấp (khuyến nghị)** | Không làm gì. Cập nhật máy nào trước cũng được | Không gián đoạn buổi nhóm, phòng phụ ở xa không cần người đọc mã 6 số. Bí mật dùng để chứng minh là mã thiết bị đang có | Tới khi cả hai máy cùng bản mới, cặp máy đó chạy như cũ (chưa được bảo vệ). Mã thiết bị cũ từng đi trên mạng dạng văn bản vẫn được dùng tiếp |
| B. Bắt ghép lại mọi máy con | Sau khi cập nhật, gõ lại mã 6 số cho từng máy con, kể cả phòng phụ | Mã thiết bị mới hoàn toàn | Mỗi máy một lần thao tác, phòng phụ cần người đứng đọc mã. Mã mới vẫn đi trên mạng chưa mã hoá lúc cấp, nên lợi thêm rất ít |
| C. Như A nhưng máy con bản mới từ chối ngay máy chủ bản cũ | Phải cập nhật máy chủ trước rồi mới tới máy con | Không có giai đoạn chạy kiểu cũ | Cập nhật sai thứ tự thì máy con mất hình tới khi máy chủ lên bản mới; rủi ro nếu rơi vào trước giờ nhóm |

Khuyến nghị A: lợi bảo vệ gần bằng B và C mà không có thao tác hay rủi ro nào cho buổi nhóm. Giai đoạn chạy kiểu cũ ngắn vì cả hai máy đều tự cập nhật.

Hai đổi nhỏ có ở cả ba phương án, đã tự chốt (dễ đổi về sau):

- Máy chủ mất danh sách máy con (cài lại máy, xoá Keychain) thì máy con **không tự về màn ghép** nữa, vì lời từ chối đó không xác thực được. Máy con giữ hình cuối, dòng tình trạng ghi rõ, người trực bấm "Rời máy chủ này…" rồi ghép lại. Bấm Gỡ ở máy chủ thì máy con vẫn tự về màn ghép như cũ (mục 4.4).
- Máy chủ có thêm cảnh báo nhẹ khi một máy con báo thấy máy tự nhận là máy chủ mà không chứng minh được (mục 6).

## 4. Thiết kế C1

### 4.1 Đường mới `POST /node/prove`

Thêm vào, không tăng `proto`. Không cần và không được gửi mã thiết bị.

| Mục | Giá trị |
| --- | --- |
| Thân | `{"nodeID":"<UUID>","nonce":"<43 ký tự base64url>"}`; `nonce` là 32 byte ngẫu nhiên, mỗi lần hỏi một số mới. Trần thân 1 KB |
| `200` | `{"addr","epoch","masterID","proof","status","term"}`; `status` là `paired` hoặc `revoked`; `term` luôn có (0 khi chưa có nhiệm kỳ) |
| `404 {"error":"unknown-node"}` | Máy chủ không biết `nodeID` này (chưa từng ghép, hoặc đã mất danh sách) |
| `400 {"error":"nonce"}` | `nonce` không đúng 43 ký tự base64url |
| `429 {"error":"rate"}`, `Retry-After: 60` | Quá 30 lần mỗi phút từ một địa chỉ (dùng lại bộ đếm của `POST /node/pair`, ngưỡng riêng) |
| Máy chủ bản cũ | `404 {"error":"not-found"}` (đường lạ) |

Thứ tự kiểm chung giữ như mục "Mã trạng thái chung" của giao thức: `not-local` trước, rồi đường, phương thức, giới hạn tốc độ, trần thân.

**Chuỗi được ký.** `proof` = base64url không đệm của HMAC-SHA256, khoá là 43 byte UTF-8 của mã thiết bị, thông điệp là tám dòng nối bằng `\n` (không có `\n` cuối):

```text
trinhchieu-node-prove-v1
<status>
<nodeID, UUID chữ thường>
<nonce nguyên văn>
<masterID, UUID chữ thường>
<term, số thập phân>
<epoch, UUID chữ thường>
<addr>
```

`addr` là địa chỉ **phía máy chủ** của chính kết nối TCP đang trả lời, dạng chuẩn: IPv4 `a.b.c.d`; IPv6 tám nhóm hex chữ thường không rút gọn, bỏ vùng mạng (`%en0`), địa chỉ `::ffff:a.b.c.d` ghi thành IPv4. Tầng ứng dụng điền vào trường mới `NodePeer.localAddress`; rỗng thì `addr` rỗng. Hàm chuẩn hoá đặt cạnh `NodeRegistry.cleanAddress`, dùng chung hai phía.

So `proof` trong thời gian cố định (dùng lại hàm so của mã 6 số).

### 4.2 Vì sao có `addr`

Đường `prove` không cần mã, nên một máy lạ có thể chuyển câu hỏi của máy con sang máy chủ thật rồi chuyển câu trả lời về. Máy chủ thật luôn ký địa chỉ của chính nó, còn máy con so `addr` với địa chỉ nó đã gọi: hai số khác nhau thì từ chối. Luật so:

| Nguồn của địa chỉ máy chủ | So `addr` |
| --- | --- |
| Tìm qua Bonjour | Bắt buộc bằng địa chỉ đã gọi (sau chuẩn hoá) |
| Người trực gõ ở ô "Nhập địa chỉ máy chủ…" | Không so. Địa chỉ do người gõ, máy lạ không chen vào được, và đường VPN có thể đổi địa chỉ giữa đường |

`NodeMasterEndpoint` thêm trường `source` (`bonjour`, `manual`), mặc định `bonjour`. Trình dò Bonjour đã đổi tên máy thành địa chỉ số trước khi báo (`NodeMasterBrowser.text`); trường hợp còn là tên (`.name`) thì coi như không khớp.

### 4.3 Máy con (`NodeClient`)

Thêm bước **chứng minh** trước mọi lần mở luồng có mã thiết bị. Vẫn theo lối "sự kiện vào, việc ra": câu hỏi là một `NodeRequest` thường (mục đích mới `.prove`), không có tiêu đề `Authorization`; `nonce` sinh từ bộ sinh ngẫu nhiên đã truyền vào (như `makeCode`).

Trạng thái thêm:

| Trường | Nghĩa | Lưu |
| --- | --- | --- |
| `secured` | Máy chủ đã ghép từng chứng minh được ít nhất một lần | Lưu cùng mã thiết bị (Keychain); đưa lại ở `.start(…, secured:)`; việc ra mới `.masterSecured` khi đổi từ `false` sang `true` |
| `proven` | Địa chỉ, `masterID`, `term`, `epoch` của lần chứng minh đang dùng | Không lưu |
| `distrusted` | Tối đa 8 địa chỉ vừa chứng minh hỏng, mỗi mục giữ 30 giây | Không lưu |

Luật:

1. `masterFound` không còn so `term` của Bonjour và không còn nhánh "sang ngay". Một địa chỉ mới cùng `masterID` (hoặc địa chỉ gõ tay) khác địa chỉ đang dùng thì chỉ được **hỏi `prove`** (tối đa một câu hỏi đang bay, không hỏi địa chỉ trong `distrusted`). Luồng đang chạy không bị đụng tới trong lúc hỏi.
2. Kết quả `prove` hợp lệ khi đủ: `proof` đúng, `nonce` là số vừa gửi, `masterID` bằng `savedMasterID` (khi đã có), `addr` đạt luật 4.2, `term` hợp lệ (`StandbyTerm.isValid`).
3. Hợp lệ, `status` là `paired`:
   - `term` thấp hơn `highestTerm`: máy chính cũ, làm như `staleMaster` hôm nay.
   - Đang có luồng tới máy khác và `term` cao hơn: sang máy mới (thay nhánh "sang ngay" cũ), rồi `raiseTerm`.
   - Còn lại: ghi `proven`, đặt `secured`, mở luồng tới đúng địa chỉ đó.
4. Hợp lệ, `status` là `revoked`: làm đúng như nhận sự kiện `revoked` hôm nay (xoá mã, về màn ghép).
5. `hello` trên luồng phải khớp `proven` về `masterID`, `term`, `epoch`. Lệch (máy chủ vừa mở lại hay vừa đổi nhiệm kỳ) thì đóng luồng, không áp gì, hỏi `prove` lại ngay. `raiseTerm` chỉ còn gọi từ kết quả `prove`.
6. `401` ở bất kỳ đường nào, hoặc luồng bị từ chối: bỏ `proven`, hỏi `prove` lại. Không gọi `credentialsRejected` trực tiếp nữa. Sự kiện `revoked` trên luồng của địa chỉ đã chứng minh vẫn có hiệu lực ngay như cũ.
7. Không hợp lệ (sai `proof`, sai `addr`, sai `masterID`, `unknown-node`, hoặc `not-found` khi `secured` là `true`): đưa địa chỉ vào `distrusted`, đếm vào `unverifiedMasters`, giữ mã thiết bị, giữ hình, tìm tiếp. Nếu không còn địa chỉ nào khác: pha `.reconnecting`, thử lại theo nhịp 5, 10, 30 giây rồi 30 giây mãi, ra việc mới `.masterUnverified(reason)` để cửa sổ máy con hiện dòng tình trạng (mục 6). Lý do: `refused` (máy chủ không nhận ra máy này), `mismatch` (không chứng minh được), `outdated` (máy chủ bản cũ sau khi đã từng xác minh).
8. `not-found` khi `secured` là `false` (ghép từ bản cũ, máy chủ chưa cập nhật): **chế độ cũ**. Mở luồng như hôm nay, `401` xoá mã như hôm nay, `term` đọc từ `hello` như hôm nay; riêng nhánh "sang ngay theo Bonjour" thì không còn ở mọi chế độ. Mỗi lần nối lại vẫn hỏi `prove` trước, nên máy chủ vừa cập nhật là máy con tự chuyển sang chế độ mới và đặt `secured`.
9. Lỗi mạng, hết hạn (8 giây, `NodeClient.requestTimeout`), `429`: coi như nối không được, theo `NodeReconnectPolicy` và `Retry-After` như các đường khác.
10. Kết quả `proven` dùng lại cho các lần nối lại tới cùng địa chỉ tới khi gặp điều 5 hoặc 6, để mạng chập chờn không thêm một lượt hỏi mỗi lần.

Ghép lần đầu (chưa có mã) không đổi. Trả lời `200` của `GET /node/pair/<requestID>` đặt `secured` là `false`; lần nối đầu tiên sẽ hỏi `prove` và đặt lên `true`.

Báo cáo thêm trường tuỳ chọn `unverifiedMasters` (số địa chỉ chứng minh hỏng trong 10 phút gần nhất, kẹp 0 đến 99, chỉ ghi khi lớn hơn 0).

### 4.4 Máy chủ (`NodeRegistry`, `NodeRouter`)

- `NodeRouter` thêm đường `prove`, trả `NodeResponse` thường. Không ném lỗi, thân rác thành mã HTTP như các đường khác.
- `NodeRegistry` thêm hàm thuần dựng câu chứng minh từ `nodeID`, `nonce`, `masterID`, `term`, `epoch`, `addr`.
- **Dấu đã gỡ.** `revoke` giữ lại cặp (`nodeID`, mã thiết bị đã chết) tối đa 16 mục, 30 ngày, để ký được `status: revoked` cho máy con đang tắt lúc bị gỡ. Mã đã chết không còn qua được `authenticate`. Lưu trong `NodeRegistryArchive` bằng khoá tuỳ chọn `revoked` (Keychain, mục `node.paired`); bản cũ đọc bỏ qua khoá lạ, bản mới đọc khoan dung (mục hỏng bị bỏ). Ghép lại cùng `nodeID` thì xoá dấu. Danh sách gửi máy dự phòng (`GET /node/standby/registry`) kèm luôn khoá này để máy vừa nhận quyền ký được như máy chính.
- Máy con bản cũ vẫn nối như hôm nay (gửi mã, không hỏi `prove`). Máy chủ không bảo vệ được máy con bản cũ, chỉ hiện "nên cập nhật" (mục 6) dựa trên `NodeAppInfo` trong báo cáo.

### 4.5 Máy chính mở lại (`StandbyProbe`, `MasterStartup`)

- `StandbyProbe` thôi đọc `term` từ TXT Bonjour và thôi gửi `Authorization` tới địa chỉ thấy qua Bonjour. Với mỗi địa chỉ cùng `masterID`, hỏi `prove` bằng `nodeID` của mục "máy chính" trong danh sách đã gửi máy dự phòng và kiểm bằng mã riêng `StandbyMasterToken`; luật `addr` như 4.2 (địa chỉ máy dự phòng đã lưu trong cài đặt tính là `manual`).
- Chỉ kết quả đã chứng minh mới vào `MasterStartup.decide`. `GET /node/term` có mã chỉ còn gọi tới địa chỉ đã chứng minh (lấy `since`), hoặc tới địa chỉ máy dự phòng đã lưu khi máy đó trả `not-found` cho `prove` (máy dự phòng bản cũ).
- Máy quảng bá cùng `masterID` mà không chứng minh được: không chặn máy chính làm máy chủ, chỉ ghi nhật ký mã `node` và cảnh báo nhẹ như mục 6. Lưới an toàn sẵn có vẫn còn: máy con đã theo nhiệm kỳ cao hơn gửi `X-Node-Term`, máy chủ hỏi người trực (`NodeHub.higherTermSeen`).

### 4.6 HMAC-SHA256 không thư viện ngoài

`NodeSync` chỉ phụ thuộc `CoreModel` và `LocalWeb`. Dời `StreamingSHA256` (đang là kiểu nội bộ của `LibraryStore`) sang `CoreModel` thành kiểu `public`, `LibraryStore` dùng lại; thêm HMAC-SHA256 thuần Swift cạnh đó. Trên Mac dùng CryptoKit qua `#if canImport(CryptoKit)` như `MediaHasher`. Test bằng véc-tơ RFC 4231 trên cả hai nền tảng.

## 5. Thiết kế C6

Sửa ở máy chủ là chính, nên máy con bản cũ cũng được lợi ngay khi máy chủ cập nhật.

1. **`SSEFanout` (`LocalWeb`)**: `setSnapshot` nhận thêm danh sách sự kiện kèm (tối đa 8). Khi bỏ hàng, hàng mới là `resync` rồi các sự kiện kèm theo đúng thứ tự, trong một bước của actor, nên sự kiện tới sau không chen trước. Các sự kiện kèm dùng cùng số `sequence` hiện tại như `resync` và không vào bộ đệm phát lại; `Last-Event-ID` không lệch. Gọi một tham số như cũ thì hành vi y như cũ (trang phụ đề, remote web không đổi).
2. **`NodeHub`**: mỗi khi một trong các thứ sau của một máy con đổi, đặt lại danh sách kèm của máy đó: `assign`, `config` (khi đã đặt), `playout` (khi máy đó từng có), `testPattern` (luôn có: đang tắt thì gửi `{"displays":[],"seconds":0}`), `manifest` (khi đã có danh sách), và `handover` còn hạn cho máy dự phòng. Thân mỗi sự kiện lấy từ đúng hàm đang dựng lời chào, không viết bộ dựng thứ hai.
3. **Thân `resync`** thêm khoá `"state":1`: báo máy con rằng trạng thái ngoài cảnh đi kèm ngay sau. Phần còn lại (cảnh, phụ đề, nguồn vào, nhạc, tiếng chương trình, bản sao dự phòng) vẫn lấy bằng `GET /node/scene` như hôm nay.
4. **`NodeClient`**: nhận `resync` không có `state` (máy chủ bản cũ) thì sau `GET /node/scene`, đóng luồng và mở lại **không** kèm `Last-Event-ID` để nhận lời chào đầy đủ. Không quá một lần mỗi 60 giây, để đường đang nghẽn không thành vòng nối lại. Có `state` thì không làm gì thêm.

Không tăng `proto`: sự kiện kèm là các sự kiện sẵn có, khoá `state` là thêm vào.

## 6. Giao diện và câu chữ

Không thêm thành phần giao diện mới, chỉ thêm giá trị cho dòng tình trạng và danh sách cảnh báo sẵn có, nên không cần mẫu HTML riêng. Câu chữ đi qua `UIText` (Việt và Anh, TQ.1), đặt ở `NodeModeText` và `NodeHostText`.

| Chỗ | Khi nào | Câu |
| --- | --- | --- |
| Cửa sổ máy con, dòng tình trạng | `.masterUnverified(.refused)` | "Máy chủ không nhận ra máy này. Hệ thống giữ hình cuối và đang thử lại. Nếu bạn đã cài lại máy chủ, bấm Rời máy chủ này… rồi ghép lại." |
| Cửa sổ máy con, dòng tình trạng | `.masterUnverified(.mismatch)` | "Có máy tự nhận là máy chủ nhưng không xác minh được. Hệ thống bỏ qua máy đó và đang tìm máy chủ đã ghép." |
| Cửa sổ máy con, dòng tình trạng | `.masterUnverified(.outdated)` hoặc chế độ cũ | "Máy chủ đang chạy bản cũ nên chưa xác minh được. Hãy cập nhật Hệ thống trên máy chủ." |
| Máy chủ, cảnh báo nhẹ (`NodeWarning` mới `unverifiedMaster`) | Báo cáo của máy con có `unverifiedMasters` lớn hơn 0 | "Máy con <tên> thấy một máy khác tự nhận là máy chủ. Hệ thống đã bỏ qua máy đó. Hãy kiểm tra các máy trong mạng." |
| Máy chủ, thẻ máy con | Máy con bản chưa có `prove` | "Nên cập nhật Hệ thống trên máy con này để nối an toàn hơn." |

Màn đầu ra của máy con không hiện gì thêm: giữ khung cuối (quy tắc độ bền).

## 7. Tương thích bản cũ và bản mới

| Máy chủ | Máy con | Kết quả |
| --- | --- | --- |
| Mới | Mới | Có xác minh. Không ghép lại. `secured` bật ở lần nối đầu |
| Mới | Cũ | Chạy như hôm nay. Máy chủ hiện "Nên cập nhật…". C6 đã được sửa nhờ sự kiện kèm |
| Cũ | Mới, chưa từng xác minh | Chế độ cũ (4.3 điều 8), dòng tình trạng nhắc cập nhật máy chủ. C6 sửa bằng nối mới (5 điều 4) |
| Cũ | Mới, đã từng xác minh | Máy con không nối (không hạ cấp). Chỉ xảy ra khi cài lùi bản máy chủ; cách ra: cập nhật máy chủ, hoặc "Rời máy chủ này…" rồi ghép lại |
| Máy dự phòng nhận quyền | Mới | Máy dự phòng có danh sách kèm mã nên chứng minh được; máy con tự theo, nhiệm kỳ lấy từ câu chứng minh |

Máy con mà `highestTerm` đã bị nâng sai trước khi có bản sửa sẽ coi máy chủ thật là máy chính cũ. Cách ra không đổi: "Rời máy chủ này…" rồi ghép lại (đặt lại nhiệm kỳ). Không tự sửa được vì máy chính cũ thật cũng chứng minh được.

## 8. Chia PR và test

Ba PR nối tiếp, một thread Opus 5.5 (PR 1 và PR 2 cùng sửa `NodeClient.swift`, `NodeHub.swift` nên không chạy song song). Mỗi PR: `.changes/`, bản đồ mã (`scripts/ban-do.py --sync`), dòng tra theo triệu chứng mới ở `docs/ban-do-ma.md`, sửa `docs/giao-thuc-may-con.md` và `NodeSync/CLAUDE.md`, `scripts/check.sh --quick`.

### PR 1 (Linux): C6

Tệp: `LocalWeb/SSEFanout.swift`, `NodeSync/NodeHub.swift`, `NodeClient.swift`, `NodeSimulation`, `NodeReplay`.

| Test | Kiểm |
| --- | --- |
| `SSEFanoutTests` | Tràn hàng: ra `resync` rồi sự kiện kèm đúng thứ tự; sự kiện tới sau xếp sau; `Last-Event-ID` nối lại không lặp, không sót; gọi kiểu cũ ra y như cũ |
| `NodeHubTests` | Người nghe không đọc, phát quá 32 sự kiện có lẫn đổi vai, đổi tuỳ chọn, tắt Ảnh thử, đổi Danh sách cần có: đọc hết hàng thì trạng thái máy con bằng máy chủ |
| `NodeClientTests` | `resync` không có `state`: nối mới một lần, lần hai trong 60 giây thì không; có `state`: không nối lại |
| `node-replay` | Kịch bản mới `kich-ban-tran-hang.jsonl`; thêm bất biến "hết nghẽn thì vai, tuỳ chọn, Ảnh thử, số Danh sách cần có của máy con bằng máy chủ" cho mọi kịch bản |

### PR 2 (Linux): C1 phần lõi

Tệp: `CoreModel` (SHA-256, HMAC), `LibraryStore/SHA256.swift` (dùng lại), `NodeSync/NodeRegistry.swift`, `NodeRouter.swift`, `NodeProtocol.swift` hoặc tệp mới `NodeProof.swift` (tệp nguy hiểm: tên trường, chuỗi được ký), `NodeClient.swift`, `NodeClientTypes.swift`, `NodeHostText.swift`, `NodeModeText.swift`, `NodeSimulation`.

| Test | Kiểm |
| --- | --- |
| HMAC | Véc-tơ RFC 4231; một véc-tơ `proof` cố định (sinh lúc code, ghi vào test và vào `docs/giao-thuc-may-con.md`) để hai bản về sau không lệch chuỗi được ký |
| `NodeRouterTests` | `prove`: đúng, `unknown-node`, `nonce` hỏng, quá trần thân, `not-local`, giới hạn tốc độ, máy đã gỡ ra `revoked`, không cần và không đọc `Authorization` |
| `NodeRegistryTests` | Dấu đã gỡ: trần 16, hết 30 ngày, ghép lại thì xoá, qua vòng lưu và nạp, kho cũ không có khoá vẫn đọc được |
| `NodeClientTests` | Từng điều của 4.3; đặc biệt: không có yêu cầu nào mang `Authorization` tới địa chỉ chưa chứng minh; `401` và `unknown-node` không xoá mã; Bonjour có `term` lớn không đổi `highestTerm`, không đóng luồng đang chạy; `hello` lệch `proven` thì không áp cảnh nào; không hạ cấp khi `secured`; chế độ cũ khi chưa `secured` |
| `node-replay` | Kịch bản mới `kich-ban-may-la.jsonl` với bước `impostor` (quảng bá cùng `masterID`, các kiểu trả lời: không có `prove`, `proof` sai, chuyển tiếp câu trả lời của máy chủ thật, `401`). Bất biến: máy con không gửi mã cho máy lạ, không xoá mã, không đổi nhiệm kỳ, không áp cảnh của máy lạ. Chạy lại `kich-ban-du-phong.jsonl`: nhận quyền, bàn giao, máy chính cũ quay lại vẫn đạt (đầu ra mẫu có thể đổi, dựng lại có chủ ý) |
| Tệp hỏng, số lạ | Thân `prove` và trả lời `prove` rác, `term` âm hay quá lớn, `addr` dài, UUID hỏng: không văng, coi là không hợp lệ |

### PR 3 (Mac): nối vào ứng dụng

Tệp: `App/TrinhChieu/Nodes/NodeBridge.swift` (điền `NodePeer.localAddress` từ kết nối), `NodeModeController.swift` (lưu và đưa lại `secured`, đánh dấu địa chỉ gõ tay là `manual`, hiện `.masterUnverified`), `StandbyProbe.swift`, `StandbyHostController.swift`, bảng chuỗi tiếng Anh. Kiểm bằng `scripts/check.sh --full` trên Mac Studio.

Danh sách thử tay (hai máy Mac, thêm một máy thứ ba nếu có):

1. Cập nhật cả hai máy. Máy con đã ghép tự nối lại, không hỏi mã, hình lên như trước.
2. Chỉ cập nhật máy con, máy chủ để bản cũ: máy con vẫn có hình, cửa sổ máy con nhắc cập nhật máy chủ.
3. Chỉ cập nhật máy chủ: máy con bản cũ vẫn có hình, thẻ máy con ở máy chủ hiện "Nên cập nhật…".
4. Ở máy chủ bấm Gỡ một máy con đang nối: máy con về màn ghép ngay.
5. Tắt máy con, bấm Gỡ ở máy chủ, mở lại máy con: máy con về màn ghép.
6. Máy con nối bằng địa chỉ gõ tay (và qua VPN nếu có): nối được như trước.
7. Có máy dự phòng: nhận điều khiển ở máy dự phòng, máy con tự theo trong vài giây; mở lại máy chính cũ, nó hiện hộp hỏi như trước.
8. Rút dây mạng máy con 10 giây giữa lúc đổi vai màn và bật tắt Ảnh thử ở máy chủ, cắm lại: vai và Ảnh thử trên máy con đúng như máy chủ.
9. Đổi nhiều trang nhanh trong 30 giây khi máy con nối Wi-Fi yếu: hết nghẽn thì máy con đúng trang, đúng vai, vẫn chép media của mục sắp tới.

## 9. Ngoài phạm vi và việc để sau

- Người đứng giữa đường truyền (nghe lén, giả địa chỉ ở tầng mạng) vẫn đọc được mã thiết bị và sửa được tin. Chặn hẳn cần kênh mã hoá; ghi thành đề xuất 56 ở `docs/de-xuat.md`.
- Máy con **chưa ghép** vẫn hiện màn ghép cho bất kỳ máy chủ nào quảng bá, và mã 6 số không chứng minh máy chủ là ai. Người trực nhìn tên máy chủ trên màn ghép trước khi gõ mã. Sửa hẳn cần cách trao khoá có mật khẩu lúc ghép, cùng đề xuất 56.
- C2 đến C5, C7 trở đi của báo cáo không thuộc tệp này.

## 10. Cần xác nhận

- Phương án ở mục 3: làm theo A (coordinator chọn 2026-12-25). Phuoc muốn B hoặc C thì đổi được sau, không phải làm lại phần lõi.
- VPN của phòng phụ có đổi địa chỉ đích giữa đường không. Không chặn: máy con đường xa nối bằng địa chỉ gõ tay nên không so `addr`.
- Thời hạn dấu đã gỡ 30 ngày và trần 16 mục là số tự chọn.
