import { Request, Response, NextFunction } from "express";
import { logger } from "../utils/logger.js";

export function globalErrorHandler(err: unknown, req: Request, res: Response, next: NextFunction): void {
  
  if (res.headersSent) {
    return next(err);
  }

  // 1. Safe Type-Narrowing
  const isObject = typeof err === 'object' && err !== null;
  const statusCode = isObject && 'status' in err ? (err as any).status : 500;
  const message = isObject && 'message' in err ? (err as any).message : "An internal server error occurred.";

  // 2. Structured Metadata Extraction
  // Capture request context so the error is pinned to a specific event
  const logContext = {
    http: {
      method: req.method,
      url: req.originalUrl,
      statusCode,
      ip: req.ip,
    },
    // Context injection from Task 3 (if present)
    user: req.user ? { username: req.user.username } : null, 
    // Capture the actual error details safely
    error: isObject ? {
      message: (err as any).message,
      stack: (err as any).stack,
      details: (err as any).details || null
    } : { raw: err }
  };

  // 3. Conditional Logging based on Severity
  if (statusCode >= 500) {
    // Critical system errors get logged as ERROR with full context
    logger.error(logContext, "Internal Server Error occurred");
    
    res.status(500).json({
      detail: "An internal server error occurred."
    });
  } else {
    // Expected client errors (400, 401, 403) get logged as WARN or INFO
    // This prevents alerting noise for expected validation failures
    logger.warn(logContext, `Client Error (${statusCode}): ${message}`);

    res.status(statusCode).json({
      detail: message
    });
  }
}