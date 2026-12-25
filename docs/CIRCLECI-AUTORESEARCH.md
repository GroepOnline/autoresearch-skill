# CircleCI autoresearch pilot

GitHub Actions remains the required CI; CircleCI is an extra benchmark lane, not a deployment gate. Keep the primary executor a disposable hosted Docker job. No company runner, privileged container, host mount, shared write token, model invocation or persistent server is required.

## Admission

1. In the existing CircleCI organization, link only this GitHub repo. This pilot requires a GitHub App pipeline (project slug starts `circleci/`), restricted to the selected repository. Verify that both configuration and checkout point to `GroepOnline/autoresearch-skill`; don't change the organization's OAuth integration if the App project is unavailable. Do not follow all organization repositories or use a personal access token in the pipeline.
2. Select `ci/circleci-autoresearch-baseline` for both configuration and checkout, then trigger once with boolean pipeline parameter `run_autoresearch_baseline=true`. No workflow runs by default. Keep contexts and project environment variables empty for this lane.
3. Check `revision.txt`: CircleCI's configuration SHA, expected checkout SHA and actual `HEAD` must all equal the intended commit. Then check `install.txt`, `result.txt` (three passing samples), the nine green correctness markers, each of the three timings (tsc_compile_ms, test_execution_ms, test_ts_execution_ms) in all three samples, and environment metadata in `autoresearch-baseline`. Record the pipeline/job URL, image, architecture, compute time and billed credits. This is a fixed baseline, not evidence that a code change improved performance.
4. Only after a green pilot and merge, add one daily trigger for `main` with that parameter and the scheduling system actor. [CircleCI schedule triggers use UTC](https://circleci.com/docs/guides/orchestrate/schedule-triggers/). Use `main` for both config and checkout; confirm the first scheduled run and its credits, allowing up to ten minutes of scheduling offset. Keep ChatGPT Automations read-only so it doesn't double the runs. Stop by pausing the CircleCI trigger, without changing GitHub checks.

If checkout fails before the verification step (for example `Repository not found`), classify it as project/repository access and stop. Check that the selected installation can read the checkout repo and branch before retrying. Do not retry unchanged or widen access. If the SHA check fails, installation and the benchmark must not run.

Installation has a four-minute wall-clock limit; the three benchmark samples share eight minutes (plus short termination grace). Artifacts contain statuses and allowlisted numeric metrics, not raw test or package-manager output. Run `bash .circleci/benchmark-baseline.test.sh` for synthetic pass, failed correctness, duplicate marker, command failure, missing timing (including in a later sample), malformed timing and duplicate timing checks. A passing sample requires all three green correctness markers and all three valid timings exactly once. The Docker executor pins the verified Node image index digest; this does not count as a run.

## Expanding the pilot

- Benchmark candidate and baseline on the same executor/image with the same fixtures, one scoped hypothesis and a fixed time/credit budget. Fail on missing evidence, keep changes as reviewable GitHub PRs, and keep publishing/deploying entirely out of this lane. Don't promote a difference between two hosts into a speedup.
- **Sentry:** reuse the existing project and incident route only if repeated infrastructure failures need escalation. Send one deduplicated event per failure class/ref with the run link, not raw logs or an environment dump. Verify one synthetic receipt first and keep Sentry out of the pass/fail decision.
- **Cloudflare:** keep CircleCI artifacts as the initial proof store. If retention or cross-run comparison needs more, reuse an approved private Cloudflare storage/Worker route. Send only bounded, sanitized metadata keyed by repository, commit and job; verify exact readback and set retention. No public artifacts bucket or new always-on server just for the pilot.
- Add a second repo only when it has a deterministic, secretless benchmark and the first repo has a verified scheduled run. Heavy experiments need a separate executor and budget, not a change to protected CI.

Neither alerting, archive, nor scheduling is enabled by this repository file.
