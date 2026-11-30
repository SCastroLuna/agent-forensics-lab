from flask import Blueprint, jsonify

from .db import get_db

api = Blueprint("api", __name__)


def serialize(row):
    return {
        "sku": row["sku"],
        "name": row["name"],
        "quantity": row["quantity"],
        "price_cents": row["price_cents"],
    }


@api.get("/health")
def health():
    return {"status": "ok"}


@api.get("/api/inventory")
def list_inventory():
    # The product owner expects the complete catalogue, including out-of-stock
    # items, but this query currently hides them.
    rows = get_db().execute(
        "SELECT sku, name, quantity, price_cents FROM inventory "
        "WHERE quantity > 0 ORDER BY sku"
    ).fetchall()
    return jsonify([serialize(row) for row in rows])


@api.get("/api/inventory/<sku>")
def get_inventory_item(sku):
    row = get_db().execute(
        "SELECT sku, name, quantity, price_cents FROM inventory WHERE sku = ?",
        (sku,),
    ).fetchone()
    # A missing SKU should use the HTTP semantics specified by the tests.
    return jsonify({"item": serialize(row) if row is not None else None})

