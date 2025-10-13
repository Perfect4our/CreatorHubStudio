# 🔐 CreatorHub Studio - Secrets & Environment Variables Documentation

This document provides a comprehensive list of all environment variables and secrets required by the CreatorHub Studio application.

## 📋 Table of Contents
1. [Critical Deployment Variables](#critical-deployment-variables)
2. [Platform API Keys](#platform-api-keys)
3. [Payment & Billing](#payment--billing)
4. [AI & Analytics](#ai--analytics)
5. [Email & Notifications](#email--notifications)
6. [Optional Features](#optional-features)
7. [How to Set Up Secrets](#how-to-set-up-secrets)
8. [Security Best Practices](#security-best-practices)

---

## 🚀 Critical Deployment Variables

These variables are **REQUIRED** for the application to run in production:

| Variable | Description | How to Get | Example |
|----------|-------------|------------|---------|
| `RAILS_ENV` | Rails environment | Set to `production` | `production` |
| `RACK_ENV` | Rack environment | Set to `production` | `production` |
| `RAILS_MASTER_KEY` | Decrypts Rails credentials | Found in `config/master.key` file | `ad5ab364558fc7e7ad801d64cbbe3aed` |
| `SECRET_KEY_BASE` | Rails session encryption | Generate with `rails secret` | `ef6572c2e729...` (64+ chars) |
| `DATABASE_URL` | PostgreSQL database connection | Auto-set by Heroku/Railway | `postgresql://user:pass@host:5432/db` |
| `REDIS_URL` | Redis connection for caching & jobs | Auto-set by Heroku/Railway | `redis://host:6379` |

### How to Generate SECRET_KEY_BASE
```bash
# Run this command to generate a new secret key base
rails secret
```

---

## 🎥 Platform API Keys

### YouTube / Google OAuth
**Status**: Required for YouTube analytics and authentication

| Variable | Description | How to Get |
|----------|-------------|------------|
| `YOUTUBE_API_KEY` | YouTube Data API key | [Google Cloud Console](https://console.cloud.google.com/) → APIs & Services → Credentials |
| `YOUTUBE_CLIENT_ID` | OAuth 2.0 Client ID | Same as above → OAuth 2.0 Client IDs |
| `YOUTUBE_CLIENT_SECRET` | OAuth 2.0 Client Secret | Same as above → OAuth 2.0 Client IDs |
| `GOOGLE_CLIENT_ID` | Google OAuth Client ID | Same as `YOUTUBE_CLIENT_ID` |
| `GOOGLE_CLIENT_SECRET` | Google OAuth Client Secret | Same as `YOUTUBE_CLIENT_SECRET` |

**Setup Instructions**:
1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Create a new project or select existing
3. Enable YouTube Data API v3 and YouTube Analytics API
4. Create OAuth 2.0 credentials
5. Add authorized redirect URI: `https://your-domain.com/oauth/youtube/callback`

### TikTok
**Status**: Required for TikTok integration

| Variable | Description | How to Get |
|----------|-------------|------------|
| `TIKTOK_CLIENT_KEY` | TikTok OAuth Client Key | [TikTok for Developers](https://developers.tiktok.com/) |
| `TIKTOK_CLIENT_SECRET` | TikTok OAuth Client Secret | Same as above |

**Setup Instructions**:
1. Go to [TikTok for Developers](https://developers.tiktok.com/)
2. Create an app
3. Get your Client Key and Client Secret
4. Add redirect URI: `https://your-domain.com/auth/tiktok/callback`

### Other Social Platforms (Optional)
These are set as placeholders in development but required if you want to support these platforms:

| Variable | Description | Status |
|----------|-------------|--------|
| `INSTAGRAM_APP_ID` | Instagram App ID | Optional |
| `INSTAGRAM_APP_SECRET` | Instagram App Secret | Optional |
| `TWITTER_API_KEY` | Twitter/X API Key | Optional |
| `TWITTER_API_SECRET` | Twitter/X API Secret | Optional |
| `FACEBOOK_APP_ID` | Facebook App ID | Optional |
| `FACEBOOK_APP_SECRET` | Facebook App Secret | Optional |
| `LINKEDIN_CLIENT_ID` | LinkedIn Client ID | Optional |
| `LINKEDIN_CLIENT_SECRET` | LinkedIn Client Secret | Optional |
| `TWITCH_CLIENT_ID` | Twitch Client ID | Optional |
| `TWITCH_CLIENT_SECRET` | Twitch Client Secret | Optional |

---

## 💳 Payment & Billing

### Stripe
**Status**: Required for subscription billing

| Variable | Description | How to Get |
|----------|-------------|------------|
| `STRIPE_SECRET_KEY` | Stripe API secret key | [Stripe Dashboard](https://dashboard.stripe.com/) → Developers → API keys |
| `STRIPE_PUBLISHABLE_KEY` | Stripe publishable key | Same as above |
| `STRIPE_WEBHOOK_SECRET` | Webhook signing secret | Stripe Dashboard → Developers → Webhooks |

**Pricing Tier Price IDs** (currently hardcoded in initializers, can be moved to ENV):

| Variable | Description | Example |
|----------|-------------|---------|
| `MONTHLY_CREATOR_PRO_ID` | Creator Pro monthly price ID | `price_1Re1pfLAZxXQlCoPT8F843o4` |
| `YEARLY_CREATOR_PRO_ID` | Creator Pro yearly price ID | `price_1Re1pzLAZxXQlCoPYEWUDLfv` |
| `MONTHLY_CREATOR_ELITE` | Creator Elite monthly price ID | `price_1RguVKLAZxXQlCoPKmrlj83I` |
| `YEARLY_CREATOR_ELITE` | Creator Elite yearly price ID | `price_1RguUrLAZxXQlCoP2ea7vpA2` |

**Setup Instructions**:
1. Go to [Stripe Dashboard](https://dashboard.stripe.com/)
2. Get your API keys from Developers → API keys
3. Create a webhook endpoint pointing to `https://your-domain.com/stripe/webhooks`
4. Get the webhook signing secret
5. Test mode keys start with `sk_test_` and `pk_test_`
6. Live mode keys start with `sk_live_` and `pk_live_`

⚠️ **CRITICAL**: Never commit Stripe keys to git. Always use environment variables.

---

## 🤖 AI & Analytics

### OpenAI
**Status**: Required for AI chat features and content analysis

| Variable | Description | How to Get |
|----------|-------------|------------|
| `OPENAI_API_KEY` | OpenAI API key | [OpenAI Platform](https://platform.openai.com/) → API keys |

**Setup Instructions**:
1. Go to [OpenAI Platform](https://platform.openai.com/)
2. Sign up or log in
3. Navigate to API keys
4. Create a new secret key
5. Copy and store securely (you won't be able to see it again)

**Cost Management**: The app uses GPT-4o-mini for cost optimization and implements caching to reduce API calls.

### PostHog (Analytics)
**Status**: Optional - Used for product analytics and session recording

| Variable | Description | How to Get |
|----------|-------------|------------|
| `POSTHOG_API_KEY` | PostHog project API key (public) | [PostHog Dashboard](https://app.posthog.com/) → Project Settings |
| `POSTHOG_SECRET_KEY` | PostHog personal API key | PostHog → Personal API Keys |
| `POSTHOG_PROJECT_ID` | PostHog project ID | PostHog → Project Settings |

**Setup Instructions**:
1. Sign up at [PostHog](https://posthog.com/)
2. Create a project
3. Get your Project API Key from Project Settings
4. (Optional) Create a Personal API Key for server-side features

---

## 📧 Email & Notifications

### SendGrid (Email)
**Status**: Optional - Required for transactional emails

| Variable | Description | Example |
|----------|-------------|---------|
| `SMTP_ADDRESS` | SMTP server address | `smtp.sendgrid.net` |
| `SMTP_USERNAME` | SMTP username | `apikey` |
| `SMTP_PASSWORD` | SendGrid API key | `SG.xxxxxxxxxx` |
| `FROM_EMAIL` | Sender email address | `noreply@creatorhub.studio` |

**Setup Instructions**:
1. Sign up at [SendGrid](https://sendgrid.com/)
2. Create an API key
3. Verify your sender domain
4. Use `apikey` as username and your API key as password

---

## ⚙️ Optional Features

### Domain & SSL
| Variable | Description | Default |
|----------|-------------|---------|
| `RAILS_FORCE_SSL` | Force HTTPS redirects | `true` in production |
| `CUSTOM_DOMAIN` | Custom domain flag | `false` |
| `HEROKU_APP_NAME` | Heroku app name | Auto-detected |

### Rate Limiting & Performance
| Variable | Description | Default |
|----------|-------------|---------|
| `REDIS_CACHE_TTL` | Redis cache TTL (seconds) | `3600` |
| `API_RATE_LIMIT` | API rate limit per hour | `1000` |

### Development & Testing
| Variable | Description | Use Case |
|----------|-------------|----------|
| `RAILS_MASTER_KEY` | Temporary bypass for DB ops | Development only |
| `DISABLE_SSL` | Disable SSL in development | Development only |

---

## 🛠️ How to Set Up Secrets

### Heroku
```bash
# Set a single variable
heroku config:set VARIABLE_NAME=value --app your-app-name

# Set multiple variables at once
heroku config:set \
  RAILS_ENV=production \
  SECRET_KEY_BASE=$(rails secret) \
  YOUTUBE_API_KEY=your_key_here \
  --app your-app-name

# View all config vars
heroku config --app your-app-name
```

### Railway
1. Go to your Railway project
2. Click on your service
3. Go to Variables tab
4. Add each variable with its value
5. Click "Deploy" to apply changes

### Render
1. Go to your service dashboard
2. Click on "Environment"
3. Add environment variables
4. Click "Save Changes"

### Local Development (.env file)
Create a `.env.local` file in the project root:
```bash
# Copy from env.development.example
cp env.development.example .env.local

# Edit the file with your local development keys
nano .env.local
```

⚠️ **NEVER COMMIT .env.local TO GIT**

---

## 🔒 Security Best Practices

### ✅ DO:
- Use environment variables for all secrets
- Rotate keys regularly (every 90 days recommended)
- Use different keys for development, staging, and production
- Store secrets in your hosting platform's secure config vars
- Use Rails credentials for encrypted secrets in development
- Limit API key permissions to only what's needed
- Monitor API usage and set up alerts

### ❌ DON'T:
- Never commit secrets to git (check with `git log --all | grep -i secret`)
- Never hardcode secrets in source code
- Never share secrets in Slack, email, or other unsecured channels
- Never use production keys in development
- Never expose secrets in error messages or logs
- Never commit `.env` files (use `.env.example` as template)

### 🔍 Check for Leaked Secrets
```bash
# Search for potential secrets in git history
git log --all --full-history -- '*secret*' '*key*'

# Check current files for hardcoded secrets
grep -r "sk_test\|pk_test\|sk_live\|pk_live" . --exclude-dir={.git,node_modules,tmp,log}

# Use GitHub's secret scanning (automatically enabled for public repos)
```

### 🚨 If a Secret is Compromised:
1. **Immediately revoke** the compromised key in the provider's dashboard
2. **Generate a new key** from the provider
3. **Update** the environment variable in all environments
4. **Remove** the secret from git history if committed:
   ```bash
   # Use git filter-branch or BFG Repo-Cleaner
   # Contact your team lead or DevOps for assistance
   ```
5. **Notify** your team and monitor for suspicious activity

---

## 📊 Current Secrets Status

### Required for Basic Functionality
- [x] RAILS_ENV
- [x] RACK_ENV  
- [x] RAILS_MASTER_KEY
- [x] SECRET_KEY_BASE
- [ ] DATABASE_URL (auto-set by hosting provider)
- [ ] REDIS_URL (auto-set by hosting provider)

### Required for YouTube Integration
- [ ] YOUTUBE_API_KEY
- [ ] YOUTUBE_CLIENT_ID
- [ ] YOUTUBE_CLIENT_SECRET
- [ ] GOOGLE_CLIENT_ID
- [ ] GOOGLE_CLIENT_SECRET

### Required for Billing
- [ ] STRIPE_SECRET_KEY
- [ ] STRIPE_PUBLISHABLE_KEY
- [ ] STRIPE_WEBHOOK_SECRET

### Required for AI Features
- [ ] OPENAI_API_KEY

### Optional but Recommended
- [ ] POSTHOG_API_KEY (analytics)
- [ ] SMTP_PASSWORD (email)
- [ ] TIKTOK_CLIENT_KEY (TikTok integration)

---

## 📝 Quick Setup Checklist

### For Heroku Deployment:
1. [ ] Generate SECRET_KEY_BASE: `rails secret`
2. [ ] Get RAILS_MASTER_KEY from `config/master.key`
3. [ ] Create YouTube OAuth credentials
4. [ ] Get Stripe API keys and webhook secret
5. [ ] Get OpenAI API key
6. [ ] Set all variables in Heroku config vars
7. [ ] Deploy application
8. [ ] Verify all integrations work

### For Development:
1. [ ] Copy `env.development.example` to `.env.local`
2. [ ] Set YOUTUBE_API_KEY and OAuth credentials
3. [ ] Set STRIPE_SECRET_KEY (use test keys)
4. [ ] Set OPENAI_API_KEY
5. [ ] Run `bundle install`
6. [ ] Run `rails db:setup`
7. [ ] Run `rails server`

---

## 🆘 Troubleshooting

### "Credentials could not be loaded"
- Ensure `RAILS_MASTER_KEY` is set correctly
- Check if `config/master.key` exists
- Verify the master key matches the credentials.yml.enc file

### "Stripe API error: Invalid API Key"
- Check if `STRIPE_SECRET_KEY` is set
- Verify you're using the correct key (test vs live)
- Ensure the key starts with `sk_test_` or `sk_live_`

### "YouTube API quota exceeded"
- Check your quota in Google Cloud Console
- Consider requesting a quota increase
- Implement caching to reduce API calls

### "OpenAI API error"
- Verify `OPENAI_API_KEY` is set correctly
- Check your OpenAI account has credits
- Monitor usage in OpenAI dashboard

---

## 📞 Support & Resources

- **Documentation**: See `DEVELOPMENT_SETUP_GUIDE.md`
- **YouTube Setup**: See `docs/youtube_analytics_setup.md`
- **TikTok Setup**: See `TIKTOK_SETUP_GUIDE.md`
- **Production Guide**: See `PRODUCTION_SETUP_GUIDE.md`
- **Heroku Guide**: See `HEROKU_DEPLOYMENT_GUIDE.md`

---

**Last Updated**: October 13, 2025  
**Version**: 1.0.0  
**Maintainer**: CreatorHub Studio Team

