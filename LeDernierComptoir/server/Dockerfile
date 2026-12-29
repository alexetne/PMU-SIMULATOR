FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3-minimal libstdc++6 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 10001 --create-home --shell /usr/sbin/nologin comptoir \
    && install -d -o comptoir -g comptoir /data/saves

WORKDIR /opt/le-dernier-comptoir
COPY --chmod=755 LeDernierComptoirServer.x86_64 run_dedicated_server.sh ./
COPY --chmod=644 server_config.json ./

USER comptoir
ENV SAVE_DIR=/data/saves
VOLUME ["/data/saves"]
EXPOSE 7777/udp
ENTRYPOINT ["./run_dedicated_server.sh"]
