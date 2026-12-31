---
name: notify
description: Push a notification to Carter's phone through Carter's own ntfy server. Use when Carter asks to be notified, pinged, or alerted, such as "tell me when it's done", or when unattended work is blocked on Carter.
---

# Notify Carter with ntfy

```sh
curl -fsS -m 15 --retry 2 https://ntfy.dropbear-tortoise.ts.net/agents \
  -H 'Title: dotfiles: CI failed on #85' \
  -H 'Priority: default' \
  -H 'Tags: x' \
  -H 'Click: https://github.com/carterworks/dotfiles/pull/85' \
  --data-raw 'The eltoro build cannot fetch its flake input. Should I rotate the deploy key?'
```

Sent means `curl` exits 0 and prints JSON with an `id`. On any other result, tell Carter in your reply that the notification failed, with the error. The server is on the tailnet only, so a sandbox without Tailscale cannot reach it.

Send one notification per outcome: finished, failed, or blocked. It is read on a lock screen, away from this conversation, so it stands alone and holds no secrets:

- **Title**: the project, then the outcome.
- **Body**: the result, or the exact decision you need. Plain text under 4,000 bytes; ntfy turns anything longer into an attached file.
- **Priority**: `default`. Use `high` when work is stopped until Carter answers, and `urgent` only for ongoing damage, such as data loss.
- **Tags**: `white_check_mark` for finished, `x` for failed, `question` for blocked.
- **Click**: the page to open, such as a pull request. Omit the header when there is none.

To attach a file, such as a screenshot, replace `--data-raw` with `-T shot.png -H 'Filename: shot.png' -H 'Message: <body>'`, with line breaks in the body written as `\n`. Attachments last 3 hours, up to 15 MB.

Publishing needs no login; reading does. Replies do not come back through ntfy, so ask your question in the conversation too.
