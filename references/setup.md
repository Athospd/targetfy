# The Pipeline script's setup: `tar_source()`, `tar_option_set()` and what comes before `list()`

Some of a script's code isn't a Step: it defines functions, loads helpers, or changes the session for the code after it. In a Pipeline it belongs in the setup, the part of the Pipeline script above `list(...)`. `read.json` finds it: `script_function`, `sourced_file` and `sourced_folder` findings, plus `pipeline_setup` findings, each with a `setup` kind and usually a `suggest`ed line. Record each one in the report's **Script flow** section.

The setup is written in this order:

```r
library(targets)
library(tarchetypes)
pkgload::load_all("mypkg", quiet = TRUE)          # dev_package only

tar_source(c("R", "helpers.R", "utils"))          # functions
tar_option_set(
  packages = c("dplyr", "mypkg"),
  imports = "mypkg",                              # local or dev package, if the user agrees
  seed = 42,                                      # top-level set.seed(42)
  memory = "transient", garbage_collection = TRUE # rm()/gc() between Steps
)
options(contrasts = c("contr.sum", "contr.poly")) # global_options

list(...)
```

## Functions: `tar_source()`

| Finding | What to do |
|---|---|
| `script_function`: `f <- function(...)` in a Source Script | Copy it verbatim into `<script>_functions.R`, and have Steps call it. Don't rewrite it. targets tracks its body, so an edit reruns the Targets that use it. |
| `sourced_file` with `functions_only: true` | Load it where it is: add its path to `tar_source()`. Don't copy it, so the user's edits to it still count. |
| `sourced_file` with `functions_only: false` (it reads data, sets options, computes) | Convert it like a Source Script: its functions go into `<file>_functions.R`, and its work becomes Targets. Never `tar_source()` it, since its work would run every time the Pipeline script is read. Ask the user where it sits in the Script Sequence (`references/unresolved-objects.md`, option a). |
| `sourced_folder`: `lapply(list.files("utils", ...), source)`, or a `for` loop | Every file only defines functions: add the folder to `tar_source()`. Otherwise, add the function-only files one by one, and treat the others as above. |

`tar_source()` loads every `.R` file in a folder, so never add a folder that also holds Source Scripts.

## Session changes

| `setup` | What to do |
|---|---|
| `global_options`: `options()`, `Sys.setenv()`, `Sys.setlocale()` | Put the line in the Pipeline script after `tar_option_set()`, before `list()`. targets runs the Targets in the session that reads the Pipeline script, so the setting holds. If the parallel-workers Enhancement is added later, workers don't read those lines: wrap the Target list in `tarchetypes::tar_hook_before(hook = <the line>, list(...))` too. |
| `seed`, at top level: `set.seed(42)` | Set `tar_option_set(seed = 42)`. targets gives each Target its own stream derived from it, so random results are reproducible, but they differ from the script's and are compared by structure. If the `set.seed()` sits right before the only random Step, with nothing random in between, put `set.seed(42)` at the top of that Step's function instead: the value then matches the script exactly. |
| `seed`, inside other code | Keep it in the same function as the draws it governs. |
| `memory`: `rm(x)`, `gc()` | Drop the lines (list them under "Lines left out"), and set `memory = "transient", garbage_collection = TRUE`. `rm(list = ls())` is still dropped as before, with nothing added. |
| `tolerated_error`: a whole statement wrapped in `try()`/`tryCatch()` | If it returns a fallback value (`x <- tryCatch(f(), error = function(e) NA)`), keep the `tryCatch()` inside the function. If the script simply carries on without the result (`try(x <- f())`), give that Target `error = "null"`. The check reports it under `tolerated_errors`, not as a failure. Don't set `error = "null"` or `"continue"` for the whole Pipeline. |
| `environment_setup`: `.libPaths()`, `renv::activate()`, `source("renv/activate.R")` | Not part of the analysis: the library belongs in the project's `.Rprofile`, where renv puts it. Drop the line and list it. If `.Rprofile` doesn't set it up, tell the user that the Pipeline expects the same library. |

## Packages: `packages` and `imports`

- `packages`: every package the scripts attach with `library()` or `require()`. A package used only as `pkg::fn()` or behind `requireNamespace()` isn't attached, so it stays out.
- `imports` makes targets track a package's functions as if they were the project's own: editing one reruns the Targets that use it. It's useful only for packages the user writes.
  - `local_package` (installed from local source, with no repository or remote): ask the user whether to add `imports = "<pkg>"`, and recommend it.
  - `dev_package` (`pkgload::load_all("mypkg")` / `devtools::load_all()`): put `pkgload::load_all("<path>", quiet = TRUE)` at the top of the Pipeline script, and set `imports = "<package name>"` (the `Package:` field of its `DESCRIPTION`, not the folder). Don't add it to `packages`, because it isn't installed.
- `format`: never during a Conversion. When the storage-format Enhancement applies the same format to most Targets, set it once as `tar_option_set(format = "qs")` instead of per Target (`references/enhancements.md`).

## Objects that can't be stored as RDS, and inputs outside the project

targets stores each Target with `saveRDS()` by default. Some objects only point at memory outside R, so they break after storing. These rules apply **during the Conversion**, an exception to "leave storage formats alone", because without them the Pipeline is wrong rather than slow. `read.json` lists them as `unsaveable_object` and `hidden_input` with `input: "url"`.

| Finding | What to do |
|---|---|
| `torch` (`torch`, `luz`) | give each Target holding a model or tensor the format below |
| `keras` (`keras`, `keras3`, `tensorflow`) | the `keras_format` below |
| `cmdstanr` | in the function that fits, call `fit$draws()` and `try(fit$sampler_diagnostics(), silent = TRUE)` before returning `fit` (below); track the `.stan` file with a `format = "file"` Target |
| `h2o` | save the model with `h2o.saveModel()` inside the function, and return the path from a `format = "file"` Target |
| `xgboost` | RDS works, but may not load in another xgboost version: mention it, and offer a `tar_format()` using `xgb.save.raw()` / `xgb.load.raw()` |
| `rJava` | keep the Java objects inside one function; return plain R values |
| `connection` (`dbConnect()`, `spark_connect()`) | never a Target: open it inside each function that needs it, `on.exit(DBI::dbDisconnect(con))`, and return the query result |
| `url` (`read.csv("https://...")`) | `tar_target(sales_url, "https://...", format = "url")`, and read from it: `tar_target(sales, read.csv(sales_url))`. targets reruns when the server reports a new ETag or modification time |
| `url` (`download.file(url, "data/z.zip")`) | `tarchetypes::tar_download(z_zip, urls = "https://...", paths = "data/z.zip")`, which tracks both the URL and the downloaded file |

The `torch` format, from the `tar_format()` documentation:

```r
torch_format <- tar_format(
  read = function(path) torch::torch_load(path),
  write = function(object, path) torch::torch_save(obj = object, path = path),
  marshal = function(object) {
    con <- rawConnection(raw(), open = "wr")
    on.exit(close(con))
    torch::torch_save(object, con)
    rawConnectionValue(con)
  },
  unmarshal = function(object) {
    con <- rawConnection(object, open = "r")
    on.exit(close(con))
    torch::torch_load(con)
  }
)
tar_target(net, train_net(data), format = torch_format)
```

keras3 only saves to a path ending in `.keras`, and the store's paths have no extension, so `keras_format` goes through a temporary file:

```r
keras_format <- tar_format(
  read = function(path) {
    tmp <- paste0(tempfile(), ".keras")
    file.copy(path, tmp)
    keras3::load_model(tmp)
  },
  write = function(object, path) {
    tmp <- paste0(tempfile(), ".keras")
    keras3::save_model(object, tmp)
    file.rename(tmp, path)
  }
)
tar_target(net, train_net(pts), format = keras_format)
```

A cmdstanr fit reads its draws from CSV files in the session's temporary folder, which are gone once `tar_make()` ends. Read them into the fit before it's stored, as stantargets does:

```r
fit_model <- function(model_file, obs) {
  mod <- cmdstanr::cmdstan_model(model_file)
  fit <- mod$sample(data = list(N = nrow(obs), x = obs$x, y = obs$y), seed = 42)
  # The draws live in temporary CSV files: read them in so they're stored with the fit.
  fit$draws()
  try(fit$sampler_diagnostics(), silent = TRUE)
  fit
}
list(
  tar_target(model_file, "model.stan", format = "file"),
  tar_target(fit, fit_model(model_file, obs))
)
```

Keep the script's `seed` in `$sample()`: with the same seed, CmdStan gives the same draws, so the fit matches exactly. Without these two calls, the build passes, but the stored fit fails as soon as it's read back in another session, and the check reports it: "The stored cmdstanr fit can't be read back". rstan fits (`stanfit`) hold their draws in memory and need nothing. The Invalidation Check changes a `.stan` file by adding a comment: the Targets built from it must rerun, though no result changes.

Define `torch_format` or `keras_format` in the Pipeline script, above `list()`. Without it, the Pipeline can still pass while the model stays in memory, then fail ("external pointer is not valid" for torch, "object is from previous session and is now invalid" for keras) as soon as a Target reads the model back from the store: on the next run, or with `memory = "transient"`. The Invalidation Check can't change a URL: it lists web inputs under `invalidation.web_inputs`, and the report says they're untested. A `format = "url"` Target is up to date right after the build as long as the server's ETag or modification time is unchanged.
