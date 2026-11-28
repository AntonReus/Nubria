from typing import Protocol

from app.domain.events import UserCreatedEvent


class EventProcessor(Protocol):
    def execute(self, event: UserCreatedEvent) -> None: ...
