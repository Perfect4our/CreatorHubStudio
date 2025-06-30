# TikTok Studio Integration - Complete Setup Guide

## 🎯 Overview

This guide will walk you through setting up TikTok API integration for your TikTok Studio application. You'll get real-time analytics, OAuth authentication, and live counters just like YouTube Studio.

## 📋 Prerequisites

- Rails application with TikTok integration code (already implemented)
- TikTok Developer Account
- Redis (optional, for enhanced caching)

## 🔑 Step 1: Get TikTok API Credentials

### 1.1 Create TikTok Developer Account

1. Go to [TikTok for Developers](https://developers.tiktok.com/)
2. Click **"Get Started"** or **"Register"**
3. Sign in with your TikTok account or create a new one
4. Complete the developer registration process

### 1.2 Create a New App

1. In the TikTok Developer Console, click **"Create an app"**
2. Fill in the required information:
   - **App name**: `TikTok Studio` (or your preferred name)
   - **App description**: `Analytics dashboard for TikTok creators`
   - **Category**: `Productivity` or `Analytics`
   - **Platform**: `Web`

### 1.3 Configure App Settings

1. After creating the app, go to **"App Settings"**
2. Add your redirect URIs (CRITICAL - must match exactly):
   - Development: `http://localhost:3000/auth/tiktok/callback`
   - Production: `https://yourdomain.com/auth/tiktok/callback`
   - Ngrok (if using): `https://your-ngrok-url.ngrok-free.app/auth/tiktok/callback`
3. Set required scopes:
   - `user.info.basic` - Basic user information
   - `video.list` - Access to user's video list
4. **Important**: Enable PKCE (Proof Key for Code Exchange) if available
5. Save the configuration

### 1.4 Get Your Credentials

1. In the app dashboard, find your:
   - **Client Key** (this is your `TIKTOK_CLIENT_ID`)
   - **Client Secret** (this is your `TIKTOK_CLIENT_SECRET`)
2. Copy these values - you'll need them in the next step

## ⚙️ Step 2: Configure Environment Variables

### Option 1: Using .env file (Recommended for Development)

1. Create a `.env` file in your project root:

```bash
# TikTok API Credentials
TIKTOK_CLIENT_ID=your_actual_client_key_here
TIKTOK_CLIENT_SECRET=your_actual_client_secret_here

# Example (replace with your actual values):
# TIKTOK_CLIENT_ID=sbawpjz7aiar72kg5m
# TIKTOK_CLIENT_SECRET=n9HDWY2a26lOSzI7TkkghFbDPC1ycKKq
```

2. Add `.env` to your `.gitignore` file if not already present
3. Restart your Rails server

### Option 2: Using Rails Credentials (Recommended for Production)

1. Edit your Rails credentials:
```bash
rails credentials:edit
```

2. Add your TikTok credentials:
```yaml
tiktok:
  client_id: your_actual_client_key_here
  client_secret: your_actual_client_secret_here
```

3. Save and close the editor

## 🧪 Step 3: Test the Integration

### 3.1 Verify Environment Variables

```bash
rails runner "puts 'TIKTOK_CLIENT_ID: ' + (ENV['TIKTOK_CLIENT_ID'] || 'NOT SET'); puts 'TIKTOK_CLIENT_SECRET: ' + (ENV['TIKTOK_CLIENT_SECRET'].present? ? 'SET' : 'NOT SET')"
```

### 3.2 Test OAuth Flow

1. Start your Rails server:
```bash
rails server
```

2. Navigate to: `http://localhost:3000/subscriptions`
3. Click **"Connect TikTok"**
4. You should be redirected to TikTok's authorization page
5. After authorization, you should be redirected back to your app

### 3.3 Check Logs

Monitor your Rails logs for any errors:
```bash
tail -f log/development.log
```

## 🚨 Common Issues & Troubleshooting

### Issue 1: "client_key" Error

**Symptoms**: TikTok shows "Something went wrong" with client_key error

**Solutions**:
1. **Check Redirect URI**: Ensure the redirect URI in your TikTok app settings EXACTLY matches what your app is sending
2. **Verify Client ID**: Double-check your `TIKTOK_CLIENT_ID` is correct
3. **Check App Status**: Ensure your TikTok app is approved and live
4. **API Version**: We now use the latest API endpoints (`https://open.tiktokapis.com/v2/`)

### Issue 2: Redirect URI Mismatch

**Symptoms**: Error about redirect_uri not matching

**Solutions**:
1. In TikTok Developer Console, add ALL possible redirect URIs:
   - `http://localhost:3000/auth/tiktok/callback`
   - `https://your-domain.com/auth/tiktok/callback`
   - `https://your-ngrok-url.ngrok-free.app/auth/tiktok/callback`
2. Ensure no trailing slashes or extra parameters
3. URLs are case-sensitive

### Issue 3: Host Authorization Error (ngrok)

**Symptoms**: Rails blocks ngrok hosts

**Solution**: Already fixed in `config/environments/development.rb`:
```ruby
config.hosts.clear  # Allow all hosts in development
```

### Issue 4: Environment Variables Not Loading

**Symptoms**: Credentials showing as "NOT SET"

**Solutions**:
1. Restart Rails server after adding `.env` file
2. Check `.env` file is in project root
3. Verify `dotenv-rails` gem is installed
4. For production, use Rails credentials instead

### Issue 5: PKCE Code Challenge Error

**Symptoms**: Error about code_challenge or PKCE

**Solution**: Already implemented in our code with proper PKCE support

## 🔧 Advanced Configuration

### Enable Redis Caching (Optional)

1. Add to your Gemfile:
```ruby
gem 'redis'
```

2. Configure Redis in `config/environments/development.rb`:
```ruby
config.cache_store = :redis_cache_store, { url: ENV['REDIS_URL'] || 'redis://localhost:6379/1' }
```

### Environment-Specific Settings

**Development**:
- Use localhost redirect URI
- Enable detailed logging
- Use `.env` file for credentials

**Production**:
- Use HTTPS redirect URI
- Use Rails credentials
- Configure proper Redis instance

## 📱 Production Deployment

### Heroku

1. Set environment variables:
```bash
heroku config:set TIKTOK_CLIENT_ID=your_client_id
heroku config:set TIKTOK_CLIENT_SECRET=your_client_secret
```

2. Update TikTok app redirect URI to your Heroku domain

### Railway/Other Platforms

1. Add environment variables in platform dashboard
2. Update redirect URI in TikTok Developer Console
3. Ensure HTTPS is enabled

## 🔍 Testing Checklist

- [ ] TikTok Developer app created and approved
- [ ] Redirect URIs configured correctly
- [ ] Environment variables set and loading
- [ ] Rails server starts without errors
- [ ] OAuth flow redirects to TikTok
- [ ] User can authorize successfully
- [ ] Callback returns to app without errors
- [ ] Analytics data displays (may be mock data initially)

## 📞 Support

If you encounter issues:

1. Check Rails logs for detailed error messages
2. Verify TikTok app configuration in Developer Console
3. Test with a fresh browser session (clear cookies)
4. Ensure your TikTok account has content creation permissions

## 🔄 Recent Updates (December 2024)

- ✅ Updated to use latest TikTok API endpoints (`open.tiktokapis.com/v2/`)
- ✅ Fixed PKCE implementation for OAuth security
- ✅ Improved error handling and logging
- ✅ Added comprehensive troubleshooting guide
- ✅ Fixed host authorization for ngrok development

## 📚 API Documentation

- [TikTok for Developers](https://developers.tiktok.com/)
- [OAuth Documentation](https://developers.tiktok.com/doc/oauth)
- [Display API Reference](https://developers.tiktok.com/doc/display-api-get-started)

---

**Note**: This integration uses TikTok's Display API for user analytics. For commercial use or higher rate limits, you may need to apply for additional permissions through TikTok's developer program. 