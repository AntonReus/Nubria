import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { CreateUser } from "../application/createUser.js";
import type { UserRepository } from "../ports/userRepository.js";

const maxBodyBytes = 16 * 1024;

export function startHttpServer(
  createUser: CreateUser,
  users: UserRepository,
  port: number,
) {
  return createServer(async (request, response) => {
    try {
      if (request.method === "GET" && request.url === "/health") {
        return send(response, 200, { status: "ok" });
      }
      if (request.method === "GET" && request.url === "/ready") {
        return send(response, await users.isReady() ? 200 : 503, { status: "ready" });
      }
      if (request.method === "POST" && request.url === "/users") {
        const body = await readJson(request);
        if (typeof body.email !== "string" || typeof body.name !== "string") {
          return send(response, 400, { error: "email and name are required strings" });
        }
        const user = await createUser.execute(body.email, body.name);
        return send(response, 201, user);
      }
      return send(response, 404, { error: "not found" });
    } catch (error) {
      if (error instanceof SyntaxError || error instanceof RangeError) {
        return send(response, 400, { error: error.message });
      }
      if (error instanceof Error &&
          (error.message.startsWith("A valid email") || error.message.startsWith("Name must"))) {
        return send(response, 400, { error: error.message });
      }
      if (isDuplicateKey(error)) {
        return send(response, 409, { error: "email already exists" });
      }
      console.error(JSON.stringify({ level: "error", message: "Request failed", error }));
      return send(response, 500, { error: "internal server error" });
    }
  }).listen(port, "0.0.0.0");
}

async function readJson(request: IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let bytes = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    bytes += buffer.length;
    if (bytes > maxBodyBytes) {
      throw new RangeError("request body too large");
    }
    chunks.push(buffer);
  }
  const parsed: unknown = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new SyntaxError("request body must be a JSON object");
  }
  return parsed as Record<string, unknown>;
}

function isDuplicateKey(error: unknown): boolean {
  return typeof error === "object" && error !== null && "code" in error &&
    error.code === "ER_DUP_ENTRY";
}

function send(response: ServerResponse, status: number, body: unknown): void {
  response.writeHead(status, { "content-type": "application/json; charset=utf-8" });
  response.end(JSON.stringify(body));
}
