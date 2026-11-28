import type { User } from "../domain/user.js";

export interface UserRepository {
  create(user: User): Promise<void>;
  isReady(): Promise<boolean>;
}
