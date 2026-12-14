FROM node:22-bookworm AS dependencies
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY app.js app.test.js ./
RUN npm test && node -e "require('@google-cloud/profiler'); require('@opentelemetry/sdk-node')"

FROM node:22-bookworm-slim
WORKDIR /app
COPY --from=dependencies /app/node_modules ./node_modules
COPY app.js server.js ./
USER node
EXPOSE 3000
CMD ["node", "server.js"]
