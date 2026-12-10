# CircleCI autoresearch pilot

GitHub Actions remains the required CI; CircleCI is an extra benchmark lane, not a deployment gate. Keep the primary executor a disposable hosted Docker job. No company runner, privileged container, host mount, shared write token, model invocation or persistent server is required.

## Admission

1. In the existing CircleCI organization, link only this GitHub repo. Prefer the GitHub App restricted to the selected repository. Do not follow all organization repositories or use a personal access token in the pipeline.
2. Trigger the pilot branch once with boolean pipeline parameter `run_autoresearch_baseline=true`. No workflow runs by default. Keep contexts and project environment variables empty for this lane.
3. Check that the exact expected SHA, three samples, all nine correctness markers, and environment metadata are present in `autoresearch-baseline`. Record the pipeline/job URL, image, architecture, compute time and billed credits. This is a fixed baseline, not evidence that a code change improved performance.
4. Only after a green pilot and merge, add one daily trigger for `main` with that parameter and the scheduling system actor. [CircleCI schedule triggers use UTC](https://circleci.com/docs/guides/orchestrate/scheduled-pipelines/). Confirm the scheduled run once. Keep ChatGPT Automations read-only so it doesn't double the runs. Stop by pausing the CircleCI trigger, without changing GitHub checks.

## Expanding the pilot

- Benchmark candidate and baseline on the same executor/image with the same fixtures, one scoped hypothesis and a fixed time/credit budget. Fail on missing evidence, keep changes as reviewable GitHub PRs, and keep publishing/deploying entirely out of this lane. Don't promote a difference between two hosts into a speedup.
- **Sentry:** reuse the existing project and incident route only if repeated infrastructure failures need escalation. Send one deduplicated event per failure class/ref with the run link, not raw logs or an environment dump. Verify one synthetic receipt first and keep Sentry out of the pass/fail decision.
- **Cloudflare:** keep CircleCI artifacts as the initial proof store. If retention or cross-run comparison needs more, reuse an approved private Cloudflare storage/Worker route. Send only bounded, sanitized metadata keyed by repository, commit and job; verify exact readback and set retention. No public artifacts bucket or new always-on server just for the pilot.
- Add a second repo only when it has a deterministic, secretless benchmark and the first repo has a verified scheduled run. Heavy experiments need a separate executor and budget, not a change to protected CI.

Neither alerting, archive, nor scheduling is enabled by this repository file.
