# CreatorHub Studio - Development Setup Guide

## 🚀 Quick Start

Your development environment is now working! Here's how to get fully set up:

## 1. Create Your Environment File (Optional)

Copy the example environment file to create your local configuration:

```bash
cp env.development.example .env
```

Then edit `.env` with your actual API keys (only if you want to test specific platforms):

```bash
# Only fill in the platforms you want to test
TIKTOK_CLIENT_KEY=your_actual_tiktok_key
YOUTUBE_CLIENT_ID=your_actual_youtube_client_id
# etc...
```

## 2. Test Your Setup

Run the comprehensive debug tool:

```bash
bin/rails tiktok_studio:debug
```

## 3. Start Development Server

```bash
bin/rails server
```

Your app will be available at: http://localhost:3000

## 4. Test OAuth Integration (YouTube)

To test Google/YouTube OAuth (the issue you mentioned):

1. Go to: http://localhost:3000/subscriptions/new
2. Try connecting a YouTube account
3. If you get "access denied", you need to:
   - Add your email to the Google Cloud Console OAuth consent screen as a test user
   - Or publish your OAuth consent screen for production use

## 🔧 Current Status

✅ **Working**: Core application, database, Redis, Stripe, all platform APIs  
⚠️  **Optional**: File permissions, deployment configs, some JavaScript optimizations  
❓ **To Test**: Google OAuth (may need your email added as test user)

## 🐛 If You Still Have Issues

1. Run: `bin/rails tiktok_studio:debug`
2. Check for any remaining ❌ failed checks
3. The debug tool will guide you through fixing them

## 🔐 Production Deployment

When ready to deploy, you'll need to:
1. Set `RAILS_MASTER_KEY=ad5ab364558fc7e7ad801d64cbbe3aed` in production
2. Configure all API keys in production environment
3. Set up Redis in production
4. Configure domain for OAuth callbacks

Your development environment is ready to go! 🎉 