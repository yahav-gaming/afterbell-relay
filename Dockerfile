# The meeting point of Afterbell's multiplayer mode: a small program that passes messages
# between the players' computers. It holds no game and keeps nothing.
FROM debian:bookworm-slim
ARG GODOT=4.7.2
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates wget unzip libfontconfig1 \
 && wget -q https://github.com/godotengine/godot/releases/download/${GODOT}-stable/Godot_v${GODOT}-stable_linux.x86_64.zip -O /tmp/godot.zip \
 && unzip -q /tmp/godot.zip -d /opt \
 && mv /opt/Godot_v${GODOT}-stable_linux.x86_64 /usr/local/bin/godot \
 && rm /tmp/godot.zip \
 && apt-get purge -y wget unzip && rm -rf /var/lib/apt/lists/*
WORKDIR /relay
COPY relay_main.gd mp_relay_server.gd ./
ENV PORT=10000
ENV HOME=/tmp
EXPOSE 10000
USER nobody
CMD ["godot", "--headless", "--script", "relay_main.gd"]
