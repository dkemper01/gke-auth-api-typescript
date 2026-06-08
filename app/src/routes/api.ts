import { Router } from 'express';
import { iapAuthMiddleware, IapJwtPayload } from '../middleware/iapAuth.js';

const router = Router();

router.get('/secure', iapAuthMiddleware, (_req, res) => {
  const user = res.locals.iapUser as IapJwtPayload;

  res.json({
    status: 'Authenticated and Cryptographically Verified via IAP',
    detected_aud_claim: user.detected_aud_claim,
    email: user.email,
    user_id: user.sub
  });
});

export default router;