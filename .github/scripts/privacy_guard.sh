#!/usr/bin/env bash
set -euo pipefail

failed=0
while IFS= read -r -d '' file; do
  case "$file" in
    .local-email-lab/*|.email_test_store/*|test/_probe/*|tool/email_corpus/_gen/*|\
    .claude/*|.agents/*|.codex/*|AGENTS.md|*/AGENTS.md)
      printf '%s\n' "$file"
      failed=1
      ;;
  esac
done < <(git ls-files -z)

while IFS= read -r -d '' entry; do
  if [[ "$entry" == i/crlf[[:space:]]* ]]; then
    printf '%s\n' "${entry#*$'\t'}"
    failed=1
  fi
done < <(git ls-files --eol -z)
exit "$failed"
