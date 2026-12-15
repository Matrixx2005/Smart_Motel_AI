import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers });
  if (req.method !== "POST") return new Response("{}", { status: 405, headers });
  try {
    const body = await req.json();
    const { contract_id, room_code, phone, paths } = body;
    if (typeof contract_id !== "string" || typeof room_code !== "string" || typeof phone !== "string" ||
        !Array.isArray(paths) || paths.length > 5 || paths.some((p) => typeof p !== "string" || p.length > 300)) {
      return new Response(JSON.stringify({ error: "Dữ liệu ảnh không hợp lệ." }), { status: 400, headers });
    }
    const authorization = req.headers.get("Authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) return new Response(JSON.stringify({ error: "Vui lòng đăng nhập." }), { status: 401, headers });
    const caller = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authorization } }, auth: { persistSession: false },
    });
    const identity = await caller.auth.getUser();
    if (identity.error || !identity.data.user) return new Response(JSON.stringify({ error: "Phiên đăng nhập không hợp lệ." }), { status: 401, headers });
    const verified = await caller.rpc("tenant_request_verified_photo_paths", {
      p_contract_id: contract_id, p_room_code: room_code, p_phone: phone, p_paths: paths,
    });
    if (verified.error) return new Response(JSON.stringify({ error: "Không có quyền xem ảnh này." }), { status: 403, headers });
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const urls: Record<string, string> = {};
    // Never sign caller-supplied paths; use only paths returned by verification.
    for (const path of (verified.data ?? []) as string[]) {
      const signed = await db.storage.from("tenant-request-photos").createSignedUrl(path, 600);
      if (!signed.error && signed.data?.signedUrl) urls[path] = signed.data.signedUrl;
    }
    return new Response(JSON.stringify({ urls }), { headers });
  } catch (_) {
    return new Response(JSON.stringify({ error: "Không tải được ảnh minh chứng." }), { status: 500, headers });
  }
});
