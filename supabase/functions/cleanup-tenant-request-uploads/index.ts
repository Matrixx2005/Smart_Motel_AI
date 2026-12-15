import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

// Invoke from a trusted scheduler with Authorization: Bearer <service_role>.
// Keep verify_jwt enabled. Never put this credential in Flutter or run_web.bat.
Deno.serve(async (req) => {
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey || req.headers.get("Authorization") !== `Bearer ${serviceKey}`) {
    return new Response("Unauthorized", { status: 401 });
  }
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey);
  try {
    // A 1-hour grace period exceeds upload validity; a batch cannot finalize
    // once expired, so deletion cannot race with a valid submission.
    const before = new Date(Date.now() - 3600000).toISOString();
    const batches = await db.from("tenant_request_upload_batches")
      .select("id, photo_paths").is("submitted_request_id", null).lt("expires_at", before).limit(100);
    if (batches.error) throw batches.error;
    let removed = 0;
    for (const batch of batches.data ?? []) {
      if (batch.photo_paths.length) {
        const result = await db.storage.from("tenant-request-photos").remove(batch.photo_paths);
        if (result.error) continue; // retain reservation to retry cleanup
      }
      const result = await db.from("tenant_request_upload_batches").delete().eq("id", batch.id).is("submitted_request_id", null);
      if (!result.error) removed++;
    }
    return Response.json({ removed });
  } catch (_) {
    return Response.json({ error: "Cleanup failed" }, { status: 500 });
  }
});
