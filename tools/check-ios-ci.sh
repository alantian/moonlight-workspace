#!/usr/bin/env bash
# Merge gate for moonlight-ios on hosts that can't build iOS (Linux devboxes): instead of a local
# build, require the fork's GitHub CI to be green for the exact commit being merged.
#   tools/check-ios-ci.sh <repo-path> <feat-branch>
# Passes when the "CI" and "IPA" workflows (and "Test", if that commit has
# .github/workflows/test.yml: XCTest + XCUITest, ios-xctest) all concluded "success" for
# origin/<feat-branch>'s head commit. Waits (up to CI_WAIT_MIN minutes, default 60: the Test workflow takes ~30 min) while they are still running.
# vibe's own CI re-checks the merged result after the push. Prints "RESULT : OK|FAILED".
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
REPO="${1:?repo path}"; BR="${2:?feat branch}"
need_gh() { command -v gh >/dev/null 2>&1 || { echo "error: gh is required"; echo "RESULT : FAILED"; exit 1; }; }
need_gh
SLUG="$(git -C "$REPO" remote get-url origin | sed -E 's#^(git@github.com:|https://github.com/)##; s#\.git$##')"
SHA="$(git -C "$REPO" rev-parse "origin/$BR")" || { echo "error: origin/$BR not found"; echo "RESULT : FAILED"; exit 1; }
WFS=(CI IPA)
git -C "$REPO" cat-file -e "$SHA:.github/workflows/test.yml" 2>/dev/null && WFS+=(Test)
DEADLINE=$(( $(date +%s) + ${CI_WAIT_MIN:-60} * 60 ))
echo ">> waiting for $SLUG ${WFS[*]} on ${SHA:0:8} ($BR)"
while :; do
  ok=1; pending=0
  for wf in "${WFS[@]}"; do
    # The same commit can be built on several branches (a feat branch created from vibe re-runs vibe's
    # head, and a newer push to that branch cancels the run). A success on any branch counts; otherwise
    # report the newest run that is not "cancelled" (cancelled only if every run was cancelled).
    c="$(gh run list -R "$SLUG" --workflow "$wf" --commit "$SHA" --limit 20 --json status,conclusion --jq '
      if length == 0 then ""
      elif any(.[]; .conclusion == "success") then "completed success"
      else ((map(select(.conclusion != "cancelled")) + .)[0] | (.status + " " + (.conclusion // "")))
      end' 2>/dev/null)"
    case "$c" in
      "completed success") ;;
      completed*) echo "   $wf: ${c#completed }"; ok=0 ;;
      "") echo "   $wf: no run yet"; pending=1 ;;
      *) pending=1 ;;
    esac
  done
  if [[ $ok -eq 0 ]]; then echo "RESULT : FAILED"; exit 1; fi
  if [[ $pending -eq 0 ]]; then echo "   ${WFS[*]} green"; echo "RESULT : OK"; exit 0; fi
  if [[ $(date +%s) -ge $DEADLINE ]]; then echo "   timed out waiting for CI"; echo "RESULT : FAILED"; exit 1; fi
  sleep 30
done
