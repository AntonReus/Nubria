import { PubSub } from "@google-cloud/pubsub";
import type { User } from "../domain/user.js";
import type { EventPublisher } from "../ports/eventPublisher.js";

export class PubSubEventPublisher implements EventPublisher {
  private readonly client: PubSub;
  private readonly topic: string;

  constructor() {
    this.client = new PubSub({
      projectId: requiredEnv("PUBSUB_PROJECT_ID"),
      ...(process.env.PUBSUB_EMULATOR_HOST
        ? { apiEndpoint: process.env.PUBSUB_EMULATOR_HOST }
        : {}),
    });
    this.topic = process.env.PUBSUB_TOPIC ?? "user-events";
  }

  async publishUserCreated(user: User): Promise<void> {
    await this.client.topic(this.topic).publishMessage({
      data: Buffer.from(JSON.stringify({
        eventId: user.id,
        eventType: "user.created",
        occurredAt: user.createdAt.toISOString(),
        data: { id: user.id, email: user.email, name: user.name },
      })),
    });
  }
}

function requiredEnv(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}
