import express from 'express';
import { requestId } from './middleware/requestId.js';
import { globalErrorHandler } from './middleware/globalErrorHandler.js';
import healthRouter from './routes/health.js';
import apiRouter from './routes/api.js';

const app = express();

// Register request ID middleware early to ensure all requests have an ID for tracing/logging
app.use(requestId);
app.use(express.json());

// Wire routers
app.use('/', healthRouter);
app.use('/', apiRouter);

// Register global error handler as the last middleware to catch any unhandled errors
app.use(globalErrorHandler);

export default app;