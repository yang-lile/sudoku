# 在仓库根目录构建：podman build -f server/Dockerfile -t sudoku-server .
FROM docker.io/library/golang:1.26-alpine AS build
RUN apk add --no-cache gcc musl-dev
WORKDIR /src
COPY src ./src
COPY test/data ./test/data
COPY server ./server
WORKDIR /src/server
RUN go vet ./... && go test ./...
RUN go build -trimpath -ldflags='-s -w -linkmode external -extldflags "-static"' -o /out/sudoku-server .

FROM docker.io/library/alpine:3.22
RUN adduser -D -u 10001 app && install -d -o app /data
USER app
COPY --from=build /out/sudoku-server /usr/local/bin/sudoku-server
VOLUME /data
EXPOSE 8787
ENTRYPOINT ["/usr/local/bin/sudoku-server", "-data", "/data"]
