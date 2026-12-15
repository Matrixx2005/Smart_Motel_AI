// Edge Function: send-debt-push
// Gọi từ Flutter: `Supabase.instance.client.functions.invoke('send-debt-push',
// body: {'property_id': propertyId})` — chủ trọ/quản lý bấm nút
// "Gửi thông báo trình duyệt nhắc nợ". Hàm này:
//   1. Xác thực người gọi đúng là owner/manager của property_id.
//   2. Tìm các hợp đồng còn nợ (dùng lại đúng fetchDebtorsForProperty
//      như send-debt-sms, để 2 kênh luôn tính ra CÙNG một con số nợ).
//   3. Gửi Web Push (chuẩn VAPID, qua package `web-push` của npm,
//      Deno import bằng `npm:` specifier) tới:
//      - MỌI subscription của property_id (chủ trọ/quản lý đã bật
//        thông báo trên Dashboard) — 1 thông báo TỔNG HỢP.
//      - subscription của TỪNG contract_id còn nợ (người thuê đã bật
//        thông báo ở /tra-cuu) — thông báo RIÊNG theo số nợ của họ.
//   4. KHÔNG sửa bảng nào — không cần log vào DB như SMS (push miễn
//      phí, không cần theo dõi chi phí); nếu gửi tới endpoint đã hết
//      hạn (lỗi 404/410), tự xóa dòng subscription đó khỏi
//      `push_subscriptions` để lần sau không gửi lại vô ích.
//
// Cần deploy bằng Supabase CLI + đặt secrets VAPID_PUBLIC_KEY/
// VAPID_PRIVATE_KEY/VAPID_SUBJECT — xem README mục 34.
import webpush from "npm:web-push@3.6.7";
import {
  corsHeaders,
  fetchDebtorsForProperty,
  formatVnd,
  requireManagerOrOwner,
  serviceRoleClient,
} from "../_shared/auth.ts";

function configureWebPush() {
  const publicKey = Deno.env.get("VAPID_PUBLIC_KEY");
  const privateKey = Deno.env.get("VAPID_PRIVATE_KEY");
  const subject = Deno.env.get("VAPID_SUBJECT") ?? "mailto:admin@example.com";
  if (!publicKey || !privateKey) {
    throw new Error("Chưa cấu hình VAPID_PUBLIC_KEY/VAPID_PRIVATE_KEY.");
  }
  webpush.setVapidDetails(subject, publicKey, privateKey);
}

interface SubscriptionRow {
  id: string;
  endpoint: string;
  p256dh: string;
  auth_key: string;
}

/** Gửi 1 push tới 1 subscription — nếu endpoint hết hạn (404/410) thì
 * tự xóa dòng subscription đó khỏi DB, các lỗi khác chỉ bỏ qua. */
async function sendOne(
  db: ReturnType<typeof serviceRoleClient>,
  sub: SubscriptionRow,
  payload: Record<string, unknown>,
): Promise<boolean> {
  try {
    await webpush.sendNotification(
      { endpoint: sub.endpoint, keys: { p256dh: sub.p256dh, auth: sub.auth_key } },
      JSON.stringify(payload),
    );
    return true;
  } catch (err: any) {
    if (err?.statusCode === 404 || err?.statusCode === 410) {
      await db.from("push_subscriptions").delete().eq("id", sub.id);
    }
    return false;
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

    configureWebPush();
    const db = serviceRoleClient();
    const debtors = await fetchDebtorsForProperty(db, property_id);

    let sent = 0;
    let failed = 0;

    // 1. Thông báo tổng hợp cho chủ trọ/quản lý đã bật push.
    const totalDebt = debtors.reduce((sum, d) => sum + d.total_debt, 0);
    if (debtors.length > 0) {
      const { data: ownerSubs } = await db
        .from("push_subscriptions")
        .select("id, endpoint, p256dh, auth_key")
        .eq("property_id", property_id);

      const ownerPayload = {
        title: "Nhắc nợ nhà trọ",
        body: `${debtors.length} phòng còn nợ, tổng ${formatVnd(totalDebt)}.`,
        url: "/dashboard",
      };
      for (const sub of (ownerSubs ?? []) as SubscriptionRow[]) {
        (await sendOne(db, sub, ownerPayload)) ? sent++ : failed++;
      }
    }

    // 2. Thông báo riêng cho từng người thuê còn nợ đã bật push.
    for (const debtor of debtors) {
      const { data: tenantSubs } = await db
        .rpc("tenant_push_recipients", { p_contract_id: debtor.contract_id });

      if (!tenantSubs || tenantSubs.length === 0) continue;

      const tenantPayload = {
        title: `Phòng ${debtor.room_code} còn nợ`,
        body: `Còn nợ ${formatVnd(debtor.total_debt)}. Vui lòng thanh toán sớm.`,
        url: "/tra-cuu",
      };
      for (const sub of tenantSubs as SubscriptionRow[]) {
        (await sendOne(db, sub, tenantPayload)) ? sent++ : failed++;
      }
    }

    return new Response(JSON.stringify({ sent, failed, total_debtors: debtors.length }), {
      headers: corsHeaders,
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: `Lỗi không xác định: ${err}` }), {
      status: 500,
      headers: corsHeaders,
    });
  }
});
