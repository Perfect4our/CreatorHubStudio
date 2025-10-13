# CreatorHub Studio Production Setup Guide

This guide provides step-by-step instructions for setting up PostHog analytics and Stripe billing in production.

## 🚀 Quick Production Checklist

### ✅ Admin Email Configuration

1. **Set Admin Email for Feedback System**
   ```bash
   # Add to your production environment
   ADMIN_EMAIL=your_admin_email@domain.com
   ```

2. **Admin Access Setup**
   - The admin feedback dashboard is accessible at `/admin/feedback`
   - Admin access is controlled by the `User#admin?` method
   - In development: All authenticated users have admin access
   - In production: Only emails in `ADMIN_EMAILS` constant have access
   - Current admin emails include:
     - `perfect4ouryt@gmail.com` (hardcoded)
     - Value from `ADMIN_EMAIL` environment variable

3. **Email Notifications**
   - Feature requests, bug reports, and general feedback trigger email notifications
   - Emails are sent to the address specified in `ADMIN_EMAIL`
   - Email notifications are only sent in production environment
   - Configure SMTP settings for email delivery (see Rails documentation)

### ✅ PostHog Analytics Setup

1. **Create PostHog Account**
   - Go to [PostHog.com](https://posthog.com)
   - Sign up for a free account
   - Create a new project

2. **Get Your PostHog Key**
   - In PostHog dashboard, go to Project Settings
   - Copy your **Project API Key** (starts with `phc_`)

3. **Set Environment Variable**
   ```bash
   # Add to your production environment
   POSTHOG_PUBLIC_KEY=phc_your_actual_key_here
   ```

4. **Verify PostHog Integration**
   - PostHog is already integrated in the app
   - Two initialization methods available:
     - Inline script (currently active)
     - Separate JavaScript file (`app/assets/javascripts/posthog_init.js`)

### ✅ Stripe Billing Setup

1. **Create Stripe Account**
   - Go to [Stripe.com](https://stripe.com)
   - Complete account verification
   - Get your API keys from Dashboard

2. **Set Environment Variables**
   ```bash
   # Production Keys (Live Mode)
   STRIPE_SECRET_KEY=sk_live_your_secret_key
   STRIPE_PUBLISHABLE_KEY=pk_live_your_publishable_key
   
   # For testing, use test keys:
   STRIPE_SECRET_KEY=sk_test_your_test_key
   STRIPE_PUBLISHABLE_KEY=pk_test_your_test_key
   ```

3. **Create Stripe Products**
   - Go to Stripe Dashboard → Products
   - Create these products:
     - **Monthly Pro**: $9.99/month
     - **Yearly Pro**: $100/year
   - Copy the Price IDs (start with `price_`)

4. **Update Price IDs in Code**
   ```ruby
   # In app/controllers/billing_controller.rb
   # Update these with your actual Stripe Price IDs
   MONTHLY_PRICE_ID = 'price_your_monthly_price_id'
   YEARLY_PRICE_ID = 'price_your_yearly_price_id'
   ```

5. **Set Up Webhooks**
   - Go to Stripe Dashboard → Webhooks
   - Add endpoint: `https://your-app.herokuapp.com/webhooks/stripe`
   - Select these events:
     - `customer.subscription.created`
     - `customer.subscription.updated`
     - `customer.subscription.deleted`
     - `invoice.payment_succeeded`
     - `invoice.payment_failed`

## 🔧 Configuration Files

### PostHog Configuration
The app supports two PostHog initialization methods:

**Method 1: Inline Script (Currently Active)**
- Located in `app/views/layouts/application.html.erb`
- Includes full SDK with session recording
- Dual tracking (PostHog + local analytics)

**Method 2: Separate JavaScript File**
- Located in `app/assets/javascripts/posthog_init.js`
- Cleaner separation of concerns
- Uses meta tag for configuration

### Stripe Configuration
- **Initializer**: `config/initializers/stripe.rb`
- **Priority**: Environment variables → Rails credentials → fallback
- **Billing Controller**: `app/controllers/billing_controller.rb`
- **Pricing Page**: `app/views/billing/pricing.html.erb`

## 🛡️ Security & CSP

### Content Security Policy
The app includes PostHog-compatible CSP settings:

```ruby
# config/initializers/content_security_policy.rb
policy.script_src :self, :https, :unsafe_inline, 'https://app.posthog.com'
policy.connect_src :self, :https, 'https://app.posthog.com'
```

### Environment Variables in Production
Always use environment variables for sensitive data:

```bash
# Heroku example
heroku config:set POSTHOG_PUBLIC_KEY=phc_your_key
heroku config:set STRIPE_SECRET_KEY=sk_live_your_key
heroku config:set STRIPE_PUBLISHABLE_KEY=pk_live_your_key
```

## 📊 Verification

### PostHog Verification
1. Deploy your app with `POSTHOG_PUBLIC_KEY` set
2. Visit your production site
3. Check browser console for: `✅ PostHog loaded in production mode`
4. Check PostHog dashboard for incoming events

### Stripe Verification
1. Deploy your app with Stripe keys set
2. Visit `/billing/pricing`
3. Should see no warning messages
4. Test subscription flow with Stripe test cards

## 🚨 Troubleshooting

### PostHog Issues
- **CSP Violations**: Ensure `unsafe-inline` is allowed for scripts
- **No Events**: Check PostHog key and network requests
- **Console Errors**: Verify PostHog domains in CSP

### Stripe Issues
- **Placeholder Key Warning**: Check environment variables
- **Webhook Failures**: Verify endpoint URL and selected events
- **Payment Failures**: Check Stripe logs and test with test cards

## 📝 Development vs Production

### Development
- PostHog: Uses test key or disabled
- Stripe: Test keys with bypass functionality
- CSP: Disabled for easier debugging

### Production
- PostHog: Live tracking with session recording
- Stripe: Live keys with real payments
- CSP: Enforced with PostHog compatibility

## 🎯 Next Steps

1. Set up PostHog and Stripe accounts
2. Configure environment variables
3. Test in staging environment
4. Deploy to production
5. Verify analytics and billing functionality
6. Monitor logs for any issues

For detailed Stripe setup, see `STRIPE_SETUP_GUIDE.md` if available. 