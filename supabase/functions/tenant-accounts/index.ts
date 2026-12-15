import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-supabase-api-version, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json", "Cache-Control": "no-store",
};
const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers });
  if (req.method !== "POST") return reply(405, { error: "Chỉ hỗ trợ POST." });
  try {
    const authorization = req.headers.get("Authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return reply(401, { error: "Vui lòng đăng nhập." });
    const url = Deno.env.get("SUPABASE_URL")!;
    const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authorization } }, auth: { persistSession: false },
    });
    const { data: identity, error: identityError } = await caller.auth.getUser();
    if (identityError || !identity.user) return reply(401, { error: "Phiên đăng nhập đã hết hạn." });
    const { contract_id, tenant_id, password, action } = await req.json();
    const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    if (!uuid.test(contract_id) || !uuid.test(tenant_id) || !["grant", "reset"].includes(action) ||
      typeof password !== "string" || password.length < 8 || password.length > 72) {
      return reply(400, { error: "Chọn người thuê và nhập mật khẩu từ 8 đến 72 ký tự." });
    }
    const { data: target, error: denied } = await caller.rpc("tenant_account_target", {
      p_contract_id: contract_id, p_tenant_id: tenant_id, p_reset: action === "reset",
    });
    if (denied) {
      // Lỗi nghiệp vụ (P0001) là thông báo tiếng Việt đã được kiểm duyệt: giữ nguyên để chủ trọ biết
      // lý do thật (thiếu SĐT, hợp đồng đã kết thúc...) thay vì chỉ thấy "không có quyền".
      const business = denied.code === "P0001" || (!denied.code && typeof denied.message === "string");
      return reply(403, { error: business ? denied.message : "Không thể kiểm tra quyền cấp tài khoản. Vui lòng thử lại." });
    }
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    let userId = target.user_id as string | null;
    let created = false;
    if (!userId) {
      const result = await admin.auth.admin.createUser({
        phone: target.phone, password, phone_confirm: true,
        app_metadata: { tenant_account: true }, user_metadata: { full_name: target.full_name },
      });
      if (result.error || !result.data.user) {
        const code = String((result.error as { code?: string } | null)?.code ?? "");
        if (code === "weak_password") {
          return reply(400, { error: "Mật khẩu chưa đủ mạnh theo cấu hình hệ thống. Hãy dùng mật khẩu dài hơn, gồm cả chữ và số." });
        }
        if (code === "phone_exists" || code === "user_already_exists") {
          return reply(409, { error: "SĐT này đã được dùng cho một tài khoản không phải tài khoản người thuê của hệ thống. Hãy liên hệ hỗ trợ để xử lý." });
        }
        if (code === "phone_provider_disabled" || code === "sms_send_failed") {
          return reply(503, { error: "Đăng nhập bằng số điện thoại chưa được bật trên hệ thống. Hãy bật nhà cung cấp Phone trong cấu hình xác thực." });
        }
        return reply(409, { error: "Không thể tạo tài khoản. SĐT có thể đã được dùng hoặc mật khẩu chưa đạt yêu cầu cấu hình." });
      }
      userId = result.data.user.id;
      created = true;
    }
    const binding = await admin.rpc("tenant_account_bind", {
      p_actor: identity.user.id, p_contract_id: contract_id, p_tenant_id: tenant_id,
      p_user_id: userId, p_phone: target.phone,
    });
    if (binding.error) {
      if (created) {
        // Dọn tài khoản vừa tạo; thử lại một lần để không để lại tài khoản mồ côi chặn lần cấp sau.
        const cleaned = await admin.auth.admin.deleteUser(userId!);
        if (cleaned?.error) await admin.auth.admin.deleteUser(userId!);
      }
      if (binding.error.code === "P0001" && typeof binding.error.message === "string") {
        return reply(409, { error: binding.error.message });
      }
      return reply(409, { error: "Dữ liệu hợp đồng đã thay đổi hoặc tài khoản đang được cấp ở lượt khác. Hãy tải lại và thử lại." });
    }
    if (action === "reset") {
      // Recheck permission just before changing a shared account's credentials.
      const check = await caller.rpc("tenant_account_target", {
        p_contract_id: contract_id, p_tenant_id: tenant_id, p_reset: true,
      });
      if (check.error || check.data.user_id !== userId) return reply(403, { error: "Không có quyền đặt lại mật khẩu." });
      const reset = await admin.auth.admin.updateUserById(userId!, { password });
      if (reset.error) return reply(400, { error: "Mật khẩu chưa đạt yêu cầu cấu hình xác thực." });
    }
    return reply(200, { ok: true, created, message: action === "reset" ? "Đã đặt lại mật khẩu."
      : created ? "Đã tạo tài khoản và cấp quyền vào đúng phòng."
      : "Đã cấp thêm quyền cho tài khoản SĐT hiện có. Người thuê dùng mật khẩu hiện tại; mật khẩu vừa nhập không thay đổi tài khoản." });
  } catch (_) {
    return reply(500, { error: "Không thể xử lý tài khoản. Vui lòng thử lại." });
  }
});
