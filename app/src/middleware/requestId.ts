// src/middleware/requestId.ts
import { Request, Response, NextFunction } from 'express';
import crypto from 'crypto';

export const requestId = (req: Request, res: Response, next: NextFunction): void => {
  // 1. Grab existing ID from upstream or generate a brand new one
  const id = (req.headers['x-request-id'] as string) || crypto.randomUUID();

  // 2. Inject it into the request context for downstream middleware/loggers
  req.id = id;

  // 3. Set it in the response headers so the client can reference it
  res.setHeader('X-Request-ID', id);

  next();
};