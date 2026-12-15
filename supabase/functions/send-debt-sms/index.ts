// Edge Function: send-debt-sms
// Gọi từ Flutter: `Supabase.instance.client.functions.invoke('send-debt-sms',
// body: {'property_id': propertyId})` — chủ trọ/quản lý bấm nút "Gửi
// SMS nhắc nợ" trên Dashboard. Hàm này:
//   1. Xác thực người gọi đúng là owner/manager của property_id.
//   2. Tìm các hợp đồng ĐANG HOẠT ĐỘNG còn nợ (hóa đơn chưa thu đủ).
//   3. Gửi SMS THẬT qua eSMS.vn cho SĐT đại diện mỗi hợp đồng (nội
//      dung khác nhau theo số tiền nợ của từng phòng).
//   4. Ghi log mỗi lần gửi vào bảng `sms_notifications` (dù thành
//      công hay lỗi) để chủ trọ xem lại lịch sử.
//
// Cần deploy bằng Supabase CLI (không deploy được chỉ bằng SQL
// Editor) + đặt secrets ESMS_API_KEY/ESMS_SECRET_KEY/ESMS_BRANDNAME —
// xem README mục 34.
import {
  corsHeaders,
  fetchDebtorsForProperty,
  formatVnd,
  requireManagerOrOwner,
  serviceRoleClient,
} from "../_shared/auth.ts";

const ESMS_ENDPOINT =
  "https://rest.esms.vn/MainService.svc/json/SendMultipleMessage_V4_post_json/";

async function sendOneSms(phone: string, content: string): Promise<{ ok: boolean; error?: string }> {
  const apiKey = Deno.env.get("ESMS_API_KEY");
  const secretKey = Deno.env.get("ESMS_SECRET_KEY");
  const brandname = Deno.env.get("ESMS_BRANDNAME"); // có thể bỏ trống, dùng SmsType=8 (CSKH) nếu chưa đăng ký brandname

  if (!apiKey || !secretKey) {
    return { ok: false, error: "Chưa cấu hình ESMS_API_KEY/ESMS_SECRET_KEY." };
  }

  const body: Record<string, unknown> = {
    ApiKey: apiKey,
    SecretKey: secretKey,
    Content: content,
    Phone: phone,
    IsUnicode: 1, // giữ dấu tiếng Việt
    Sandbox: Deno.env.get("ESMS_SANDBOX") === "1" ? 1 : 0,
  };
  if (brandname) {
    body.SmsType = 2; // SMS brandname
    body.Brandname = brandname;
  } else {
    body.SmsType = 8; // CSKH — dùng đầu số mặc định của eSMS, không cần đăng ký brandname
  }

  try {
    const res = await fetch(ESMS_ENDPOINT, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    const json = await res.json();
    // eSMS trả CodeResult = "100" nghĩa là nhận thành công.
    if (json.CodeResult === "100") {
      return { ok: true };
    }
    return { ok: false, error: `eSMS lỗi ${json.CodeResult}: ${json.ErrorMessage ?? "không rõ"}` };
  } catch (err) {
    return { ok: false, error: `Lỗi gọi eSMS: ${err}` };
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { property_id } = await req.json();
    if (!property_id) {
      return new Response(JSON.stringify({ error: "Thiếu property_id." }), {
        status: 400,
        headers: corsHeaders,
      });
    }

    const authCheck = await requireManagerOrOwner(req, property_id);
    if (!authCheck.ok) {
      return new Response(JSON.stringify({ error: authCheck.message }), {
        status: authCheck.status,
        headers: corsHeaders,
      });
    }

    const db = serviceRoleClient();
    const debtors = await fetchDebtorsForProperty(db, property_id);

    const withPhone = debtors.filter((d) => d.phone && d.phone.trim() !== "");
    const skippedNoPhone = debtors.length - withPhone.length;

    let sent = 0;
    let failed = 0;
    const logs = [];

    for (const debtor of withPhone) {
      const content =
        `Phong ${debtor.room_code} con no ${formatVnd(debtor.total_debt)}. ` +
        `Vui long thanh toan som. Lien he chu nha tro neu co thac mac.`;
      const result = await sendOneSms(debtor.phone!, content);
      if (result.ok) sent++; else failed++;

      logs.push({
        contract_id: debtor.contract_id,
        phone: debtor.phone,
        message: content,
        total_debt: debtor.total_debt,
        status: result.ok ? "sent" : "failed",
        error_message: result.error ?? null,
      });
    }

    if (logs.length > 0) {
      const { error: logError } = await db.from("sms_notifications").insert(logs);
      if (logError) {
        // Không chặn phản hồi chỉ vì lỗi ghi log — SMS đã gửi/thất bại
        // là sự thật quan trọng hơn; chỉ báo kèm trong response.
        return new Response(
          JSON.stringify({
            sent,
            failed,
            skipped_no_phone: skippedNoPhone,
            log_error: logError.message,
          }),
          { headers: corsHeaders },
        );
      }
    }

    return new Response(
      JSON.stringify({ sent, failed, skipped_no_phone: skippedNoPhone, total_debtors: debtors.length }),
      { headers: corsHeaders },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: `Lỗi không xác định: ${err}` }), {
      status: 500,
      headers: corsHeaders,
    });
  }
});
