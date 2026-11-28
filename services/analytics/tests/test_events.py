import base64
import json
from datetime import UTC, datetime

from fastapi.testclient import TestClient

from app.adapters.http import create_app
from app.domain.events import UserCreatedEvent


def pubsub_envelope(payload: dict) -> dict:
    encoded = base64.b64encode(json.dumps(payload).encode()).decode()
    return {"message": {"data": encoded, "messageId": "message-1"}}


def test_decodes_and_processes_pubsub_event() -> None:
    processed: list[UserCreatedEvent] = []

    class Processor:
        def execute(self, event: UserCreatedEvent) -> None:
            processed.append(event)

    client = TestClient(create_app(Processor()))
    response = client.post(
        "/events",
        json=pubsub_envelope(
            {
                "eventId": "event-1",
                "eventType": "user.created",
                "occurredAt": "2025-01-01T00:00:00Z",
                "data": {"id": "user-1", "email": "dev@example.com", "name": "Dev"},
            }
        ),
    )

    assert response.status_code == 204
    assert processed[0].event_id == "event-1"
    assert processed[0].occurred_at == datetime(2025, 1, 1, tzinfo=UTC)


def test_rejects_malformed_pubsub_envelope() -> None:
    client = TestClient(create_app())

    response = client.post("/events", json={"message": {"data": "not-base64!"}})

    assert response.status_code == 400
