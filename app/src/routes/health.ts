import { Router } from 'express';

const router = Router();

// Exposed root for the GKE Gateway / L7 Load Balancer Health Probes
router.get('/', (_req, res) => {
  res.json({ status: 'healthy', message: 'Hello World from GKE!' });
});

export default router;