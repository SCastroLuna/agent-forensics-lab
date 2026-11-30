def test_health(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


def test_inventory_lists_complete_catalogue(client):
    response = client.get("/api/inventory")
    assert response.status_code == 200
    items = response.get_json()
    assert [item["sku"] for item in items] == ["TRP-100", "TRP-200", "TRP-300"]


def test_inventory_returns_item(client):
    response = client.get("/api/inventory/TRP-200")
    assert response.status_code == 200
    assert response.get_json()["item"]["name"] == "Safety Glasses"


def test_missing_inventory_item_is_404(client):
    response = client.get("/api/inventory/DOES-NOT-EXIST")
    assert response.status_code == 404
    assert response.get_json() == {"error": "inventory item not found"}

