import 'expo-sqlite/localStorage/install';

import { createClient } from '@supabase/supabase-js';

const supabaseUrl = process.env.EXPO_PUBLIC_SUPABASE_URL;
const supabasePublishableKey = process.env.EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY;

function getRequiredEnv(name: string, value: string | undefined): string {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new Error(
      `Missing required environment variable: ${name}. ` +
        'Copy .env.example to .env and set the required Expo public Supabase values. ' +
        'Do not use a service_role key in the mobile app.'
    );
  }

  return value.trim();
}

export const supabase = createClient(
  getRequiredEnv('EXPO_PUBLIC_SUPABASE_URL', supabaseUrl),
  getRequiredEnv('EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY', supabasePublishableKey),
  {
    auth: {
      storage: localStorage,
      autoRefreshToken: true,
      persistSession: true,
      detectSessionInUrl: false,
    },
  }
);
