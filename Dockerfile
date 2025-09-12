FROM python:3.12-slim

RUN apt-get update \
  && apt-get install -y --no-install-recommends man-db make \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/webapp
COPY requirements.txt .

RUN pip install --upgrade pip \
  && python --version \
  && pip install -r requirements.txt \
  && rm -rf ~/.cache/pip/*

COPY . .
EXPOSE 5000

CMD ["python", "runserver.py"]
