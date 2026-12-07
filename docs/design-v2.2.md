# targetfy v2.2: design draft, coarser Targets

Status: draft, not implemented.

v1 to v2.1 use one fixed rule: one Target per Step (`references/conversion.md`). A script with many small Steps becomes a Pipeline with many small Targets. v2.2 lets the user ask for fewer Targets after a Conversion ("make it about 6 Targets", "merge the cleaning steps") while the Pipeline still produces the same results as the scripts.

Only coarser. Finer Targets (splitting a Step) stay out of scope: they need the model to cut code inside a Step, which is a different problem.

## The open question from v1, and its answer

v1 asked how the Step Map and the Equivalence Check cope when one Target covers several Steps. The answer: **only allow merges where the check needs no change.**

A **Merge** collapses a set of Targets into one Target that returns the value of its last Step. The absorbed Steps are computed inside it and never stored. A Merge is allowed only when:

1. **Single exit.** Only the last Step's value is used outside the group. An absorbed Step has no consumer outside the group, and isn't a leaf (a final output with no consumer), or that output would disappear from the Pipeline.
2. **Convex.** No path leaves the group and comes back into it. Otherwise the merged Target depends on itself, and the graph has a cycle.
3. **Plain Targets only.** File Targets (`tar_file_read()`, `tar_file()`, `tar_files_input()`), branched Targets, render Targets and Targets with their own `format` or cue are never absorbed. They can be the group's last Step only if they're plain Targets.

With these rules, the merged Target maps in the Step Map to the last Step's variable, as any Target does now. The absorbed Targets leave the map. `check.R` already handles both: the comparison and the Invalidation Check loop over the mapped Targets only, so the merged Target is compared on its final value, and a hidden dependency inside the group still shows up as a mapped Target that didn't rerun.

What's lost is visible and reported: the absorbed Steps' values can't be inspected with `tar_read()`, and changing any input of the group reruns the whole group.

A Merge that breaks rule 1 would need the merged Target to return a named list, with downstream Targets reading `group$model`. That changes the Pipeline's style and the Step Map format, so v2.2 refuses it and tells the user which Step blocks it.

## Choosing what to merge: `scripts/regroup.R`

The model shouldn't decide by eye whether a group is convex. A deterministic helper reads the built Pipeline and proposes or validates Merges:

```
<Rscript> <skill folder>/scripts/regroup.R --project <project> \
        [--pipeline targets_<name>.R] (--target-count N | --groups groups.json) \
        --out <temp folder>/regroup.json
```

- **Graph:** `tar_network(targets_only = TRUE)` gives the edges. Target kinds come from the Static Check's manifest.
- **`--target-count N`:** repeatedly merges a Target into its only consumer when the rules allow it, cheapest first. Cost is `seconds` from `tar_meta()`, which the Equivalence Check's build already recorded. That follows the house style: a Target that takes no time gains least from being skipped. It stops at N, or when no Merge is allowed, and says how close it got.
- **`--groups`:** the user named the groups (`{"model_stage": ["model", "model_summary"]}`). Each is checked against the rules. A rejected group names the rule and the Target that breaks it.
- **Output:** the accepted groups, each with its last Step, and the rejected ones with their reasons.

## Rewriting the Generated Files

- **Functions:** keep each Step's function. The merged Target gets a wrapper in the same functions file that calls them in order:
  ```r
  model_stage <- function(sales_clean) {
    model <- fit_model(sales_clean)
    summarise_model(model)
  }
  ```
  The Step code is unchanged, so the Merge can't alter what the code does, and undoing it means deleting the wrapper.
- **Pipeline script:** the group's `tar_target()` calls become one, named after the group (`tar_target(model_stage, model_stage(sales_clean))`).
- **Step Map:** the merged Target maps to the last Step's variable. Absorbed Targets are removed. A new field records the Merge for the report and for undoing it:
  ```json
  "merged": {"model_stage": ["model", "model_summary"]}
  ```
  `check.R` ignores this field.
- These are Generated Files, so editing them is within the guardrail.

## Flow

Regrouping happens after a Conversion has been checked, never during it:

1. Convert at Step granularity and run the check as now. That's the baseline, and it gives the timings.
2. The user asks for fewer Targets. This can also be part of the first request: then step 2 follows step 1 directly.
3. Run `regroup.R`, show the proposed groups (or the rejected ones), and apply them once the user agrees.
4. Run the same check again. A failure here means the rewrite is wrong, because the Step code didn't change: fix the wrapper or the Pipeline script, and keep the 3-run limit.
5. Add a "Merged Targets" section to the Conversion Report: the groups, the Step values no longer stored, and the check result.

Doing it after a fine-grained check means the user pays for two check runs. In exchange, the baseline is verified on its own, timings are real rather than guessed, and a failure after regrouping points at the regrouping.

## Tests

- A fixture `regroup`: a chain of cheap Steps, one Step used by two consumers (can't be absorbed), one leaf plot (can't be absorbed), one file input. `--target-count 3` merges the chain and leaves the rest; the check is `equivalent`, and the Invalidation Check still passes for the file input.
- Rejections: a non-convex group (cycle), a group absorbing a leaf, a group absorbing a file Target.
- The `realworld` fixture at `--target-count` half its current Target count: still `equivalent`.

## Open questions

- Should a Merge be offered as an Enhancement in step 6 when the Pipeline has many very fast Targets (say, under 0.1 s each), or only when the user asks?
- Undoing a Merge from the `merged` field: worth a `--split` option in `regroup.R`, or is "delete the wrapper" enough?
