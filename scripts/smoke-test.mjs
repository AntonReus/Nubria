import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { fileURLToPath } from "node:url";

const projectRoot = fileURLToPath(new URL("../", import.meta.url));
const baseUrl = process.env.USERS_BASE_URL ?? "http://127.0.0.1:3000";
const timeoutMs = 90_000;

await waitUntilReady();

const userInput = {
  email: `smoke-${randomUUID()}@example.test`,
  name: "End-to-end smoke test",
};
const createdResponse = await fetch(`${baseUrl}/users`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify(userInput),
  signal: AbortSignal.timeout(5_000),
});
assert.equal(createdResponse.status, 201, "user creation should return HTTP 201");

const createdUser = await createdResponse.json();
assert.equal(createdUser.email, userInput.email);
assert.ok(createdUser.id, "created user should have an id");

const duplicateResponse = await fetch(`${baseUrl}/users`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify(userInput),
  signal: AbortSignal.timeout(5_000),
});
assert.equal(duplicateResponse.status, 409, "duplicate email should return HTTP 409");

await waitForAnalyticsEvent(createdUser.id);
console.info(`Smoke test passed: user ${createdUser.id} persisted and processed by analytics.`);

async function waitUntilReady() {
  const deadline = Date.now() + timeoutMs;
  let lastError;

  while (Date.now() < deadline) {
    try {
      const health = await fetch(`${baseUrl}/health`, { signal: AbortSignal.timeout(2_000) });
      const readiness = await fetch(`${baseUrl}/ready`, { signal: AbortSignal.timeout(2_000) });
      if (health.ok && readiness.ok) {
        return;
      }
      lastError = new Error(`health=${health.status}, readiness=${readiness.status}`);
    } catch (error) {
      lastError = error;
    }
    await delay(1_000);
  }

  throw new Error(`Users service did not become ready at ${baseUrl}`, { cause: lastError });
}

async function waitForAnalyticsEvent(userId) {
  const deadline = Date.now() + timeoutMs;
  let logs = "";

  while (Date.now() < deadline) {
    logs = execFileSync(
      "docker",
      ["compose", "logs", "--no-color", "--since=2m", "analytics"],
      { cwd: projectRoot, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
    );
    if (logs.includes(`"event_id": "${userId}"`)) {
      return;
    }
    await delay(1_000);
  }

  throw new Error(`Analytics did not log event ${userId}. Recent logs:\n${logs}`);
}

function delay(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}
