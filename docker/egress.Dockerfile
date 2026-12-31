# The egress proxy's image. Its program is built first: see the README.
FROM debian:13-slim
ARG PROGRAM
COPY ${PROGRAM} /usr/local/bin/egress
USER 65534:65534
ENTRYPOINT ["/usr/local/bin/egress"]
