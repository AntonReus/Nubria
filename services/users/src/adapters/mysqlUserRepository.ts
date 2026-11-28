import mysql, { type Pool } from "mysql2/promise";
import type { User } from "../domain/user.js";
import type { UserRepository } from "../ports/userRepository.js";

export class MysqlUserRepository implements UserRepository {
  private readonly pool: Pool;

  constructor() {
    const socketPath = process.env.DB_SOCKET_PATH;
    this.pool = mysql.createPool({
      ...(socketPath
        ? { socketPath }
        : {
            host: process.env.DB_HOST ?? "127.0.0.1",
            port: Number(process.env.DB_PORT ?? 3306),
          }),
      database: requiredEnv("DB_NAME"),
      user: requiredEnv("DB_USER"),
      password: requiredEnv("DB_PASSWORD"),
      waitForConnections: true,
      connectionLimit: 10,
    });
  }

  async initialize(): Promise<void> {
    await this.pool.execute(`
      CREATE TABLE IF NOT EXISTS users (
        id CHAR(36) PRIMARY KEY,
        email VARCHAR(320) NOT NULL UNIQUE,
        name VARCHAR(200) NOT NULL,
        created_at TIMESTAMP(3) NOT NULL
      )
    `);
  }

  async create(user: User): Promise<void> {
    await this.pool.execute(
      "INSERT INTO users (id, email, name, created_at) VALUES (?, ?, ?, ?)",
      [user.id, user.email, user.name, user.createdAt],
    );
  }

  async isReady(): Promise<boolean> {
    try {
      await this.pool.query("SELECT 1");
      return true;
    } catch (error) {
      console.error(JSON.stringify({ level: "error", message: "Database readiness check failed", error }));
      return false;
    }
  }

  async close(): Promise<void> {
    await this.pool.end();
  }
}

function requiredEnv(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}
