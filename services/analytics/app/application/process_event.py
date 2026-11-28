import json
import logging

from app.domain.events import UserCreatedEvent

logger = logging.getLogger(__name__)


class ProcessEvent:
    def execute(self, event: UserCreatedEvent) -> None:
        logger.info(
            json.dumps(
                {
                    "message": "user creation event processed",
                    "event_id": event.event_id,
                    "user_id": event.user_id,
                    "event_type": "user.created",
                }
            )
        )
