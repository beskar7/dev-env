# Dev-only boot service, built and loaded into kind by scripts/boot.sh.
# golang:1.27.4
FROM golang:1.27.4@sha256:205c7636d74e0ffbe3d007162df7d74f859f5a8c8322dfb9f907977686c126cf AS builder
WORKDIR /workspace

COPY go.mod go.sum ./
RUN go mod download

COPY *.go ./
COPY server/ ./server/
RUN CGO_ENABLED=0 go build -trimpath -o boot-service .

# gcr.io/distroless/static:nonroot
FROM gcr.io/distroless/static:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5
COPY --from=builder /workspace/boot-service /boot-service
USER 65532:65532

ENTRYPOINT ["/boot-service"]
