import { Request, Response, NextFunction } from 'express';
import * as jose from 'jose';
import { CONFIG } from '../config/env.js'; // .js extension required for NodeNext resolution
import { logger } from "../utils/logger.js";

// Instantiated outside the request loop so it leverages internal caching & cooling limits.
const JWKS_URL = new URL('https://www.gstatic.com/iap/verify/public_key-jwk');
const jwksStore = jose.createRemoteJWKSet(JWKS_URL);

export interface IapJwtPayload extends jose.JWTPayload {
  email?: string;
  sub?: string;
  detected_aud_claim?: string;
}

export async function iapAuthMiddleware(req: Request, res: Response, next: NextFunction): Promise<void> {
  const iapJwt = req.headers['x-goog-iap-jwt-assertion'] as string | undefined;

  if (!iapJwt) {
    res.status(403).json({
      detail: 'Security Violation: Missing IAP Authentication Gateway Header.'
    });
    return;
  }

  try {
    // 1. Decode unverified claims to match the python logging output
    const unverifiedClaims = jose.decodeJwt(iapJwt);
    const actualAudience = unverifiedClaims.aud;

    logger.info(`🔮 DETECTED INCOMING IAP AUDIENCE: ${actualAudience}`);
    logger.info(`🔮 EXPECTED IAP AUDIENCE: ${CONFIG.IAP_EXPECTED_AUDIENCE}`);

    // 2. Perform rigorous cryptographic signature, issuer, and audience validation
    const { payload } = await jose.jwtVerify(iapJwt, jwksStore, {
      audience: CONFIG.IAP_EXPECTED_AUDIENCE,
      issuer: 'https://cloud.google.com/iap',
      algorithms: ['ES256']
    });

    // 3. Bind verified state context to the response lifecycle
    res.locals.iapUser = {
      ...payload,
      detected_aud_claim: actualAudience
    } as IapJwtPayload;

    return next();
  } catch (error: any) {
    res.status(401).json({
      detail: `Invalid IAP JWT Assertion: ${error.message || error}`
    });
    return;
  }
}