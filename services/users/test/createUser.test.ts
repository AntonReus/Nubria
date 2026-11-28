import assert from "node:assert/strict";
import test from "node:test";
import { CreateUser } from "../src/application/createUser.js";
import type { User } from "../src/domain/user.js";
import type { EventPublisher } from "../src/ports/eventPublisher.js";
import type { UserRepository } from "../src/ports/userRepository.js";

test("persists a normalized user and publishes its creation event", async () => {
  let saved: User | undefined;
  let published: User | undefined;
  const repository: UserRepository = {
    async create(user) { saved = user; },
    async isReady() { return true; },
  };
  const publisher: EventPublisher = {
    async publishUserCreated(user) { published = user; },
  };

  const user = await new CreateUser(repository, publisher).execute(" DEV@Example.com ", " Dev ");

  assert.equal(user.email, "dev@example.com");
  assert.equal(user.name, "Dev");
  assert.equal(saved, user);
  assert.equal(published, user);
});

test("does not persist or publish an invalid email", async () => {
  let called = false;
  const repository: UserRepository = {
    async create() { called = true; },
    async isReady() { return true; },
  };
  const publisher: EventPublisher = {
    async publishUserCreated() { called = true; },
  };

  await assert.rejects(
    () => new CreateUser(repository, publisher).execute("not-an-email", "Dev"),
    /valid email/,
  );
  assert.equal(called, false);
});
