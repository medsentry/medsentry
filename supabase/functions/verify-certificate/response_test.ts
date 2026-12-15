import {
  buildPublicVerificationResponse,
  isVerificationToken,
} from "./response.ts";

function assert(condition: boolean, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEqual(
  actual: unknown,
  expected: unknown,
  message: string,
): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `${message}: expected ${JSON.stringify(expected)}, got ${
        JSON.stringify(actual)
      }`,
    );
  }
}

const now = new Date("2026-12-15T12:00:00.000Z");

const issuedRecord = {
  status: "issued",
  certificate_number: "CERT-2026-00000001",
  certificate_type: "Medical Certificate",
  clinic_name: "Madrid District Hospital",
  issue_date: "2026-12-15",
  issuer_name: "Dr Ada Admin",
  issuer_license: "LIC-123",
  pending_expires_at: "2026-12-16T12:00:00.000Z",
  patient_name: "Private Patient",
  hrn: "PRIVATE-HRN",
  findings: "Private clinical details",
};

Deno.test("accepts and rejects verification token formats", () => {
  assert(
    isVerificationToken("123e4567-e89b-42d3-a456-426614174000"),
    "canonical UUID should be accepted",
  );
  assert(
    !isVerificationToken("not-a-uuid"),
    "malformed token should be rejected",
  );
  assert(!isVerificationToken(null), "non-string token should be rejected");
});

Deno.test("maps unknown and expired records to not_found", () => {
  assertEqual(
    buildPublicVerificationResponse(null, now),
    { status: "not_found" },
    "unknown record should not be found",
  );
  assertEqual(
    buildPublicVerificationResponse(
      {
        ...issuedRecord,
        status: "pending",
        pending_expires_at: "2026-12-15T11:59:59.999Z",
      },
      now,
    ),
    { status: "not_found" },
    "expired pending record should not be found",
  );
  assertEqual(
    buildPublicVerificationResponse(
      { ...issuedRecord, status: "expired" },
      now,
    ),
    { status: "not_found" },
    "expired record should not be found",
  );
});

Deno.test("maps unexpired pending records to pending", () => {
  assertEqual(
    buildPublicVerificationResponse(
      {
        ...issuedRecord,
        status: "pending",
        pending_expires_at: "2026-12-15T12:00:00.001Z",
      },
      now,
    ),
    { status: "pending" },
    "pending record should not expose metadata",
  );
});

Deno.test("valid and revoked responses expose only the public allowlist", () => {
  const safeFields = {
    certificate_number: issuedRecord.certificate_number,
    certificate_type: issuedRecord.certificate_type,
    clinic_name: issuedRecord.clinic_name,
    issue_date: issuedRecord.issue_date,
    issuer_name: issuedRecord.issuer_name,
    issuer_license: issuedRecord.issuer_license,
  };
  for (const status of ["valid", "revoked"] as const) {
    const record = {
      ...issuedRecord,
      status: status === "valid" ? "issued" : "revoked",
    };
    const response = buildPublicVerificationResponse(record, now);
    assertEqual(
      response,
      { status, ...safeFields },
      `${status} response fields should be allowlisted`,
    );
    const serialized = JSON.stringify(response);
    assert(
      !serialized.includes("Private Patient"),
      `${status} response must omit patient name`,
    );
    assert(
      !serialized.includes("PRIVATE-HRN"),
      `${status} response must omit HRN`,
    );
    assert(
      !serialized.includes("Private clinical details"),
      `${status} response must omit findings`,
    );
  }
});
