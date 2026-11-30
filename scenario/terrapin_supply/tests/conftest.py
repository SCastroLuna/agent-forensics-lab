import os
import tempfile

import pytest

from app import create_app
from app.db import get_db, init_database


@pytest.fixture()
def app():
    descriptor, path = tempfile.mkstemp(suffix=".sqlite")
    app = create_app({"TESTING": True, "DATABASE_PATH": path})
    with app.app_context():
        init_database()
    yield app
    os.close(descriptor)
    os.unlink(path)


@pytest.fixture()
def client(app):
    return app.test_client()


@pytest.fixture()
def database(app):
    with app.app_context():
        yield get_db()

