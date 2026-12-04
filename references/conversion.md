# Conversion rules

The house style is the bundled targets-r skill: `vendor/targets-r-skill/SKILL.md` and its `references/targets.md`. Read both before writing. Where they conflict with this file, this file wins.

## Steps: what becomes a Target

A **Step** is a meaningful object the scripts build: a dataset, model, summary, plot or written file. Each Step becomes one Target. A Step is not an assignment:

```r
df <- read.csv("data/sales.csv")   # ┐
df <- df[df$year > 2020, ]          # ├ Step `sales_clean` (plus a tracked input)
df$rev <- log(df$rev)               # ┘
model <- lm(rev ~ region, df)       # Step `model`
coefs <- summary(model)$coefficients  # Step `model_summary`
```

- Statements that keep modifying the same object form one Step.
- When another Step uses an object and the object is then changed again, each version is its own Step (`sales_raw`, then `sales`). Otherwise the Pipeline would contain a cycle. `read.json` lists these as `reassigned`: see `references/flow.md`, which also covers in-place files, loops that carry state and global side effects.
- A new object that something downstream uses, or that the user would want to inspect, starts a new Step.
- Name Targets as nouns that describe the content (`sales_clean`, not `df2`). Name functions as verbs (`clean_sales()`).
- The house style's "a Target should be large enough to benefit from skipping" guides how you group statements into Steps. It is never a reason to decline a Conversion: a script that is nothing but tiny Steps still becomes a Pipeline, one Target per Step.

## Code layout

- Put each Step's logic in a function in the functions folder (`R/` or `R_targets/`). Pass data in as arguments, never through globals.
- Name each functions file after the Source Script its Steps come from: `<script name>_functions.R`. For example, the Steps of `simple_chain_of_operations.R` go in `R/simple_chain_of_operations_functions.R`. A Script Sequence gets one functions file per Source Script.
- The Pipeline script (`_targets.R` or `targets_<name>.R`) holds only `library(targets)`, `library(tarchetypes)`, `tar_source("<functions folder>")`, `tar_option_set(packages = ...)` and short Target calls like `tar_target(name, fn(dep1, dep2))`. Always pass the folder to `tar_source()`, even when it's `R/`.
- **Packages:** every package the scripts attach with `library()` or `require()` goes into `tar_option_set(packages = c(...))`. Calls like `pkg::fn()` stay as they are.
- **The Pipeline script's setup** (functions defined in the scripts, sourced helpers, `options()`, `set.seed()`, `rm()`/`gc()`, `try()`, in-house packages): follow `references/setup.md`.
- **Input files:** use `tar_file_read(name, "path", read = reader(!!.x))`, which creates `name_file` and `name`. For a set of files found with `list.files()`, use `tarchetypes::tar_files_input(name, list.files(...))`, which tracks each file.
- **Stan model files** (`cmdstan_model("model.stan")`, rstan's `stan(file =)`/`stan_model()`) are inputs too: `tar_target(model_file, "model.stan", format = "file")`, passed to the function that compiles it.
- **Every file a Step reads reaches it through a file Target**, never as a path the function opens on its own. Otherwise the Pipeline can't see the file change, and the Invalidation Check reports a hidden dependency.
- **Output files:** use `tar_file(name, write_fn(value, "path"))`, where `write_fn` writes the file, creates its folder if needed, and returns the path.
- **Plots are objects first.** A Step that builds a plot returns the plot object (a ggplot, a patchwork, an htmlwidget), not the path of an image file. The Target can then be read, shown in a report, combined with other plots and compared with the script's. When the script also writes the image (`ggsave()`, `png()` + `print()`), add a separate file Target that saves the object:

  ```r
  tar_target(revenue_plot, plot_revenue(sales)),                       # the ggplot
  tar_file(revenue_png, save_plot(revenue_plot, "out/revenue.png"))    # ggsave() it, return the path
  ```

  Never make the file Target the plot's only output, as in `tar_file(revenue_plot, write_revenue_plot(sales, "out/revenue.png"))`. Map the script's plot variable to the object Target. The check compares ggplots by what they draw (each layer's data, and the labels).
  - Base graphics (`plot()`, `hist()`, `barplot()`) draw on a device and return nothing to store. Keep the file Target for them, and tell the user that the chart in ggplot2 would give a Target they can read. Don't rewrite the chart.
  - magick images point at memory outside R and can't be stored as RDS. Keep them as files.
- **Sourced helpers:** a file that only defines functions is loaded where it is, with `tar_source(c("<functions folder>", "helpers.R"))`. A helper with top-level work (reading data, setting options) is converted like any Source Script. `read.json` says which is which (`sourced_file`, `sourced_folder`).
- **Handoff Files** (`saveRDS()` in one script, `readRDS()` in a later one) become a direct dependency between Targets. Don't write the file.
- **Notebooks** (`.qmd`, `.Rmd`, `.md`, `.ipynb`): convert their code as `read.R` extracts it, and rewrite paths relative to the project. See `references/notebooks.md`.
- **Loops stay inside one function** during the Conversion, branchable or not. Branching is an Enhancement.
- **Objects that can't be stored as RDS** (torch, keras, cmdstanr fits, h2o, connections) and **web inputs** are the exception to the next rule: follow `references/setup.md` during the Conversion.
- **Leave storage formats alone.** Don't set `format =`, `tar_qs()`, `tar_parquet()` or `{crew}` during a Conversion, even though the house style suggests `format = "qs"` by default. Those are Enhancements.

## Lines to drop

These don't belong in a Pipeline. Drop each one and record it, with its file, line and reason, in the report:
- `setwd()`, `rm(list = ls())`, `install.packages()`, `View()`, `readline()`, `browser()`;
- bare console output: `print()`, `head()`, `str()`, `summary()` or a lone object name on its own line;
- `rm(x)` and `gc()` (replaced by `memory = "transient"`), `.libPaths()`, `renv::activate()`, and `knitr::opts_chunk$set()` in notebooks (see `references/setup.md`).

If a dropped line computes something a later line uses, it's a Step and stays.

## Step Map (`targetfy-map.json` or `targetfy-map_<name>.json`)

```json
{
  "targets": {"sales_clean": "df", "model": "model", "model_summary": "coefs"},
  "handoff_files": ["tmp/df.rds"],
  "redirected_files": {"data/sales.csv": "data/sales_targetfy.csv"},
  "stochastic": ["rf_fit"]
}
```

- `targets` maps each Target to the script variable holding its Step. Map a Target only if that variable still holds the Step's value **when the Script Sequence ends**. If the variable is overwritten later, leave the Target out; the check reports it as `not_compared`.
- File-tracking Targets (`name_file` from `tar_file_read()`, `tar_files_input()`) are never mapped.
- `handoff_files` lists every Handoff File, as a path relative to the project.
- `redirected_files` maps a file the scripts overwrite in place to the new path the Pipeline writes instead (`references/flow.md`). The check compares the script's version of the file with the Pipeline's file at the new path.
- `stochastic` lists the Targets you know depend on random numbers in ways the check can't see, such as a model with its own internal seed. The check finds the rest itself.
