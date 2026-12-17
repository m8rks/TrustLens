#!/bin/bash
# Rebuilds the NHS data on this Mac and uploads it to GitHub if it changed.
# Run by the LaunchAgent com.m8rks.trustlens-data on the 15th and 25th of each month.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export GIT_TERMINAL_PROMPT=0
REPO="$HOME/Documents/TrustLens-repo"
LOG="$HOME/Library/Logs/TrustLens-data.log"

main() {
  set -e
  cd "$REPO"
  echo "=== Refresh started"
  git pull --rebase
  /usr/bin/python3 pipeline/nhs_pipeline.py --out data --months 13
  git add data
  if git diff --cached --quiet; then
    echo "No data changes"
  else
    git commit -m "Update NHS data $(date +%Y-%m-%d)"
    git pull --rebase
    git push origin main
    echo "Pushed new data"
  fi
  echo "=== Refresh finished"
}

main 2>&1 | while IFS= read -r line; do
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$line"
done >> "$LOG"
exit "${PIPESTATUS[0]}"
