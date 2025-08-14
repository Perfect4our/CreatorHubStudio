# 🎯 Multi-Channel YouTube Integration Fixes

## 🚨 **Problems Fixed**

Your YouTube OAuth integration had several critical issues causing wrong/duplicate data across channels and accounts:

### **Issue #1: Token Refresh at User Level Instead of Subscription Level**
- **Problem**: `YoutubeAuth.ensure_fresh_token(user)` picked any active YouTube subscription for token refresh
- **Result**: With multiple YouTube accounts, wrong tokens were refreshed → API calls used wrong credentials → wrong channel data displayed
- **Fix**: Added `YoutubeAuth.ensure_fresh_token_for(subscription)` for per-subscription token management

### **Issue #2: Data Queries by user_id Instead of subscription_id**  
- **Problem**: `YoutubeDailyMetricsService` queried `where(user_id: @user.id)` mixing data from all channels
- **Result**: KPIs and charts showed blended data from multiple channels when viewing individual channels
- **Fix**: Changed to `where(subscription_id: @subscription.id)` for proper channel isolation

### **Issue #3: Always Reset initial_jobs_enqueued on Reconnect**
- **Problem**: Every OAuth reconnect reset `initial_jobs_enqueued: false` triggering full re-fetch
- **Result**: Unnecessary API calls, temporary "no data" states, race conditions
- **Fix**: Smart reset logic - only reset when actually needed (new connection, scope upgrade, or no recent data)

### **Issue #4: tiktok_uid Field Misused for YouTube**
- **Problem**: YouTube callback set `tiktok_uid: channel_id` causing identity confusion
- **Result**: Cross-platform logic conflicts and potential data corruption
- **Fix**: Removed tiktok_uid assignment for YouTube subscriptions

### **Issue #5: No Google Account Separation**
- **Problem**: Multiple Google accounts connecting to same user couldn't be distinguished
- **Result**: Token refresh and revocation affected wrong Google account
- **Fix**: Added `google_account_id` field to track which Google account owns each subscription

---

## ✅ **Changes Made**

### **1. Enhanced Token Management (`app/services/youtube_auth.rb`)**
```ruby
# NEW: Per-subscription token refresh (preferred)
YoutubeAuth.ensure_fresh_token_for(subscription)

# OLD: User-level token refresh (deprecated but still works)
YoutubeAuth.ensure_fresh_token(user)
```

**Benefits:**
- Each subscription uses its own refresh_token
- No more cross-account token confusion
- Supports multiple Google accounts per user

### **2. Fixed Data Isolation (`app/services/youtube_daily_metrics_service.rb`)**
```ruby
# NEW: Subscription-scoped queries
metrics_by_date = YoutubeDailyMetric
  .where(subscription_id: @subscription.id, analytics_date: start_date..end_date)

# OLD: User-scoped queries (caused data mixing)  
metrics_by_date = YoutubeDailyMetric
  .where(user_id: @user.id, analytics_date: start_date..end_date)
```

**Benefits:**
- Perfect channel data isolation
- No more cross-channel data blending
- Accurate per-channel KPIs and charts

### **3. Smart Reconnect Logic (`app/controllers/subscriptions_controller.rb`)**
```ruby
# Only reset initial_jobs_enqueued if:
should_reset_jobs = is_new_subscription || 
                    scope_upgraded || 
                    (!subscription.has_recent_data? && subscription.updated_at < 1.hour.ago)
```

**Benefits:**
- No unnecessary re-fetching on reconnect
- Faster reconnection experience  
- Preserves existing data when appropriate

### **4. Google Account Tracking**
- **Migration**: Added `google_account_id` column to subscriptions table
- **OAuth**: Calls Google userinfo API to get account ID during callback
- **Storage**: Each subscription tagged with Google account that created it

**Benefits:**
- Supports multiple Google accounts per user
- Proper token refresh isolation
- Clean account disconnection

### **5. Updated All Services and Jobs**
- `app/services/youtube_analytics_service.rb` → uses per-subscription auth
- `app/jobs/backfill_missing_view_data_job.rb` → uses per-subscription auth  
- `app/controllers/api/v1/youtube_daily_metrics_controller.rb` → refreshes all subscriptions

---

## 🎯 **How It Works Now**

### **Scenario: First Time Connection (Single Channel)**
1. User completes OAuth → Google returns access_token
2. System calls Google userinfo API → gets `google_account_id`
3. System discovers channels → creates subscription with:
   - `channel_id`, `google_account_id`, `initial_jobs_enqueued: false`
4. Dashboard detects needs jobs → enqueues 4 background jobs
5. Jobs use subscription-specific tokens → fetch only that channel's data
6. Dashboard shows channel-specific data

### **Scenario: First Time Connection (Multiple Channels)**
1. Same OAuth flow → discovers multiple channels
2. Creates separate subscription for each channel (same `google_account_id`)
3. Dashboard enqueues jobs for each subscription needing data
4. Each job fetches data for its specific channel
5. UI shows per-channel data or aggregated total (user choice)

### **Scenario: Previously Connected Account (Reconnect)**
1. OAuth callback finds existing subscriptions by `user_id + platform + channel_id`
2. Checks if scope was upgraded (basic → analytics)
3. Only resets `initial_jobs_enqueued` if new scope or no recent data
4. Updates tokens but preserves existing data
5. Dashboard skips job enqueueing if data is recent and valid

### **Scenario: Multiple Google Accounts**  
1. User connects second Google account → different `google_account_id`
2. Creates new subscriptions tagged with second account ID
3. Token refresh finds correct subscription by `google_account_id`
4. Each account's subscriptions operate independently
5. Dashboard can show data from both accounts

### **Scenario: Disconnect Account**
1. `DisconnectSubscriptionJob` uses subscription's own `refresh_token`
2. Revokes tokens with Google using correct account credentials
3. Marks subscription inactive → disappears from UI immediately
4. Background cleanup removes queued jobs for that subscription

---

## 🧪 **Testing Instructions**

### **Test 1: Single Channel Connection**
```bash
# 1. Restart your app to load the changes
overmind s -f Procfile.dev  # or foreman start -f Procfile.dev

# 2. Run the migration  
rails db:migrate

# 3. Connect a YouTube account (single channel)
```
**Expected Results:**
- OAuth completes → redirects to dashboard
- Loading overlay shows → polls job status
- Jobs complete → auto-refresh shows data
- Check logs for: `[YouTube::Auth] Token for subscription #X expires in <5min`
- Check DB: subscription has `google_account_id` populated

### **Test 2: Multi-Channel Account**  
```bash
# Connect a YouTube account that has multiple channels
```
**Expected Results:**
- Multiple subscriptions created (one per channel)
- Each subscription has same `google_account_id` but different `channel_id`  
- Dashboard shows channel selector or aggregated view
- Each channel's data is isolated

### **Test 3: Reconnect Existing Account**
```bash
# 1. Disconnect and reconnect the same YouTube account
# 2. Check logs for smart reset logic
```
**Expected Results:**
- `should_reset_jobs=false` (unless scope changed)
- No loading overlay if data exists
- Existing data preserved
- Only token/scope fields updated

### **Test 4: Multiple Google Accounts**
```bash
# 1. Connect YouTube account A
# 2. Log out, log into different Google account
# 3. Connect YouTube account B  
```
**Expected Results:**
- Two sets of subscriptions with different `google_account_id`
- Each account's data shows correctly
- Token refresh affects only the right account
- Disconnect removes only the right account's subscriptions

### **Test 5: Scope Upgrade**
```bash
# 1. Connect with basic scope (no analytics)
# 2. Reconnect with analytics scope
```
**Expected Results:**
- `scope_upgraded=true` in logs
- `should_reset_jobs=true`
- New jobs enqueued to fetch analytics data
- More detailed metrics appear

---

## 🔍 **Debug Commands**

### **Check Subscription Data:**
```ruby
# Rails console
user = User.find(YOUR_USER_ID)
user.subscriptions.active.where(platform: 'youtube').each do |sub|
  puts "Subscription ##{sub.id}:"
  puts "  Channel: #{sub.account_name} (#{sub.channel_id})"
  puts "  Google Account: #{sub.google_account_id}"
  puts "  Jobs Enqueued: #{sub.initial_jobs_enqueued}"
  puts "  Has Data: #{sub.has_recent_data?}"
  puts "  Scope: #{sub.scope}"
  puts ""
end
```

### **Check Token Refresh:**
```ruby
# Test per-subscription token refresh
subscription = Subscription.find(SUBSCRIPTION_ID)
result = YoutubeAuth.ensure_fresh_token_for(subscription)
puts "Token refresh result: #{result}"
```

### **Check Job Status:**
```bash
# Check Sidekiq jobs
curl -s http://localhost:3000/dashboard/job_status | jq
```

---

## 🚨 **Watch Out For**

### **Migration Required**
- Run `rails db:migrate` to add `google_account_id` column
- Existing subscriptions will have `google_account_id: nil` (they'll still work)

### **Backward Compatibility**  
- Old `YoutubeAuth.ensure_fresh_token(user)` still works (calls new method)
- Existing subscriptions without `google_account_id` will work normally
- Services gracefully handle missing `google_account_id`

### **Log Monitoring**
- Watch for `[YouTube::Auth] Token for subscription #X` messages
- Look for `subscription=X (channel_name)` instead of `user=X` in service logs
- Monitor `should_reset_jobs` decisions in OAuth logs

---

## 📈 **Expected Improvements**

### **Data Accuracy**
- ✅ No more cross-channel data mixing
- ✅ Accurate per-channel KPIs and charts  
- ✅ Proper multi-account separation

### **Performance**
- ✅ No unnecessary re-fetching on reconnect
- ✅ Faster OAuth completion when data exists
- ✅ Reduced API calls to Google

### **User Experience**  
- ✅ Instant disconnect (no waiting)
- ✅ Faster reconnect (preserves data)
- ✅ Multi-channel support that actually works
- ✅ Multi-Google-account support

### **System Reliability**
- ✅ No more token refresh confusion
- ✅ Proper error isolation per channel
- ✅ Clean subscription management

**Your multi-channel YouTube integration should now work flawlessly! 🎉**
