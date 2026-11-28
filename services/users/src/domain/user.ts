import { randomUUID } from "node:crypto";

export interface User {
  id: string;
  email: string;
  name: string;
  createdAt: Date;
}

export function createUser(email: string, name: string): User {
  const normalizedEmail = email.trim().toLowerCase();
  const normalizedName = name.trim();

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) {
    throw new Error("A valid email is required");
  }
  if (normalizedName.length === 0 || normalizedName.length > 200) {
    throw new Error("Name must contain between 1 and 200 characters");
  }

  return {
    id: randomUUID(),
    email: normalizedEmail,
    name: normalizedName,
    createdAt: new Date(),
  };
}
