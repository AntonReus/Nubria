import { createUser } from "../domain/user.js";
import type { EventPublisher } from "../ports/eventPublisher.js";
import type { UserRepository } from "../ports/userRepository.js";

export class CreateUser {
  constructor(
    private readonly users: UserRepository,
    private readonly events: EventPublisher,
  ) {}

  async execute(email: string, name: string) {
    const user = createUser(email, name);
    await this.users.create(user);
    await this.events.publishUserCreated(user);
    return user;
  }
}
