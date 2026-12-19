# One image per OpenTelemetry Python release. Everything that isn't OpenTelemetry is the same in all of them.
FROM python:3.13-slim
ARG SDK
ARG CONTRIB
RUN pip install --no-cache-dir --disable-pip-version-check --root-user-action=ignore \
    requests==2.34.2 httpx==0.29.0 urllib3==2.8.1 aiohttp==3.14.5 boto3==1.45.5 \
    flask==3.1.3 gunicorn==27.0.1 fastapi==0.168.3 uvicorn==0.58.0 \
    opentelemetry-api==$SDK opentelemetry-sdk==$SDK opentelemetry-exporter-otlp-proto-http==$SDK \
    opentelemetry-distro==$CONTRIB opentelemetry-util-http==$CONTRIB \
    opentelemetry-instrumentation-requests==$CONTRIB opentelemetry-instrumentation-httpx==$CONTRIB \
    opentelemetry-instrumentation-urllib==$CONTRIB opentelemetry-instrumentation-urllib3==$CONTRIB \
    opentelemetry-instrumentation-aiohttp-client==$CONTRIB opentelemetry-instrumentation-flask==$CONTRIB \
    opentelemetry-instrumentation-wsgi==$CONTRIB opentelemetry-instrumentation-asgi==$CONTRIB \
    opentelemetry-instrumentation-fastapi==$CONTRIB
COPY client.py wsgi_app.py asgi_app.py drive.sh /app/
WORKDIR /app
