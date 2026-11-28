import type { User } from "../domain/user.js";

export interface EventPublisher {
  publishUserCreated(user: User): Promise<void>;
}
