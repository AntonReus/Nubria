from dataclasses import dataclass
from datetime import datetime
from typing import Any


@dataclass(frozen=True)
class UserCreatedEvent:
    event_id: str
    occurred_at: datetime
    user_id: str
    email: str
    name: str

    @classmethod
    def from_dict(cls, payload: dict[str, Any]) -> "UserCreatedEvent":
        if payload.get("eventType") != "user.created":
            raise ValueError("unsupported eventType")
        data = payload.get("data")
        if not isinstance(data, dict):
            raise ValueError("event data must be an object")

        event_id = payload.get("eventId")
        user_id, email, name = (data.get(key) for key in ("id", "email", "name"))
        if not all(isinstance(value, str) and value for value in (event_id, user_id, email, name)):
            raise ValueError("eventId and user id, email, and name are required")

        occurred_at_value = payload.get("occurredAt")
        if not isinstance(occurred_at_value, str):
            raise ValueError("occurredAt must be an ISO 8601 timestamp")
        occurred_at = datetime.fromisoformat(occurred_at_value.replace("Z", "+00:00"))
        return cls(event_id, occurred_at, user_id, email, name)
