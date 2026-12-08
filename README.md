# Pi Autoresearch Extension

A full **Pi package** for bounded, benchmark-driven repository optimization. It ships both:

- a native Pi extension with commands, tools, lifecycle hooks, context injection, and safety guards;
- an Agent Skill under `skills/autoresearch/` for progressive workflow guidance.

Autoresearch helps a coding agent run controlled optimization experiments: establish a baseline, test one hypothesis, benchmark repeatedly, keep only meaningful improvements, and stop when budget, safety, or quality gates are hit.

## Architecture

![Pi Autoresearch Bounded Optimization Loop](docs/diagrams/autoresearch-loop.svg)

Each iteration follows five steps.

1. Run the benchmark, record the baseline, and snapshot the Git ref.
2. Form one hypothesis and make a single scoped change.
3. Apply the policy guards for Git state, allowed paths, shell commands, and mutations before benchmarking the change.
4. Repeat the benchmark, compare the result with the best recorded run, and check the quality gates.
5. Keep a verified improvement or revert the change, then record the outcome in the JSONL ledger.

The loop repeats until a budget, safety, or quality stop condition is reached. The Pi extension provides the commands, tools, lifecycle hooks, guards, and state. The Agent Skill guides the experiment workflow.

## Package layout

```text
pi-autoresearch/
├── package.json                         # Pi package manifest
├── extensions/autoresearch/             # Native Pi extension
│   ├── index.ts                         # Extension entrypoint
│   ├── commands.ts                      # /autoresearch command router
│   ├── tools.ts                         # LLM-callable autoresearch tools
│   ├── policy.ts                        # Git, scope, bash and mutation guards
│   ├── state.ts                         # JSONL parsing, snapshots, context injection
│   ├── loop.ts                          # Assisted/Ralph continuation policy
│   └── ui.ts                            # Status/footer/dashboard text
├── skills/autoresearch/SKILL.md         # Pi/Agent Skill entrypoint
├── references/                          # Protocol, benchmark and safety references
├── scripts/autoresearch.py              # Deterministic helper CLI
├── tests/                               # Python helper tests
└── tests-ts/                            # Extension behavior tests
```

`extension.ts` remains as a compatibility shim for older direct-extension installs.

## Install

From GitHub:

```bash
pi install git:https://github.com/GroepOnline/autoresearch-skill
```

From a local checkout:

```bash
pi install /path/to/pi-autoresearch
```

For quick one-off extension testing:

```bash
pi -e /path/to/pi-autoresearch/extensions/autoresearch/index.ts
```

For npm packaging:

```bash
npm ci
npm run validate
npm run package
pi install ./dist/groeponline-pi-autoresearch-<version>.tgz
```

Or install the published package from npm:

```bash
pi install npm:@groeponline/pi-autoresearch
```

## Pi resources

`package.json` declares the package as a Pi package:

```json
{
  "keywords": ["pi-package", "pi-extension", "pi-skill"],
  "pi": {
    "extensions": ["./extensions/autoresearch/index.ts"],
    "skills": ["./skills"]
  }
}
```

## Commands

```text
/autoresearch status
/autoresearch new <goal>
/autoresearch start [max_runs] [max_minutes]
/autoresearch ralph [max_runs] [max_minutes]
/autoresearch pause
/autoresearch resume
/autoresearch dashboard [--fullscreen]
/autoresearch validate
/autoresearch finalize [--archive]
/autoresearch quit
```

### Dashboard

The `/autoresearch dashboard` command shows a standard dashboard with performance summary and recent results. Use `--fullscreen` or `-f` for an ultra-extended 10-pane dashboard with:

- **Session Information**: Name, metric, unit, creation date, status, and momentum tracking
- **Performance Overview**: Total runs, kept/discarded/crashed counts with visual progress bars, min/max metrics
- **Success Analytics**: Success/improvement rates with progress bars, recent trend, streak tracking with emoji, consistency/volatility metrics
- **Performance Trend Chart**: ASCII line chart showing last 25 runs with visual performance trends
- **Time-Series Analysis**: Last 5/10 run averages, total improvement, improvement per run, period comparisons
- **Results History**: Enhanced table with last 15 results, status indicators, delta calculations
- **Decision Analysis**: Total/keep/discard/stop decisions, recent decision history with reasons
- **Command Reference**: Complete list of available autoresearch commands
- **Statistics Summary**: Total decisions, parse errors, ideas file presence, data quality indicators
- **System Health Status**: Overall health score with progress bar, data integrity, stability, progress indicators

### Modes

- **Assisted mode**: `/autoresearch start` starts a bounded loop with user-visible context injection and budget tracking.
- **Ralph mode**: `/autoresearch ralph` starts an autonomous naive-explorer mode for tiny, simple hypotheses. It limits diff size and stops aggressively on safety or quality failures.

## Tools exposed to Pi

| Tool                     | Purpose                                                                                                                            |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| `autoresearch_state`     | Read and validate `autoresearch.jsonl`, config, baseline, best result and run history.                                             |
| `autoresearch_metric`    | Parse `METRIC name=value direction=lower                                                                                           | higher` benchmark output and calculate summary/noise data. |
| `autoresearch_decide`    | Decide `baseline`, `keep`, `discard`, or `stop` using metric direction, effect-size threshold, noise floor and correctness result. |
| `autoresearch_dashboard` | Generate a markdown dashboard from append-only state.                                                                              |

## Runtime files created in target repositories

```text
.autoresearch/autoresearch.md
.autoresearch/autoresearch.jsonl
.autoresearch/AUTORESEARCH_STATE.json
.autoresearch/autoresearch-dashboard.md
.autoresearch/autoresearch.ideas.md
.autoresearch/worklog.md
experiments/summary-{timestamp}.md
.autoresearch/.autoresearch-off
```

These files are created in the target project, not in this package repository.

## Safety model

Autoresearch is intentionally bounded. Two different mechanisms enforce those bounds, and only the first one runs on its own.

**1. The loop stops by itself.** `evaluateContinuation` in `extensions/autoresearch/loop.ts` re-checks the following before every run and stops without asking:

- `.autoresearch/.autoresearch-off` pause sentinel;
- corrupt JSONL state (any parse error);
- missing configuration (`autoresearch.jsonl` / `autoresearch.md`); the loop re-reads the config, so a contract file that disappears mid-loop is not detected on its own;
- exhausted run budget or time budget;
- the last recorded decision has `action: "stop"` (the stop reason comes from the agent);
- five consecutive discards;
- plateau after ten runs without improvement.

**2. The tool-call guard blocks a step.** `evaluateToolCall` in `extensions/autoresearch/policy.ts` rejects the offending tool call before it runs, so the write or command never happens and the loop keeps running:

- non-isolated git context (start is blocked unless `/autoresearch new` can create an `autoresearch/*` branch);
- dirty git state outside autoresearch runtime artifacts;
- protected/off-limits path writes, and reads of root-escaping, protected, or off-limits paths via any tool's path inputs;
- destructive or non-whitelisted git and shell commands;
- `write`/`edit`/`str_replace` payloads over the diff line limit.

**3. The post-run audit stops, it does not prevent.** `evaluateWorkingTreeMutation` runs in the `agent_end` handler, after the turn's changes are already on disk. On a violation it writes the pause sentinel and ends the active loop, but it does not roll the change back and it does not block later `bash`/`write`/`edit`/`str_replace` calls. It is what catches shell-driven mutations such as `python -c`, `sed -i` or `cat > file` that bypass the tool-call guard.

**3. Signals the loop does not inspect.** `evaluateContinuation` reads only the state above; it does not look at test results, benchmark noise, or diff content. A failing test or a noisy benchmark makes `autoresearch_decide` return `discard`/`stop` with the matching outcome, but the autonomous loop keeps running until the agent records that `stop` decision in `autoresearch.jsonl`. Treat correctness and noise as agent obligations, not as an automatic gate: record the stop, or the loop continues.

## Benchmark contract

The default generated benchmark script is `./.autoresearch/autoresearch.sh`. It must print at least one parseable metric line:

```text
METRIC run_seconds=1.234 direction=lower
```

For stable decisions, use multiple samples, compare against the current best, and treat correctness as a hard guardrail.

## Helper CLI

```bash
python scripts/autoresearch.py parse-metrics benchmark.out
python scripts/autoresearch.py validate autoresearch.jsonl
python scripts/autoresearch.py decide --direction lower --samples 12.0 11.8 12.2 --best-samples 12.8 12.9 12.7
# scalar variant is threshold-only — no statistical evidence:
python scripts/autoresearch.py decide --direction lower --candidate 12.0 --best 12.8
python scripts/autoresearch.py dashboard autoresearch.jsonl --output autoresearch-dashboard.md
```

## Code Quality Benchmark

The package includes a code quality benchmark script that measures various metrics:

```bash
npm run benchmark
```

This measures:

- TypeScript compilation time
- Test execution time (Python and TypeScript)
- Code size metrics (TypeScript file count, line count)
- Test file count
- Dependency counts

All metrics are printed in `METRIC name=value direction=lower|higher` format for easy parsing and comparison.

## Autoresearch System Comparison

The package includes a comprehensive comparison benchmark that compares Pi Autoresearch with Factory.ai's Droid Autoresearch:

```bash
npm run benchmark:comparison
```

This evaluates both systems across 15 weighted criteria including:

- Core functionality (experiment loop, state management, confidence scoring, git isolation)
- Safety features (correctness guards, safety policy, scope validation)
- User experience (UI integration, commands, documentation)
- Extensibility (tool integration, custom metrics, plugin system)
- Performance (throughput, resource efficiency)

The comparison outputs:

- Overall scores for each system
- Detailed feature-by-feature comparison
- Feature analysis (advantages and ties)
- Recommendations for when to use each system
- Summary metrics in METRIC format

See [docs/comparison-methodology.md](docs/comparison-methodology.md) for detailed methodology and interpretation.

## Validate

```bash
npm ci
npm run validate
```

The validation suite runs:

- Python helper tests;
- TypeScript extension behavior tests;
- ESLint;
- TypeScript typecheck.

## Release checklist

```bash
npm ci
npm run validate
npm run package
npm publish --access public
```

Before publishing, verify the repository URL, package owner, changelog and npm permissions.

## License

MIT
