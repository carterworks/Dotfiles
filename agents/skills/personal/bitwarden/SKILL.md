---
name: bitwarden
description: Fetch a login (username, password, TOTP code) from Carter's Bitwarden vault with `rbw`. Use when a task needs credentials for a site or service, or when `rbw` reports the vault is locked.
---

# Logins from Bitwarden

`rbw` reads Carter's Bitwarden vault through a background agent that holds the unlocked keys in memory and locks itself after two idle hours. Setup and the security model: `~/.config/dotfiles/docs/bitwarden.md`.

Start every shell command that runs `rbw` with `export PINENTRY_USER_DATA=batch;`. Any `rbw` command that finds the vault locked prompts for the master password, and that prompt (a desktop dialog, or a terminal prompt if your shell has a terminal) blocks your command until someone answers it; `batch` makes the prompt fail at once instead ("pinentry cancelled"), which means: go to step 1.

## 1. Make sure the vault is unlocked

`rbw unlocked` exits 0 when unlocked: go to step 2.

Locked: request the master password from Carter with the harness's secret-request tool (T3 Code: `request_secret` with `delivery: "file"`, label "Bitwarden master password", reason naming the task), then unlock in the command that receives the file:

```sh
rbw-unlock-file "$file"
```

The password reaches rbw only through that file, so it stays out of the chat, the transcript and shell history. Without a secret-request tool, ask Carter to run `rbw unlock` and wait.

`rbw-unlock-file` fails without prompting and says why:

- "wrong master password": request it once more.
- "rbw also asked for …" (a two-step code), "email address not set", or "failed to log in to bitwarden instance": this device needs Carter's one-time setup in `docs/bitwarden.md`. Stop and tell Carter.

## 2. Find the entry

```sh
export PINENTRY_USER_DATA=batch
rbw search chase --fields name,user,folder   # matches name, user, URI, notes and custom fields, any case
rbw list --fields name,user,folder           # everything
```

Names, usernames and folders are safe to print. When several entries match, pick by `user` or `--folder`, or ask Carter which one.

## 3. Use the credential

Pass every secret value straight into the command that consumes it, by command substitution, so it never lands in tool output:

```sh
export PINENTRY_USER_DATA=batch
user="$(rbw get --field username 'Chase')"          # printing the username is fine
agent-browser fill '#password' "$(rbw get 'Chase' "$user")"
agent-browser fill '#otp' "$(rbw code 'Chase')"
```

- `rbw get NAME [USER]` prints the password; `--field username|totp|notes|<custom field>` prints one field; `rbw get --list-fields NAME` names the fields; `NAME` can also be a URI (`rbw get https://chase.com`).
- `rbw code NAME` prints the current TOTP code.
- `--full` and `--raw` print every field, password included; read `--raw` only through a `jq` filter that selects a non-secret field.
- An entry with master-password re-prompt turned on asks for the password again on every read; under `batch` that read fails. Ask Carter to read it or to turn re-prompt off for that entry.

When the only way to enter a password is to write the value into a tool call or a message (an MCP browser script, a form you would type into by hand), hand the login to Carter instead (the browser's handoff, or ask Carter to sign in) and continue once they have.

If a site rejects the vault's password, run `rbw sync` once (the agent syncs hourly) and retry before reporting it.
