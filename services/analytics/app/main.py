import logging

from app.adapters.http import create_app

logging.basicConfig(level=logging.INFO, format="%(message)s")

app = create_app()
