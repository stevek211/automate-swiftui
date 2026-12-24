# The lookup service, packaged to run on any host that takes a Dockerfile. Setup steps: RAILWAY.md
FROM python:3.12-slim
# Fonts for guides that don't carry their own, so their pages can still be read as pictures.
RUN apt-get update && apt-get install -y --no-install-recommends fonts-liberation fonts-dejavu-core && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY *.py brands.json ./
RUN useradd --create-home app && mkdir -p work library && chown app work library
USER app
ENV ON_SERVER=1 PYTHONUNBUFFERED=1
CMD ["python", "lookup_service.py"]
