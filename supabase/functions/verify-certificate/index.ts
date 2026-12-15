// Supabase Edge Functions in this repository use esm.sh imports.
// deno-lint-ignore no-import-prefix
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  buildPublicVerificationResponse,
  type CertificateVerificationRecord,
  isVerificationToken,
} from "./response.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function getClinicName(relation: unknown): string | null {
  const clinic = Array.isArray(relation) ? relation[0] : relation;
  if (typeof clinic !== "object" || clinic === null || !("name" in clinic)) {
    return null;
  }
  return typeof clinic.name === "string" && clinic.name.length > 0
    ? clinic.name
    : null;
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid request body" }, 400);
  }

  const token = typeof body === "object" && body !== null && "token" in body
    ? body.token
    : undefined;
  if (!isVerificationToken(token)) {
    return jsonResponse({ error: "Invalid verification token" }, 400);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) {
    console.error(
      "Certificate verification service configuration is incomplete",
    );
    return jsonResponse({ error: "Verification service unavailable" }, 500);
  }

  const serviceClient = createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  try {
    const { data, error } = await serviceClient
      .from("certificate_verifications")
      .select(
        "status, pending_expires_at, certificate_number, certificate_type, issue_date, issuer_name, issuer_license, clinic:clinics(name)",
      )
      .eq("verification_token", token)
      .maybeSingle();

    if (error) {
      console.error("Certificate verification lookup failed:", error.message);
      return jsonResponse({ error: "Unable to verify certificate" }, 500);
    }

    if (!data) return jsonResponse(buildPublicVerificationResponse(null));

    const clinicName = getClinicName(data.clinic);
    if (!clinicName) {
      console.error(
        "Certificate verification record is missing its clinic name",
      );
      return jsonResponse({ error: "Unable to verify certificate" }, 500);
    }

    const record: CertificateVerificationRecord = {
      status: data.status,
      pending_expires_at: data.pending_expires_at,
      certificate_number: data.certificate_number,
      certificate_type: data.certificate_type,
      clinic_name: clinicName,
      issue_date: data.issue_date,
      issuer_name: data.issuer_name,
      issuer_license: data.issuer_license,
    };

    return jsonResponse(buildPublicVerificationResponse(record));
  } catch (error) {
    console.error("Certificate verification lookup failed:", error);
    return jsonResponse({ error: "Unable to verify certificate" }, 500);
  }
});
