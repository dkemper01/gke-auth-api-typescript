import pino from 'pino';

export const logger = pino({
  level: process.env.LOG_LEVEL || 'info',
  // You can automatically append global attributes to every single log entry
  base: {
    env: process.env.NODE_ENV || 'development',
    service: 'gke-api-auth-sandbox'
  }
});