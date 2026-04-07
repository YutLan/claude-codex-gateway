# Contributing

Thanks for improving `codex-claude-proxy`.

## Development Guidelines

- Keep machine-specific paths, user settings, and generated logs out of the repository
- Prefer changing repo-owned scripts and docs instead of patching third-party packages in place
- Keep the public gateway bound to localhost unless the change explicitly adds real security controls
- Reuse the example config files in `examples/` when updating documented defaults

## Before Opening A PR

Please verify these paths still work:

```bash
cd codex-claude-proxy
./use-with-claude-code.sh -p "Reply with exactly OK" --output-format json
```

```bash
curl -sS -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{"model":"gpt-5.3-codex","max_tokens":32,"messages":[{"role":"user","content":"Reply with exactly OK"}]}'
```

If your change touches model mapping, update all relevant surfaces:

- `use-with-claude-code.sh`
- files in `examples/`
- `README.md`
- `tutorial.md`
- `tutorial-for-llms.md`

## Commit Style

- Keep commits focused
- Prefer descriptive commit messages
- Do not commit generated logs, local editor state, LaunchAgent output, or private config files
