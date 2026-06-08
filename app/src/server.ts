import app from './app.js';
import { CONFIG } from './config/env.js';
import { logger } from "./utils/logger.js";

app.listen(CONFIG.PORT, () => {
  logger.info(`🚀 Server listening on port ${CONFIG.PORT} in strict ESM mode`);
});