import base64
import binascii
import json
from typing import Any

from fastapi import FastAPI, HTTPException, Request, Response

from app.application.process_event import ProcessEvent
from app.domain.events import UserCreatedEvent
from app.ports.event_processor import EventProcessor


def create_app(process_event: EventProcessor | None = None) -> FastAPI:
    app = FastAPI(title="analytics-service", docs_url=None, redoc_url=None)
    processor = process_event or ProcessEvent()

    @app.get("/health")
    async def health() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/ready")
    async def ready() -> dict[str, str]:
        return {"status": "ready"}

    @app.post("/events", status_code=204)
    async def receive_event(request: Request) -> Response:
        try:
            envelope: Any = await request.json()
            payload = decode_pubsub_payload(envelope)
            event = UserCreatedEvent.from_dict(payload)
        except (ValueError, KeyError, TypeError, json.JSONDecodeError, binascii.Error) as error:
            raise HTTPException(status_code=400, detail="invalid Pub/Sub event") from error

        processor.execute(event)
        return Response(status_code=204)

    return app


def decode_pubsub_payload(envelope: Any) -> dict[str, Any]:
    if not isinstance(envelope, dict) or not isinstance(envelope.get("message"), dict):
        raise ValueError("invalid Pub/Sub push envelope")
    encoded = envelope["message"].get("data")
    if not isinstance(encoded, str):
        raise ValueError("Pub/Sub message data is required")
    decoded = base64.b64decode(encoded, validate=True)
    payload = json.loads(decoded)
    if not isinstance(payload, dict):
        raise ValueError("event payload must be an object")
    return payload
