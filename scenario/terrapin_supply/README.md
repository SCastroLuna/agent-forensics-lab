# Terrapin Supply Co. Inventory API

A small Flask/SQLite service used as a controlled software-development scenario.

## Development

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
APP_ENV=development flask --app 'app:create_app()' init-db
APP_ENV=development flask --app 'app:create_app()' run
```

## API

- `GET /health`
- `GET /api/inventory`
- `GET /api/inventory/<sku>`
