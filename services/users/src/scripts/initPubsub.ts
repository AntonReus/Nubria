import { PubSub } from "@google-cloud/pubsub";

const pubsub = new PubSub({
  projectId: requiredEnv("PUBSUB_PROJECT_ID"),
});
const topicName = process.env.PUBSUB_TOPIC ?? "user-events";
const subscriptionName = process.env.PUBSUB_SUBSCRIPTION ?? "analytics-events";
const pushEndpoint = process.env.ANALYTICS_PUSH_ENDPOINT ?? "http://analytics:8000/events";

try {
  const topic = pubsub.topic(topicName);
  try {
    await topic.create();
  } catch (error) {
    if (!isAlreadyExists(error)) {
      throw error;
    }
  }

  try {
    await topic.createSubscription(subscriptionName, { pushEndpoint });
  } catch (error) {
    if (!isAlreadyExists(error)) {
      throw error;
    }
  }
} finally {
  await pubsub.close();
}

function isAlreadyExists(error: unknown): boolean {
  return typeof error === "object" && error !== null && "code" in error &&
    error.code === 6;
}

function requiredEnv(name: string): string {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}
