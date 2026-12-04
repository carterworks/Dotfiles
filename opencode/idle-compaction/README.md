# Idle compaction

An OpenCode V2 server plugin that compacts large idle conversations on a per-model
schedule. The goal is to summarize while the prompt cache is still warm, reducing
uncached input when you return; it does not preserve the old cache indefinitely.

Only `github-copilot` is supported. OpenCode Go and other providers are untouched.
Requires OpenCode 2.2.5 or later; the `experimental.idle` hook is experimental.

## Enabling it

Home Manager links this directory to `~/.config/opencode/idle-compaction`,
outside `plugins/` so helper and test files are not discovered as plugins. The
global config, `opencode/opencode.jsonc`, does not load it at present; TODO.md
tracks re-enabling it. To load it, add to `plugins`:

```jsonc
{ "package": "./idle-compaction", "options": { "logLevel": "info" } }
```

`copilot.js` holds the default timers, thresholds and option precedence;
`index.js` and `scheduler.js` the safeguards; `logger.js` the log levels. T3
discards its child server's console output after startup, so diagnose T3
sessions from `~/.local/share/opencode/log/idle-compaction.log`. Admission is
not completion: OpenCode's `session.compaction.ended` /
`session.compaction.failed` events show the result.

## Cache expiry

Copilot inference responses do **not** have a verified expiry contract here.
Cache usage proves a previous cache hit/write, not future availability. Neither
configured timers nor model metadata guarantees a hit: routing, eviction, changed
prefixes, and proxy behavior can cause earlier misses. The plugin does not change
provider cache retention settings or parse/store raw response bodies.

Add a source/rationale comment whenever changing a model timer. The 54m GPT policy
is user-selected, inspired by Claude Code's one-hour cache schedule; it **exceeds
OpenAI's documented 30m minimum** and does not establish that Copilot stays warm
that long. The 3m Claude policy leaves two minutes within Anthropic's default 5m
lifetime, whose applicability through Copilot is also unverified. Catalog cache
TTLs do not override these timers or configure provider retention.

## Background compaction and prefix reuse

OpenCode's normal summary request keeps the system instructions, tool definitions,
and conversation prefix, then appends the summary instruction. That allows cache
reuse when the provider supports it; oversized-request fallback, other plugins,
and provider behavior can still break the match. Keeping the same summary model
is necessary but not proof of a hit. Validate real summary cache-read counts.

OpenCode's experimental background engine uses the same summary path, holding the
result until compaction is due. A queued `session.compact()` can consume a valid
held summary, avoiding another model request. However, the public API exposes no
prepare/hold/apply methods: this plugin cannot start background preparation at an
idle deadline or wait until a cold-cache return to apply the result. Without a
held summary it requests ordinary compaction, which applies once completed.

We leave `experimental.background_compaction` unchanged: enabling that global flag
would also affect Go and other providers. If enabled separately, OpenCode can
prepare summaries near its context threshold and the plugin's queued request can
reuse them. This is not guaranteed for conversations far below that threshold.

## Tests

The `opencode-plugins` flake check runs `node --test *.test.js` here; locally,
`node --test opencode/idle-compaction/*.test.js` with Node 24 or later.

References: [server plugins](https://opencode.ai/v2/docs/build/plugins/server),
[compaction](https://opencode.ai/v2/docs/compaction).
