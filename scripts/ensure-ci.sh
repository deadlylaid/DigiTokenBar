#!/usr/bin/env bash
# Make sure GitHub Actions' CI runs for a commit pushed to main.
#
# Why: ci.yml runs on every push to main, but from 2026-11-23 to 2026-11-29 no push to main started a run
# (the release script's pushes, and pushes of main together with work branches). Runs started by hand and
# pushes of other branches did run; the cause is on GitHub's side and was not found
# (docs/reference/defect-log.md). So after pushing main, check for the commit's run and start one by hand
# when none shows up.
#
# Usage: scripts/ensure-ci.sh [sha]   (default: HEAD). Waits up to PTB_CI_WAIT seconds (default 60).
set -euo pipefail
REPO="${PTB_REPO:-deadlylaid/DigiTokenBar}"
SHA="$(git rev-parse "${1:-HEAD}")"
WAIT="${PTB_CI_WAIT:-60}"
command -v gh >/dev/null || { echo "  ⚠ gh 가 없어 CI 실행을 확인하지 못했습니다 ($SHA)"; exit 0; }
runs() { gh run list --repo "$REPO" --workflow CI --commit "$SHA" --json databaseId --jq 'length' 2>/dev/null || echo 0; }
for ((t = 0; t < WAIT; t += 10)); do
  if [[ "$(runs)" -gt 0 ]]; then echo "  ✓ CI 가 ${SHA:0:7} 에서 돌고 있어요"; exit 0; fi
  sleep 10
done
echo "  ⚠ ${SHA:0:7} 푸시로 CI 가 시작되지 않아 손으로 시작합니다"
gh workflow run CI --repo "$REPO" --ref main
sleep 8
if [[ "$(runs)" -gt 0 ]]; then echo "  ✓ CI 를 손으로 시작했어요 (${SHA:0:7})"; else echo "  ⚠ CI 가 아직 보이지 않아요. Actions 탭을 확인하세요."; fi
