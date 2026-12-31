# Nexus AI Store — thiết kế kỹ thuật và kế hoạch triển khai

**Phạm vi:** Bản thử nghiệm của <span style="color:#67e8f9">shop Telegram</span>. Khách chọn hàng và nhận mã trong chat riêng. Chủ shop nhập kho, xem tồn và xác nhận thanh toán giả lập ngay trên Telegram.

🟢 **Đã kiểm tra** nghiệp vụ SQL bằng PostgreSQL nhúng PGlite.  
🔵 **Chờ nghiệm thu** trên n8n và bot Telegram staging, từ lúc nhận tin nhắn đến lúc khách nhận mã.

| Tệp bàn giao | Dùng khi nào |
| --- | --- |
| [Workflow n8n](./staging.n8n.json) | Import vào n8n rồi gắn credential cho các node. |
| [Schema và nghiệp vụ PostgreSQL](./shop.sql) | Khởi tạo cơ sở dữ liệu trống, tạo sản phẩm mẫu và ba mã thử. |
| [Kiểm thử SQL](./check.sql) | Kiểm tra quy tắc kho và đơn trên một database thử riêng, mới khởi tạo. |
| [Danh mục tham khảo](./catalog-infinity.sql) | Nạp 49 sản phẩm đã đối chiếu giá. Tệp chỉ tạo danh mục, không cấp mã giao cho khách. |

## Trạng thái triển khai ngày 31/12/2026

Bot [Nexus AI Store](https://t.me/NexusAIStore0401Bot) đã được tạo. Workflow đang tắt trong khi chờ cấu hình webhook. Nhập lại JSON mẫu ở giai đoạn này có thể làm mất liên kết credential trên bản đã cấu hình.

| Thành phần | Trạng thái đã xác minh |
| --- | --- |
| Telegram | Credential riêng của bot đã gắn vào trigger và cả ba node gửi tin. |
| PostgreSQL | Bốn node đã gắn credential riêng cho database <span style="color:#93c5fd">nexus_ai_store</span>. Có 49 sản phẩm tham khảo, một sản phẩm thử và ba mã DEMO khả dụng. |
| Cloudflare | <span style="color:#93c5fd">CLOUDFLARE_API_TOKEN_N8N</span> đã đọc được cấu hình đúng tunnel, HTTP 200. Chưa kiểm tra quyền ghi. |
| Định tuyến | Cần thêm tuyến riêng cho webhook trước khi bật workflow. |

### Thứ tự đưa webhook vào chạy thử

🔵 **Webhook công khai chưa bật.** Cần nghiệm thu qua Telegram sau khi chọn đích triển khai và cấu hình tuyến.

🟢 **Kết quả thử trên PostgreSQL:** Đặt hai mã ở mức 5.000đ/mã tạo đơn 10.000đ. Lần xác nhận thanh toán thứ hai bị từ chối. Hàm giao hàng trả đúng hai mã đã giữ và còn một mã khả dụng. Giao dịch kiểm thử được rollback; ba mã còn nguyên cho lần thử qua Telegram. Chưa xác minh việc gửi tin tới khách.

1. Lưu cấu hình ingress và phiên bản hiện tại ở nơi riêng trên server. Lấy đường dẫn webhook production từ Telegram Trigger của Nexus. Chèn quy tắc khớp chính xác hostname và đường dẫn này trước tuyến mặc định, trỏ tới instance chạy workflow Nexus. Kiểm tra phiên bản ngay trước khi ghi để tránh ghi đè thay đổi đồng thời.
2. Đọc lại ingress bằng API và kiểm tra connector đã nhận phiên bản mới. Đối chiếu các tuyến cũ. Xác nhận URL webhook mà n8n sẽ đăng ký dùng HTTPS và hostname đã chọn. Nếu phải đổi cấu hình chung hoặc khởi động lại n8n, kiểm tra trước ảnh hưởng tới các workflow cùng instance.
3. Kích hoạt workflow và kiểm tra URL đăng ký qua getWebhookInfo. Từ chat khách thử, gửi <span style="color:#93c5fd">/shop</span>. Đạt khi tin nhắn trả về chứa sản phẩm và giá từ database Nexus. Đồng thời xác nhận trang gốc của tên miền vẫn hoạt động.
4. Xác minh ID quản trị và kiểm tra ba mã DEMO đã có cho sản phẩm thử. Đặt hai mã, xác nhận thanh toán giả lập và đối chiếu lịch sử giao. Tồn khả dụng cuối cùng phải bằng một.

Nếu nghiệm thu định tuyến thất bại, tắt workflow Nexus và gỡ riêng quy tắc vừa thêm. Đối chiếu cấu hình hiện hành trước khi khôi phục để giữ các thay đổi của dịch vụ khác.

## 1. Từ danh mục đến lúc nhận hàng

Khách gõ <span style="color:#93c5fd">/shop</span>. Mỗi nút trong danh mục hiện tên sản phẩm, đơn giá và số lượng còn bán được. Khi chọn sản phẩm, khách thấy mô tả và nút **Mua ngay**. Bot hỏi số lượng. Trong bản thử, nhập số lượng hợp lệ là bước xác nhận đặt hàng.

Ví dụ, khách mua hai mã giá 5.000đ. Bot tạo đơn 10.000đ, giữ hai mã trong 10 phút và gửi một tệp QR mô phỏng. QR chỉ chứa mã đơn, số tiền và nội dung tham chiếu. Chủ shop dùng <span style="color:#93c5fd">/pay ID</span> để thử nhánh giao hàng. Khách có thể xem 10 đơn gần nhất bằng <span style="color:#93c5fd">/history</span>.

```mermaid
flowchart TD
    A["Telegram · /shop"] --> B["Chọn sản phẩm và số lượng"]
    B --> C{"Đủ hàng và chưa có đơn chờ?"}
    C -->|Có| D["Giữ mã · tạo đơn và QR thử"]
    C -->|Không| E["Báo lý do trong chat"]
    D --> F["Admin xác nhận thanh toán thử"]
    D --> G["Khách hủy hoặc hết hạn"]
    F --> H["Gửi các mã đã giữ"]
    G --> I["Trả mã về kho"]
    classDef system fill:transparent,stroke:#67e8f9,color:#67e8f9;
    classDef flow fill:transparent,stroke:#c4b5fd,color:#c4b5fd;
    classDef data fill:transparent,stroke:#93c5fd,color:#93c5fd;
    class A system;
    class B,C,F,G flow;
    class D,E,H,I data;
```

## 2. Workflow n8n

Một workflow có hai điểm bắt đầu độc lập. Nhánh <span style="color:#c4b5fd">nhận đơn</span> chạy theo thao tác của khách. Nhánh <span style="color:#c4b5fd">giao hàng</span> chạy mỗi phút và tiếp tục xử lý cả khi khách đã đóng Telegram.

### Nhánh nhận tin và đặt hàng

| Node trong JSON | Dữ liệu vào | Xử lý và kết quả |
| --- | --- | --- |
| Telegram staging | Tin nhắn hoặc callback khi bấm nút | Nhận update từ bot staging. |
| Tin nhắn riêng | Update Telegram | Chỉ xử lý chat riêng của người gửi. Lấy ID sự kiện, ID người dùng và nội dung lệnh từ tin nhắn hoặc nút. |
| Xử lý lệnh | Ba giá trị đã chuẩn hóa | Gọi <span style="color:#93c5fd">shop.handle</span> bằng tham số SQL. Kiểm tra update trùng, quyền admin, số lượng và tồn kho. Trả về người nhận, văn bản, danh sách nút và dữ liệu QR nếu vừa tạo đơn. |
| Trả lời | Văn bản và danh sách nút | Gửi tin nhắn kèm bàn phím. Nút chọn món mang ID sản phẩm để lần bấm tiếp theo mở đúng món. |
| QR giả lập | Dữ liệu của đơn vừa tạo | Tạo ảnh GIF trong workflow. Các thao tác xem danh mục, xem lịch sử hoặc nhập kho kết thúc mà không tạo ảnh. |
| Gửi QR thử | Tệp GIF và ID người mua | Gửi tệp vào chat riêng, có chú thích QR mô phỏng. |

### Nhánh hết hạn và giao hàng

| Node trong JSON | Việc thực hiện | Khi không có việc hoặc gặp lỗi |
| --- | --- | --- |
| Mỗi phút | Khởi động một lượt xử lý theo lịch. | Workflow cần được kích hoạt để lịch chạy. |
| Hết hạn | Gọi <span style="color:#93c5fd">shop.sweep</span>. Chuyển đơn chờ quá hạn sang expired, bỏ liên kết giữa đơn và mã. | Không có đơn quá hạn thì tiếp tục bước lấy đơn đã trả. |
| Lấy đơn đã trả | Gọi <span style="color:#93c5fd">shop.claim</span>. Lấy tối đa một đơn paid, giữ quyền xử lý hai phút và tăng số lần thử. | Không lấy được đơn thì kết thúc lượt. |
| Giao mã thử | Gửi các mã đã gắn với đơn đến đúng người mua. | Nếu gửi lỗi, đơn vẫn ở trạng thái paid. Sau khi hết thời gian giữ quyền xử lý, lượt sau có thể thử lại. |
| Đánh dấu đã gửi | Chuyển đơn sang sent nếu ID đơn và số lần thử vẫn khớp. | Nếu Telegram đã nhận tin nhưng DB chưa ghi nhận, khách có thể nhận lại **cùng mã**. |

## 3. Kho và vòng đời đơn

Mỗi dòng trong <span style="color:#93c5fd">stock</span> đại diện cho một item. Số còn bán là số dòng chưa gắn đơn và chưa bị khóa. Khi khách đặt hai trong ba mã, tồn khả dụng giảm ngay từ ba xuống một. Giao thành công giữ nguyên con số một; hủy trước thanh toán đưa tồn trở lại ba.

```mermaid
flowchart LR
    P["pending · đang giữ mã"] -->|Admin xác nhận đúng hạn| A["paid · chờ gửi"]
    P -->|Chủ đơn hủy| C["cancelled"]
    P -->|Hết 10 phút| E["expired"]
    C --> R["Mã khả dụng"]
    E --> R
    A -->|Gửi và ghi nhận thành công| S["sent"]
    A -->|Hết 5 lượt thử| X["Cần kiểm tra giao hàng"]
    classDef flow fill:transparent,stroke:#c4b5fd,color:#c4b5fd;
    classDef data fill:transparent,stroke:#93c5fd,color:#93c5fd;
    classDef risk fill:transparent,stroke:#f87171,color:#f87171;
    class P,A flow;
    class C,E,R,S data;
    class X risk;
```

**Cần kiểm tra giao hàng** là tình huống vận hành. Giá trị trong DB vẫn là paid. Hệ thống giữ nguyên mã đã gán cho tới khi người vận hành đối chiếu xong.

| Bảng | Dữ liệu và quy tắc |
| --- | --- |
| product | Tên duy nhất, giá hiện hành và mô tả. Tổng tiền đã chốt trên đơn không đổi khi admin sửa giá. |
| stock | Mã duy nhất trong toàn kho, ID sản phẩm, ID đơn và cờ khóa bán. Nhập lại mã đã bán cũng được tính là trùng. |
| orders | Người mua, sản phẩm, số lượng, tổng tiền, hạn thanh toán, trạng thái và số lần gửi. Mỗi khách chỉ có một đơn pending. |
| session | Sản phẩm khách vừa chọn và đang nhập số lượng. Mở lại danh mục sẽ xóa lựa chọn cũ. |
| seen | ID sự kiện Telegram đã xử lý. Cùng một update gửi lại không tạo thêm đơn. |
| admins | Danh sách Telegram user ID có quyền nhập kho và xác nhận đơn thử. |

Các thao tác đặt, hủy và giải phóng mã chạy trong giao dịch PostgreSQL có khóa chung. Hai khách cùng đặt mã cuối phải lần lượt kiểm tra tồn. Worker giao hàng dùng khóa dòng để lấy đơn, sau đó gửi qua Telegram. Bản staging xử lý tối đa một đơn giao mỗi phút.

### Thao tác của chủ shop

1. Gửi <span style="color:#93c5fd">/admin</span> để xem cú pháp. Tạo hoặc sửa sản phẩm bằng lệnh ở ví dụ dưới. Bot trả về ID để nhập kho.
2. Gửi lệnh nhập và các mã trong **cùng một tin nhắn**, mỗi mã một dòng. Thay ID ví dụ bằng ID bot vừa trả. Bot báo số mã mới và số mã trùng.
3. Gửi <span style="color:#93c5fd">/stock</span> để xem còn bán, đang giữ, đã bán và đã khóa. Để khóa một mã còn bán được, gửi <span style="color:#93c5fd">/disable DEMO-D</span>.

```text
/product Gói thử | 5000 | Một mã sử dụng cho mỗi lượt mua
```

```text
/import 2
DEMO-D
DEMO-E
```

Bản thử hỗ trợ tối đa 30 sản phẩm, 100 dòng mã mỗi lần nhập và 1–10 mã mỗi đơn. Telegram và node nhận tin còn giới hạn độ dài tin nhắn. Chia lô nếu danh sách vượt 4.096 ký tự.

## 4. Đầu vào và cách chạy staging

| Đầu vào | Nơi cấu hình | Yêu cầu |
| --- | --- | --- |
| Bot token | Credential Telegram API trong n8n | Tạo bot thử riêng qua BotFather. Nhập token trực tiếp trong credential. |
| Telegram user ID quản trị | Bảng admins | Dùng ID số của chủ shop. Kiểm tra một tài khoản khác không gọi được lệnh quản trị. |
| URL HTTPS công khai | n8n và reverse proxy | Telegram phải truy cập được webhook. Đặt <span style="color:#93c5fd">WEBHOOK_URL</span> theo địa chỉ công khai nếu chạy sau proxy. |
| Kết nối PostgreSQL | Credential Postgres trong n8n | Host, cổng, database, tài khoản, mật khẩu và TLS. Dùng database staging riêng. |
| Khóa mã hóa credential | Cấu hình máy chủ n8n tự quản | Quản lý và sao lưu <span style="color:#93c5fd">N8N_ENCRYPTION_KEY</span> an toàn để có thể khôi phục credential. |
| Dữ liệu sản phẩm | Chat riêng của admin | Tên, mô tả, giá VND nguyên dương và mã thử bắt đầu bằng DEMO-. |

**Khởi tạo DB.** Chạy từ thư mục chứa bộ triển khai. Biến kết nối đầu tiên trỏ đến DB staging trống. Biến thứ hai trỏ đến một DB kiểm thử trống khác. Script kiểm thử rollback dữ liệu, nhưng PostgreSQL vẫn tăng sequence.

```sh
psql "$SHOP_DB_URL" -v ON_ERROR_STOP=1 -f shop.sql
psql "$SHOP_TEST_DB_URL" -v ON_ERROR_STOP=1 -f shop.sql -f check.sql
```

**Cấp quyền quản trị.** Trong DB staging, thay ID minh họa dưới đây bằng ID đã xác minh. Tài khoản kết nối từ n8n cần quyền dùng schema, bảng, sequence và các hàm nghiệp vụ.

```sql
INSERT INTO shop.admins (uid) VALUES (123456789)
ON CONFLICT DO NOTHING;
```

**Kích hoạt n8n.** Chọn **Import from File**, mở JSON, gắn cùng một credential Telegram vào trigger và các node gửi tin. Gắn credential PostgreSQL cho các node DB. Kiểm tra múi giờ Asia/Ho_Chi_Minh rồi kích hoạt workflow. Mở chat riêng với bot và gửi lệnh xem danh mục.

## 5. Kế hoạch nghiệm thu

| Mốc | Người thực hiện | Điều kiện đạt |
| --- | --- | --- |
| 1. Kết nối | Người triển khai và chủ shop | Bot hiện sản phẩm thử giá 5.000đ và tồn ba mã. Chỉ ID quản trị mở được chức năng nhập kho. |
| 2. Đơn đầu tiên | Khách thử và admin | Đặt hai mã. QR thử ghi đúng 10.000đ. Xác nhận hai lần nhưng khách chỉ được cấp hai mã đã giữ. Tồn còn một. |
| 3. Tranh mã cuối | Hai khách thử | Hai chat cùng đặt mã cuối. Chỉ một đơn giữ được mã. Người khác không thể hủy đơn đó. |
| 4. Hủy và hết hạn | Khách thử | Hủy một đơn đang chờ rồi đặt lại. Để đơn sau hết 10 phút. Cả hai trường hợp đều trả đủ mã về kho. |
| 5. Lỗi gửi tin | Người triển khai | Khách chặn bot trước lúc giao. Đơn còn paid. Mở chặn và kiểm tra lần gửi sau vẫn giao đúng mã ban đầu. |

### Xử lý sự cố và điều kiện mở bán

Nếu khách mất tin nhắn QR, kiểm tra <span style="color:#93c5fd">/history</span> trước khi tạo đơn mới. Với đơn paid chưa giao, truy vấn dưới đây cho biết số lần thử và thời điểm worker có thể nhận lại. Sau năm lượt, đối chiếu lịch sử gửi trước khi cho phép thử tiếp.

```sql
SELECT id, attempts, lease
FROM shop.orders
WHERE status = 'paid'
ORDER BY id;
```

🔴 **Kho thật cần cơ chế bảo vệ bí mật.** Bản staging lưu mã giả dạng rõ. Trước khi nạp item thật, cần mã hóa item bằng khóa tách khỏi DB, thiết kế kênh nhập kho an toàn và kiểm tra log, backup, quyền editor. JSON đã tắt lưu dữ liệu thực thi cho lần chạy thành công, lỗi và chạy tay.

🔵 **Thanh toán thật là mốc triển khai riêng.** Khi bán hàng số trong bot, Telegram yêu cầu dùng Stars. Bản thật cần giá XTR, kiểm tra đơn ở bước pre-checkout và ghi nhận ID thanh toán duy nhất khi nhận sự kiện thành công. Chỉ khi đã xác minh người mua, tiền tệ và số tiền mới chuyển đơn sang paid. Trước mở bán, nghiệm thu cả hoàn tiền, hỗ trợ khách và khôi phục dữ liệu. [Hướng dẫn thanh toán của Telegram](https://core.telegram.org/bots/payments-stars)
