# One Dockerfile builds every service:  docker build --build-arg SERVICE=user-service .
# (docker-compose.yml does this for you.) No npm install is needed - zero dependencies.
FROM node:22-alpine

ARG SERVICE
ENV NODE_ENV=production \
    SERVICE=${SERVICE} \
    BIND_HOST=0.0.0.0 \
    DATA_DIR=/data \
    FRONTEND_DIR=/app/frontend

WORKDIR /app
COPY common ./common
COPY services/${SERVICE} ./services/${SERVICE}
# only the gateway serves the storefront, but the folder is tiny so we copy it everywhere
COPY frontend ./frontend

RUN mkdir -p /data && chown -R node:node /data /app
USER node
VOLUME ["/data"]

CMD ["sh", "-c", "node services/${SERVICE}/src/server.js"]
