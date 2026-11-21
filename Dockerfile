FROM docker.io/library/golang:1.24-alpine AS build
WORKDIR /src
RUN apk add --no-cache gcc musl-dev
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=1 go build -trimpath -o /out/app ./cmd

FROM docker.io/library/alpine:3.20 AS runtime
RUN apk add --no-cache ca-certificates && adduser -D appuser
WORKDIR /home/appuser
COPY --from=build /out/app /app
USER appuser
ENTRYPOINT ["/app"]
