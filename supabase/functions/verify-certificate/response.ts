export type CertificateVerificationRecord = {
  status: string;
  pending_expires_at: string;
  certificate_number: string;
  certificate_type: string;
  clinic_name: string;
  issue_date: string;
  issuer_name: string;
  issuer_license: string;
};

export type PublicVerificationResponse =
  | { status: "not_found" }
  | { status: "pending" }
  | {
    status: "valid" | "revoked";
    certificate_number: string;
    certificate_type: string;
    clinic_name: string;
    issue_date: string;
    issuer_name: string;
    issuer_license: string;
  };

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isVerificationToken(token: unknown): token is string {
  return typeof token === "string" && uuidPattern.test(token);
}

export function buildPublicVerificationResponse(
  record: CertificateVerificationRecord | null,
  now: Date = new Date(),
): PublicVerificationResponse {
  if (!record) return { status: "not_found" };

  if (record.status === "pending") {
    const expiresAt = Date.parse(record.pending_expires_at);
    return Number.isFinite(expiresAt) && expiresAt > now.getTime()
      ? { status: "pending" }
      : { status: "not_found" };
  }

  if (record.status !== "issued" && record.status !== "revoked") {
    return { status: "not_found" };
  }

  return {
    status: record.status === "issued" ? "valid" : "revoked",
    certificate_number: record.certificate_number,
    certificate_type: record.certificate_type,
    clinic_name: record.clinic_name,
    issue_date: record.issue_date,
    issuer_name: record.issuer_name,
    issuer_license: record.issuer_license,
  };
}
