# syntax=docker/dockerfile:1
FROM golang:1.23-alpine AS build

WORKDIR /src

# hadolint ignore=DL3018
RUN apk add --no-cache ca-certificates

COPY go.mod go.sum ./
RUN go mod download

COPY . .

RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build -ldflags="-w -s" -o /bin/api-server ./cmd/server

FROM gcr.io/distroless/static-debian12:nonroot

WORKDIR /app

COPY --from=build --chown=65532:65532 /bin/api-server /app/api-server

USER 65532:65532

EXPOSE 8080

ENTRYPOINT ["/app/api-server"]
CMD ["--config=/etc/app/config.yaml"]
