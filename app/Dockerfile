# --- Stage 1: Build & Compile ---
FROM node:20-slim AS builder
WORKDIR /app

# Copy dependency manifests first to leverage Docker layer caching
COPY package*.json .npmrc tsconfig.json ./
RUN npm ci

# Copy source and compile to ESM JavaScript (dist/)
COPY src ./src
RUN npm run build

# --- Stage 2: Production Runtime ---
FROM node:20-slim
WORKDIR /app

# Create a non-root "power" user with a fixed UID/GID and give ownership of the app dir.
# This user has enough privileges to run the application but is not root.
RUN groupadd -g 1001 appgroup || true \
    && useradd -u 1001 -g appgroup -m -s /bin/bash appuser

# Install only production dependencies (ignores devDependencies)
COPY package*.json .npmrc ./
RUN npm ci --omit=dev

# Grab the compiled JS code from the builder stage
COPY --from=builder /app/dist ./dist

# Recursively hand over directory ownership to your non-root worker
RUN chown -R appuser:appgroup /app

# Switch to the non-root user for runtime
USER appuser

EXPOSE 8080
ENV NODE_ENV=production

# Execute node natively pointing directly to your ESM server entrypoint
CMD ["node", "dist/server.js"]