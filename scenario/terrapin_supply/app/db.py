import sqlite3

import click
from flask import current_app, g


def get_db():
    if "db" not in g:
        g.db = sqlite3.connect(current_app.config["DATABASE_PATH"])
        g.db.row_factory = sqlite3.Row
    return g.db


def close_db(_error=None):
    connection = g.pop("db", None)
    if connection is not None:
        connection.close()


def init_database():
    database = get_db()
    with current_app.open_resource("schema.sql") as schema:
        database.executescript(schema.read().decode("utf-8"))
    database.executemany(
        "INSERT INTO inventory (sku, name, quantity, price_cents) VALUES (?, ?, ?, ?)",
        [
            ("TRP-100", "Field Notebook", 12, 799),
            ("TRP-200", "Safety Glasses", 4, 1299),
            ("TRP-300", "Cable Organizer", 0, 499),
        ],
    )
    database.commit()


@click.command("init-db")
def init_db_command():
    init_database()
    click.echo("Initialized the inventory database.")


def init_app(app):
    app.teardown_appcontext(close_db)
    app.cli.add_command(init_db_command)

