# The Commit to Cloud app in a container: the web page (frontend/) and the API (lambda/api/).
# Build from the repository root, so the image can include both folders:
#   docker build -f container-app/Dockerfile -t commit-to-cloud .
FROM public.ecr.aws/docker/library/node:24-alpine
WORKDIR /app

# The AWS SDK. Lambda includes it, a container has to install it.
COPY container-app/package.json container-app/package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY container-app/server.mjs ./
COPY lambda/api/ ./api/
COPY frontend/ ./frontend/

ARG APP_VERSION=local
ENV APP_VERSION=$APP_VERSION PORT=8080 NODE_ENV=production
# The "node" user (UID 1000). A numeric ID lets Kubernetes check runAsNonRoot.
USER 1000:1000
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8080/health || exit 1
CMD ["node", "server.mjs"]
