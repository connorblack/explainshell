FROM python:3.12-slim

RUN apt-get update \
  && apt-get install -y --no-install-recommends man-db make locales \
  && sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen \
  && locale-gen \
  && update-locale LANG=en_US.UTF-8 \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

ENV LANG=en_US.UTF-8 \
  LC_ALL=en_US.UTF-8 \
  LANGUAGE=en_US:en

WORKDIR /opt/webapp
COPY requirements.txt .

RUN pip install --upgrade pip \
  && python --version \
  && pip install -r requirements.txt \
  && rm -rf ~/.cache/pip/*

COPY . .
EXPOSE 5000

CMD ["python", "runserver.py"]
