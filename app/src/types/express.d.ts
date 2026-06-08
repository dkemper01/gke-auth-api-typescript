// src/types/express.d.ts
import { Express } from 'express-serve-static-core';

declare global {
  namespace Express {
    interface Request {
      id?: string; // Add the optional request ID property
      user?: { username: string };
    }
  }
}