FROM debian:13

RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    python3-apt python3-venv sudo systemd-sysv systemd-timesyncd \
  && python3 -m venv /venv \
  && /venv/bin/pip install --no-cache-dir ansible-core==2.21.3

ENV PATH=/venv/bin:$PATH

CMD ["/sbin/init"]
