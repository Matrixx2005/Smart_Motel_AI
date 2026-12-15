/// Khóa CÔNG KHAI VAPID — an toàn để nằm trong code (ngược lại khóa
/// RIÊNG TƯ chỉ đặt làm secret `VAPID_PRIVATE_KEY` của Edge Function
/// `send-debt-push`, KHÔNG BAO GIỜ đưa vào đây). Cặp khóa này được
/// tạo sẵn cho bạn — xem README mục 34 nếu muốn tự tạo cặp khóa khác
/// (và nhớ cập nhật LẠI CẢ 2 nơi: hằng số này + secret
/// VAPID_PRIVATE_KEY, nếu không người dùng đã đăng ký push trước đó
/// sẽ phải bật lại từ đầu).
const vapidPublicKey =
    'BKdiZRfbiWdr7A_uQ7gQPBiy7qpph81nAvw2As64R5OOqGqQxgJOs-9p1-ZA9LsQlqEYHz3vIFAbTCuvFKrPm8A';
