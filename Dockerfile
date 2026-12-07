# Imagen de servidor de la Semilla, SIN Godot: los servidores escritos en Rust
# (servidor/). Sirve tanto para un MUNDO (semilla-cardinal) como para el NEXUS
# (semilla-nexus) o un RELEVO de códigos cortos (semilla-relevo), y trae los mundos del proyecto.
#
#   docker build -t semilla .
#   docker run --rm -p 7777:7777 semilla semilla-cardinal --mundo=mundos/inicio.seed
#
# Para varios mundos y un Nexus compartido, usa docker-compose.yml.
# (La imagen con Godot, el motor de referencia, está en Dockerfile.godot.)

FROM rust:1-slim-bookworm AS compilar
WORKDIR /fuente
COPY servidor/ ./
RUN cargo build --release --locked && strip target/release/semilla-cardinal target/release/semilla-nexus target/release/semilla-relevo

FROM debian:bookworm-slim
RUN useradd --create-home semilla
COPY --from=compilar /fuente/target/release/semilla-cardinal /fuente/target/release/semilla-nexus /fuente/target/release/semilla-relevo /usr/local/bin/
COPY --chown=semilla:semilla semilla/mundos/ /semilla/mundos/
WORKDIR /semilla
USER semilla
ENV HOME=/home/semilla
# Los datos del Nexus (personajes y mundos en línea) viven en /home/semilla/datos:
# monta un volumen ahí. Los certificados se pueden compartir en /home/semilla/certificados.
RUN mkdir -p /home/semilla/datos /home/semilla/certificados
VOLUME ["/home/semilla/datos"]
EXPOSE 7777/tcp 7790/tcp 7800/tcp
CMD ["semilla-cardinal", "--mundo=mundos/inicio.seed"]
