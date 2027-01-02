# Map the audit scope

Use Python 3.11+ from outside the target. Resolve `<skill-base-dir>` from this skill's location. Choose fresh output names in external scratch.

```sh
python3 -EsB "<skill-base-dir>/scripts/scan.py" --repo "<root>" --target "." \
  --json-out "<scratch>/scan.json" --md-out "<scratch>/scan.md"
```

Inputs are relative to the root. Use a file or directory for `--target`. Label tests with `--tests PATH` and add outside callers with repeated `--extra-scan PATH`. Overlapping files are read once. With `--exclude PATTERN`, a name or glob matches at any depth. Include a slash to match from the repository root. Inspect the JSON for exact paths and skipped files. The walk omits symlinks, common caches, dependency directories and VCS metadata. It does not apply Git ignore rules.

The map inventories text across languages. Use native project evidence for meaning. Verify unresolved links in the layout where the document runs. Environment names are literal matches with prefixes inferred from declarations or supplied by `--env-prefix`. Use `--legacy-pattern REGEX` for retired names and `--max-lines N` only for an existing project limit.

For Python the map traces explicit imports using local paths and inferred source roots. Inspect `source_roots` and `unresolved_imports` in the JSON before relying on the graph. Pass each known root as `--entrypoint FILE` for reachability, which includes deferred imports. Check dynamic loaders, registries and public consumers before calling anything unused. A cycle alone proves no runtime failure. The ty count measures override membership with an error rule. Check the actual invocation and exclusions before treating it as enforcement.
