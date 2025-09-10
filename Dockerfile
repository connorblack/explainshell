FROM python:3.12

RUN sed -i -e 's|deb.debian.org|archive.debian.org|g' -e 's|security.debian.org|archive.debian.org|g' /etc/apt/sources.list \
  && sed -i '/^deb .* buster-updates/d' /etc/apt/sources.list \
  && apt-get -o Acquire::Check-Valid-Until=false update \
  && apt-get install -y --no-install-recommends man-db \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/webapp
COPY . .

RUN pip3 install --no-cache-dir --no-warn-script-location --upgrade pip setuptools wheel virtualenv \
  && pip3 install --no-cache-dir --no-warn-script-location -r requirements.txt

EXPOSE 5000

CMD ["python3", "runserver.py"]
