import dotenv from 'dotenv';
dotenv.config();

export const CONFIG = {
  PORT: process.env.PORT || '8080',
  IAP_EXPECTED_AUDIENCE: process.env.IAP_EXPECTED_AUDIENCE || 'NO_AUDIENCE_CONFIGURED'
};