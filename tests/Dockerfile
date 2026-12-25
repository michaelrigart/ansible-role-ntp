ARG IMAGE
FROM $IMAGE

COPY requirements.txt /tmp/requirements.txt

RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    apparmor python3-apt python3-venv sudo systemd-sysv systemd-timesyncd \
  && python3 -m venv /venv \
  && /venv/bin/pip install --no-cache-dir -c /tmp/requirements.txt ansible-core

ENV PATH=/venv/bin:$PATH

CMD ["/sbin/init"]
