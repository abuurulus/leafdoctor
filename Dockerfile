# Leaf Doctor server for Render's free plan. The Android project (leaf_doctor/) is not part of the image.
FROM python:3.12-slim
WORKDIR /srv
COPY server/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY server/app app
COPY server/knowledge knowledge
COPY server/model model
COPY server/web web
# the disk is wiped on every restart: cases are a demo, not a record. One thread: the free plan has a tenth of a processor
ENV MODEL_DIR=/srv/model WEB_DIR=/srv/web DATA_DIR=/tmp/leafdoctor PORT=10000 MODEL_THREADS=1 OPENCV_FOR_THREADS_NUM=1
EXPOSE 10000
# one worker: the rate limiter and the SQLite lock live in the process, and the free plan has 512 MB
CMD ["sh", "-c", "uvicorn app.main:app --host 0.0.0.0 --port ${PORT} --workers 1 --forwarded-allow-ips='*'"]
