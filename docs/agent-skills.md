# Agent skills

Home Manager installs the same skills for Claude Code, OpenCode and Copilot CLI
on both workstations. `nix/modules/home/agent-skills.nix` holds where they go
and their sources: `agents/skills/personal/` and `agents/skills/generated/` as
live links, [tstack](https://github.com/t3dotgg/tstack),
[Matt Pocock's skills](https://github.com/mattpocock/skills),
[Baku](https://github.com/anomalyco/baku),
[Modern Web Guidance](https://developer.chrome.com/docs/modern-web-guidance)
and [animations.dev](https://animations.dev), each from its package file in
`nix/packages/`.

The nightly bumps all of them except animations.dev. Upstream skill text is
not committed, so an update shows up as a `flake.lock` or version change, not
as a diff of the text.

Pocock's `code-review`, `prototype` and `research` are installed as
`mp-code-review`, `mp-prototype` and `mp-research`, and animations.dev's
`prototype` as `ad-prototype`, because Claude Code's built-in `/code-review`
and `/prototype` and Copilot's `/research` would hide them.

## animations.dev

The skills are paid content and the repository is public, so they never go
into Git, the Nix store or the binary cache. Activation fetches them with
`ANIMATIONS_DEV_TOKEN` (fnox provider `workstations`) through
`agents/animations-dev/sync.py` into
`~/.local/state/agent-skills/animations-dev/current/` during `./install`. When
the account offers a skill the module does not link, the sync lists it; add it
to `animationsDev.skills` in `nix/modules/home/agent-skills.nix`.

Upstream's installer, `npx @animationsdev/install --token=…`, sends the token
over plain http before the redirect to https, so do not use it.

## Add a skill

- Your own: add a folder with a `SKILL.md` under `agents/skills/personal/`.
  Its link appears after `./install` once Git tracks it.
  `nix/tests/repo-lint.py` checks that its frontmatter `name` matches the
  folder and that it has a `description`.
- From tstack or Pocock: add its folder to the list in the package file.
- From another repository: add a flake input with `flake = false`, copy one of
  the package files, add the package to `nix/packages/overlay.nix` and to
  `sources` in the module.
