#!/bin/bash
# This script removes the bin/fix_credentials file from git history
# ⚠️ WARNING: This rewrites git history and requires force-push
# ⚠️ All collaborators will need to re-clone the repository

set -e

echo "🔒 Removing bin/fix_credentials from git history..."
echo "⚠️  This will rewrite git history and require a force push"
echo ""
read -p "Are you sure you want to continue? (yes/no): " confirm

if [ "$confirm" != "yes" ]; then
    echo "❌ Aborted"
    exit 1
fi

echo ""
echo "📦 Installing BFG Repo-Cleaner (if not already installed)..."
if ! command -v bfg &> /dev/null; then
    echo "Please install BFG Repo-Cleaner first:"
    echo "  brew install bfg"
    exit 1
fi

echo ""
echo "🗑️  Removing bin/fix_credentials from all commits..."
git filter-branch --force --index-filter \
  "git rm --cached --ignore-unmatch bin/fix_credentials" \
  --prune-empty --tag-name-filter cat -- --all

echo ""
echo "🧹 Cleaning up..."
rm -rf .git/refs/original/
git reflog expire --expire=now --all
git gc --prune=now --aggressive

echo ""
echo "✅ Secret removed from git history!"
echo ""
echo "📤 Next steps:"
echo "1. Force push to GitHub:"
echo "   git push origin --force --all"
echo "   git push origin --force --tags"
echo ""
echo "2. Notify all team members to re-clone the repository"
echo ""
echo "⚠️  Make sure to rotate the exposed Stripe test key in Stripe dashboard"

