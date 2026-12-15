// Dùng chung cho các Edge Function nhắc nợ (send-debt-sms,
// send-debt-push): xác thực người gọi (JWT của chủ trọ/quản lý, lấy
// từ header Authorization mà Flutter tự gửi kèm khi gọi
// `functions.invoke`) có đúng là owner/manager của `property_id`
// được truyền vào không — KHÔNG tin tưởng `property_id` client gửi
// lên nếu không kiểm tra lại, tránh chủ trọ A gửi SMS/push cho nhà
// trọ B.
//
// Cách kiểm tra: tạo một client Supabase DÙNG CHÍNH JWT của người gọi
// (không phải service role) rồi query bảng `property_members` — RLS
// trên bảng này tự giới hạn chỉ thấy dòng của chính mình, nên nếu
// query trả về role owner/manager cho đúng property_id thì coi như
// hợp lệ.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

export async function requireManagerOrOwner(
  req: Request,
  propertyId: string,
): Promise<{ ok: true } | { ok: false; status: number; message: string }> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return { ok: false, status: 401, message: "Thiếu header Authorization." };
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const callerClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const { data: authData, error: authError } = await callerClient.auth.getUser();
  if (authError || !authData.user) {
    return { ok: false, status: 401, message: "Phiên đăng nhập không hợp lệ." };
  }

  const { data, error } = await callerClient
    .from("property_members")
    .select("role")
    .eq("property_id", propertyId)
    .eq("user_id", authData.user.id)
    .maybeSingle();

  if (error) {
    return { ok: false, status: 500, message: `Lỗi kiểm tra quyền: ${error.message}` };
  }
  if (!data || (data.role !== "owner" && data.role !== "manager")) {
    return { ok: false, status: 403, message: "Bạn không có quyền owner/manager ở nhà trọ này." };
  }
  return { ok: true };
}

/** Client service role — bỏ qua RLS, dùng để đọc danh sách công nợ
 * thật và ghi log/đọc subscription, SAU KHI đã xác thực quyền ở trên. */
export function serviceRoleClient() {
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return createClient(supabaseUrl, serviceKey);
}

export interface DebtorRow {
  contract_id: string;
  room_code: string;
  phone: string | null;
  full_name: string;
  total_debt: number;
}

/** Tổng hợp công nợ (hóa đơn chưa thu đủ) theo từng hợp đồng ĐANG
 * HOẠT ĐỘNG của một nhà trọ — dùng chung cho cả SMS và push. */
export async function fetchDebtorsForProperty(
  db: ReturnType<typeof serviceRoleClient>,
  propertyId: string,
): Promise<DebtorRow[]> {
  const { data: rows, error } = await db
    .from("invoices")
    .select(
      "contract_id, total, paid_amount, status, " +
        "contracts!inner(id, status, room_id, rooms!inner(code, property_id), " +
        "contract_tenants(is_representative, tenants(full_name, phone)))",
    )
    .eq("contracts.rooms.property_id", propertyId)
    .eq("contracts.status", "active")
    .in("status", ["issued", "partially_paid", "overdue"]);

  if (error) throw error;

  const byContract = new Map<string, DebtorRow>();
  for (const row of (rows ?? []) as any[]) {
    const remaining = Number(row.total) - Number(row.paid_amount);
    if (remaining <= 0) continue;
    const contract = row.contracts;
    const rep =
      (contract.contract_tenants as any[]).find((ct) => ct.is_representative) ??
      (contract.contract_tenants as any[])[0];

    const existing = byContract.get(row.contract_id);
    if (existing) {
      existing.total_debt += remaining;
    } else {
      byContract.set(row.contract_id, {
        contract_id: row.contract_id,
        room_code: contract.rooms.code,
        phone: rep?.tenants?.phone ?? null,
        full_name: rep?.tenants?.full_name ?? "",
        total_debt: remaining,
      });
    }
  }
  return Array.from(byContract.values()).filter((d) => d.total_debt > 0);
}

export function formatVnd(amount: number): string {
  return amount.toLocaleString("vi-VN") + "đ";
}

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
