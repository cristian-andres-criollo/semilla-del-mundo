# Imagen de servidor de la Semilla: sirve tanto para un MUNDO como para el NEXUS.
# No necesita exportar el juego: usa Godot sin ventana (headless) con el proyecto.
#
#   docker build -t semilla .
#   docker run --rm -p 7777:7777/udp semilla --server --mundo=inicio
#
# Para varios mundos y un Nexus compartido, usa docker-compose.yml.
FROM ubuntu:24.04

ARG GODOT_VERSION=4.7.2
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
 && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL -o /tmp/godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" \
 && unzip -q /tmp/godot.zip -d /tmp/godot \
 && mv /tmp/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot \
 && rm -rf /tmp/godot /tmp/godot.zip \
 && useradd --create-home semilla

WORKDIR /semilla
COPY --chown=semilla:semilla semilla/ /semilla/
USER semilla
# Importa el proyecto una vez al construir la imagen (arranques más rápidos).
RUN timeout 300 godot --headless --path /semilla --import || true

# Los datos del Nexus (personajes y mundos en línea) viven en /datos: monta un volumen ahí.
# Los certificados (cifrado DTLS y HTTPS) se pueden compartir montando /certificados.
ENV HOME=/home/semilla
RUN mkdir -p /home/semilla/datos /home/semilla/certificados
VOLUME ["/home/semilla/datos"]

EXPOSE 7777/udp 7800/tcp
ENTRYPOINT ["godot", "--headless", "--path", "/semilla", "--"]
CMD ["--server", "--mundo=inicio"]
