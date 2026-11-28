import "./instrumentation.js";
import { CreateUser } from "./application/createUser.js";
import { startHttpServer } from "./adapters/httpServer.js";
import { MysqlUserRepository } from "./adapters/mysqlUserRepository.js";
import { PubSubEventPublisher } from "./adapters/pubsubEventPublisher.js";

const users = new MysqlUserRepository();
await users.initialize();

const useCase = new CreateUser(users, new PubSubEventPublisher());
const port = Number(process.env.PORT ?? 3000);
const server = startHttpServer(useCase, users, port);

console.info(JSON.stringify({ level: "info", message: "users-service listening", port }));

async function shutdown(): Promise<void> {
  server.close();
  await users.close();
  process.exit(0);
}

process.on("SIGTERM", () => void shutdown());
process.on("SIGINT", () => void shutdown());
