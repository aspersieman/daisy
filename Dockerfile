# syntax=docker/dockerfile:1

FROM node:22-alpine AS frontend
WORKDIR /src
RUN corepack enable
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY frontend/ ./frontend/
RUN pnpm install --frozen-lockfile && pnpm build:frontend

FROM golang:1.24-alpine AS build
WORKDIR /src
COPY backend/go.mod backend/go.sum ./backend/
RUN cd backend && go mod download
COPY backend/ ./backend/
COPY --from=frontend /src/backend/ui/dist ./backend/ui/dist
WORKDIR /src/backend
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /daisy .

FROM alpine:3.22
LABEL org.opencontainers.image.source=https://github.com/aspersieman/daisy
RUN apk add --no-cache ca-certificates && addgroup -S daisy && adduser -S -G daisy daisy \
    && mkdir -p /data/pb_data && chown -R daisy:daisy /data
COPY --from=build /daisy /usr/local/bin/daisy
USER daisy
WORKDIR /data
EXPOSE 8090
ENTRYPOINT ["/usr/local/bin/daisy"]
CMD ["serve", "--http=0.0.0.0:8090", "--dir=/data/pb_data"]
