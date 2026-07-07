FROM docker.io/node:20-alpine

WORKDIR /app

RUN npm install -g @modelcontextprotocol/server-memory mcp-proxy

RUN mkdir -p /root/.local/share/modelcontextprotocol

EXPOSE 3001

ENV PORT=3001

CMD ["mcp-proxy", "--port", "3001", "--transport", "streamablehttp", "--", "mcp-server-memory"]
