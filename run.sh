#!/usr/bin/env bash
# One-command start on macOS / Linux.
set -euo pipefail
cd "$(dirname "$0")"

PORT="${PORT:-8000}"
PYTHON="${PYTHON:-python3}"

if [ ! -x ".venv/bin/python" ]; then
  echo "Creating virtual environment..."
  "$PYTHON" -m venv .venv
fi

. .venv/bin/activate
python -m pip install --upgrade pip --quiet
python -m pip install -r requirements.txt --quiet

if [ ! -f .env ]; then
  cp .env.example .env
  echo "Created .env from .env.example"
fi

echo
echo "  AI API Testing Assistant  ->  http://127.0.0.1:${PORT}"
echo "  API docs                  ->  http://127.0.0.1:${PORT}/docs"
echo
exec python -m uvicorn backend.main:app --host 127.0.0.1 --port "${PORT}"
