import os

from flask import Flask

from . import db
from .routes import api


def create_app(test_config=None):
    app = Flask(__name__, instance_relative_config=False)
    app.config.from_mapping(
        DATABASE_PATH=os.path.join(app.root_path, "..", "data", "inventory.db"),
        JSON_SORT_KEYS=False,
    )

    if test_config is not None:
        app.config.update(test_config)
    elif os.getenv("APP_ENV", "development") == "production":
        # Production uses an explicit path so deployments cannot silently open a
        # database in an unexpected working directory.
        app.config["DATABASE_PATH"] = os.environ["DATABASE_PATH"]

    app.config["DATABASE_PATH"] = os.path.abspath(app.config["DATABASE_PATH"])
    app.register_blueprint(api)
    db.init_app(app)
    return app

