fixtures <- normalizePath(test_path("..", "fixtures"), winslash = "/")
check_script <- normalizePath(test_path("..", "..", "scripts", "check.R"),
                              winslash = "/")
check_env <- new.env()
sys.source(check_script, envir = check_env)

run_fixture <- function(name, scripts, ...) {
  dir <- file.path(fixtures, name)
  map <- jsonlite::read_json(file.path(dir, "project", "targetfy-map.json"),
                             simplifyVector = FALSE)
  check_env$targetfy_check(file.path(dir, "project"), scripts, map, ...)
}

target_result <- function(res, name) {
  Filter(function(t) t$target == name, res$targets)[[1]]
}

test_that("an equivalent Conversion passes, model calls and setwd included", {
  res <- run_fixture("sales", "analysis.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "model")$result, "match")
  expect_equal(target_result(res, "sales")$result, "not_compared")
  expect_equal(res$files[[1]]$result, "match")
})

test_that("the source project is never modified", {
  project <- file.path(fixtures, "sales", "project")
  before <- check_env$file_hashes(project)
  run_fixture("sales", "analysis.R")
  expect_identical(check_env$file_hashes(project), before)
  expect_false(dir.exists(file.path(project, "_targets")))
  expect_false(dir.exists(file.path(project, "out")))
})

test_that("a wrong filter is caught as a mismatch", {
  res <- run_fixture("sales_bug", "analysis.R")
  expect_equal(res$status, "not_equivalent")
  clean <- target_result(res, "sales_clean")
  expect_equal(clean$result, "mismatch")
  expect_false(clean$stochastic)
  expect_equal(res$files[[1]]$result, "mismatch")
})

test_that("visible random calls make Targets stochastic, compared by structure", {
  res <- run_fixture("stochastic", "simulate.R")
  expect_equal(res$status, "equivalent")
  x <- target_result(res, "x")
  expect_true(x$stochastic)
  expect_match(x$stochastic_reason, "rnorm")
  expect_equal(x$result, "structure_match")
  m <- target_result(res, "m")
  expect_equal(m$stochastic_reason, "value changes with the seed")
})

test_that("hidden randomness is found by rebuilding with a new seed", {
  res <- run_fixture("stochastic_hidden", "simulate.R")
  x <- target_result(res, "x")
  expect_equal(x$stochastic_reason, "value changes with the seed")
  expect_equal(x$result, "structure_match")
  expect_equal(res$status, "equivalent")
})

test_that("Handoff Files are excluded and Script Sequences run in order", {
  res <- run_fixture("handoff", c("01_load.R", "02_total.R"))
  expect_equal(res$status, "equivalent")
  results <- setNames(vapply(res$files, `[[`, "", "result"),
                      vapply(res$files, `[[`, "", "file"))
  expect_equal(results[["tmp/df.rds"]], "handoff")
  expect_equal(results[["out/totals.csv"]], "match")
})

test_that("scripts that fail on their own fall back to the Static Check", {
  res <- run_fixture("unresolved", "script.R")
  expect_equal(res$status, "static_pass")
  expect_equal(res$equivalence, "unverified")
  expect_equal(res$script_failure$script, "script.R")
  expect_equal(res$script_failure$line, 3)
  expect_match(res$script_failure$message, "model_data")
  after <- vapply(res$targets, `[[`, NA, "after_failure")
  names(after) <- vapply(res$targets, `[[`, "", "target")
  expect_equal(after[c("a", "b", "y")], c(a = FALSE, b = FALSE, y = TRUE))
})

test_that("static mode never runs anything and marks Equivalence unverified", {
  res <- run_fixture("sales", "analysis.R", mode = "static")
  expect_equal(res$status, "static_pass")
  expect_equal(res$equivalence, "unverified")
  expect_length(res$targets, 0)
})

test_that("a Pipeline that does not parse fails the Static Check", {
  res <- run_fixture("broken", "script.R", mode = "static")
  expect_equal(res$status, "static_fail")
  expect_named(res$static$parse_errors, "_targets.R")
})

test_that("a copy over the size limit asks for confirmation", {
  res <- run_fixture("sales", "analysis.R", max_copy_mb = 0)
  expect_equal(res$status, "needs_confirmation")
})

test_that("a missing Source Script is an error", {
  res <- run_fixture("sales", "nope.R")
  expect_equal(res$status, "error")
})

test_that("the command line reads the Step Map from the project by default", {
  rscript <- file.path(R.home("bin"), "Rscript")
  dir <- file.path(fixtures, "sales_bug")
  out <- tempfile(fileext = ".json")
  code <- system2(rscript, c(shQuote(check_script),
                             "--project", shQuote(file.path(dir, "project")),
                             "--scripts", "analysis.R",
                             "--out", shQuote(out)),
                  stdout = FALSE, stderr = FALSE)
  expect_equal(code, 1)
  expect_equal(jsonlite::read_json(out)$status, "not_equivalent")
})

test_that("an existing _targets.R is left alone when targets_<name>.R is checked", {
  dir <- file.path(fixtures, "existing_pipeline")
  project <- file.path(dir, "project")
  before <- check_env$file_hashes(project)
  map <- jsonlite::read_json(file.path(project, "targetfy-map_analysis.json"),
                             simplifyVector = FALSE)
  res <- check_env$targetfy_check(project, "analysis.R", map,
                                  pipeline = "targets_analysis.R")
  expect_equal(res$status, "equivalent")
  expect_equal(res$store, "_targets_analysis")
  expect_identical(check_env$file_hashes(project), before)
})

test_that("the command line finds targetfy-map_<name>.json for targets_<name>.R", {
  rscript <- file.path(R.home("bin"), "Rscript")
  project <- file.path(fixtures, "existing_pipeline", "project")
  out <- tempfile(fileext = ".json")
  code <- system2(rscript, c(shQuote(check_script),
                             "--project", shQuote(project),
                             "--scripts", "analysis.R",
                             "--pipeline", "targets_analysis.R",
                             "--out", shQuote(out)),
                  stdout = FALSE, stderr = FALSE)
  expect_equal(code, 0)
  res <- jsonlite::read_json(out)
  expect_equal(res$status, "equivalent")
  expect_true(any(vapply(res$targets, function(t) t$result == "match", TRUE)))
})

test_that("a missing package is reported as not checked, never as a bug", {
  res <- run_fixture("missing_package", "script.R")
  expect_equal(res$status, "not_checked")
  expect_equal(res$equivalence, "unverified")
  expect_equal(as.character(res$missing_packages), "notapkgxyz")
  expect_equal(check_env$EXIT_CODES[["not_checked"]], 0)
  res <- run_fixture("missing_package", "script.R", mode = "static")
  expect_equal(res$status, "not_checked")
})

test_that("required packages are read from library, :: and tar_option_set", {
  f <- tempfile(fileext = ".R")
  writeLines(c("library(dplyr)", "require('tidyr')",
               "x <- purrr::map(1, identity)",
               "library(p, character.only = TRUE)",
               "targets::tar_option_set(packages = c('readr', 'fs'))"), f)
  expect_equal(check_env$required_packages(f),
               c("dplyr", "fs", "purrr", "readr", "targets", "tidyr"))
})

test_that("parsnip engines count as required packages", {
  f <- tempfile(fileext = ".R")
  writeLines(c("m <- logistic_reg() %>% set_engine('glmnet')",
               "t <- set_engine(decision_tree(), 'rpart')",
               "l <- linear_reg() %>% set_engine('lm')",
               "b <- boost_tree() %>% set_engine('lightgbm')"), f)
  expect_equal(check_env$required_packages(f),
               c("bonsai", "glmnet", "lightgbm", "rpart"))
})

# --- v2: circular references -------------------------------------------------

run_pipeline <- function(name, scripts, pipeline, ...) {
  project <- file.path(fixtures, name, "project")
  map <- jsonlite::read_json(file.path(project, check_env$map_for(pipeline)),
                             simplifyVector = FALSE)
  check_env$targetfy_check(project, scripts, map, pipeline = pipeline, ...)
}

finding <- function(scan, kind) Filter(function(f) f$kind == kind, scan$findings)

test_that("the flow scan finds versions, in-place files and carried loops", {
  scan <- check_env$flow_scan(file.path(fixtures, "circular", "project"), "clean.R")
  re <- finding(scan, "reassigned")
  expect_length(re, 1)
  expect_equal(re[[1]]$name, "sales")
  expect_equal(re[[1]]$used_at, "clean.R:3")
  expect_equal(re[[1]]$changed_at, "clean.R:4")
  expect_true(re[[1]]$cycle)
  inplace <- finding(scan, "in_place_file")
  expect_equal(inplace[[1]]$path, "data/sales.csv")
  carried <- finding(scan, "carried_loop")
  expect_setequal(vapply(carried, function(f) f$loop, ""), c("for", "while"))
  expect_length(finding(scan, "branch_candidate"), 0)
})

test_that("independent loops, applies and global state are told apart", {
  dir <- tempfile(); dir.create(dir)
  writeLines(c(
    "files <- c('a.csv', 'b.csv')",
    "fits <- list()",
    "for (f in files) fits[[f]] <- nchar(f)",
    "out <- c()",
    "for (i in 1:3) out <- c(out, i * 2)",
    "sq <- lapply(1:3, function(i) i^2)",
    "acc <- Reduce(`+`, 1:5, accumulate = TRUE)",
    "options(digits = 3)",
    "set.seed(1)",
    "counter <- 0",
    "bump <- function() counter <<- counter + 1",
    "y <- later + 1",
    "later <- 2",
    "x <- 1; y2 <- x; x <- 5",
    "saveRDS(y2, 'tmp/y2.rds')",
    "y3 <- readRDS('tmp/y2.rds')"), file.path(dir, "s.R"))
  scan <- check_env$flow_scan(dir, "s.R")
  branch <- finding(scan, "branch_candidate")
  expect_equal(vapply(branch, function(f) f$where, ""), c("s.R:3", "s.R:5", "s.R:6"))
  expect_equal(as.character(unlist(branch[[1]]$collects)), "fits")
  expect_equal(finding(scan, "carried_loop")[[1]]$where, "s.R:7")
  flags <- vapply(finding(scan, "global_state"), function(f) f$flag, "")
  expect_true("global_assign" %in% flags)
  setups <- vapply(finding(scan, "pipeline_setup"), function(f) f$setup, "")
  expect_true(all(c("global_options", "seed") %in% setups))
  expect_equal(finding(scan, "defined_later")[[1]]$name, "later")
  re <- finding(scan, "reassigned")
  expect_equal(re[[1]]$name, "x")
  expect_false(re[[1]]$cycle)
  expect_equal(finding(scan, "handoff")[[1]]$path, "tmp/y2.rds")
})

test_that("a versioned Conversion with a redirected file is equivalent", {
  res <- run_pipeline("circular", "clean.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "sales")$result, "match")
  expect_equal(target_result(res, "x")$result, "match")
  expect_equal(target_result(res, "total")$result, "match")
  expect_equal(res$files[[1]]$file, "data/sales.csv")
  expect_equal(res$files[[1]]$redirected_to, "data/sales_targetfy.csv")
  expect_equal(res$files[[1]]$result, "match")
  expect_length(res$outdated_after_build, 0)
})

test_that("a Pipeline that overwrites its own input is caught", {
  res <- run_pipeline("circular", "clean.R", "targets_inplace.R")
  expect_equal(res$status, "not_equivalent")
  expect_true("sales_raw_file" %in% unlist(res$outdated_after_build))
  expect_match(res$errors[[1]], "out of date right after it was built")
})

test_that("a Pipeline whose graph has a cycle fails with a hint", {
  res <- run_pipeline("circular", "clean.R", "targets_cycle.R")
  expect_equal(res$status, "not_equivalent")
  expect_match(res$errors[[1]], "has a cycle")
})

# --- v2: notebooks -------------------------------------------------------------

nb_dir <- file.path(fixtures, "notebooks", "project")

test_that("a .qmd keeps R chunks, drops eval: false, display and other languages", {
  t <- check_env$tangle(file.path(nb_dir, "analysis", "report.qmd"))
  expect_true(t$notebook)
  expect_equal(t$code[[1]], "params <- list(min_units = 10L)")
  expect_false(any(grepl("never runs|not R|display_only", t$code)))
  expect_true(any(grepl("lm(price ~ units", t$code, fixed = TRUE)))
  expect_equal(check_env$origin_label("analysis/report.qmd", t,
                                      which(grepl("^model <-", t$code))),
               "analysis/report.qmd:31")
  reasons <- vapply(t$skipped, function(s) s$reason, "")
  expect_true(any(grepl("eval = FALSE", reasons)))
  expect_true(any(grepl("python", reasons)))
  expect_equal(t$inline[[1]]$code, "nrow(big)")
})

test_that(".Rmd, .md and .ipynb code is extracted with its origin", {
  rmd <- check_env$tangle(file.path(nb_dir, "report.Rmd"))
  expect_false(any(grepl("skipped", rmd$code)))
  expect_equal(rmd$inline[[1]]$code, "sum(sales$units * sales$price)")
  md <- check_env$tangle(file.path(nb_dir, "notes.md"))
  expect_equal(md$code, c('sales <- read.csv("data/sales.csv")',
                          "avg <- mean(sales$price)"))
  nb <- check_env$tangle(file.path(nb_dir, "nb.ipynb"))
  expect_equal(check_env$origin_label("nb.ipynb", nb, 3), "nb.ipynb:cell 3, line 1")
  expect_error(check_env$tangle(file.path(nb_dir, "py.ipynb")), "python kernel")
})

test_that("a .qmd runs from its own folder and its Conversion is equivalent", {
  res <- run_pipeline("notebooks", "analysis/report.qmd", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "params")$result, "match")
  expect_equal(target_result(res, "coefs")$result, "match")
})

test_that("an R-kernel .ipynb Conversion is equivalent", {
  res <- run_pipeline("notebooks", "nb.ipynb", "targets_nb.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "stop_here")$result, "match")
})

test_that("a notebook failure is reported at its notebook line", {
  dir <- tempfile(); dir.create(dir)
  writeLines(c("# t", "", "```{r}", "x <- 1", "stop('boom')", "```"),
             file.path(dir, "f.qmd"))
  writeLines(c("library(targets)", "list(tar_target(x, 1))"),
             file.path(dir, "_targets.R"))
  res <- check_env$targetfy_check(dir, "f.qmd", list(targets = list(x = "x")))
  expect_equal(res$script_failure$line, 5)
  expect_equal(res$script_failure$where, "f.qmd:5")
})

test_that("packages are read from notebook chunks", {
  f <- tempfile(fileext = ".Rmd")
  writeLines(c("```{r}", "library(dplyr)", "```", "```r", "library(nope)", "```"), f)
  expect_equal(check_env$required_packages(f), "dplyr")
})

# --- v2: dynamic branching -----------------------------------------------------

test_that("the region loop is a branch candidate, and its branched Pipeline is equivalent", {
  project <- file.path(fixtures, "branching", "project")
  scan <- check_env$flow_scan(project, "regional_trends.R")
  loop <- Filter(function(f) f$kind == "branch_candidate" && grepl(":7$", f$where),
                 scan$findings)
  expect_length(loop, 1)
  expect_equal(as.character(unlist(loop[[1]]$collects)), "fits")
  expect_length(finding(scan, "carried_loop"), 0)
  res <- run_fixture("branching", "regional_trends.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "region_fit")$result, "not_compared")
  expect_equal(target_result(res, "fits")$result, "match")
  expect_equal(target_result(res, "forecast")$result, "match")
  expect_true(all(vapply(res$files, function(f) f$result == "match", TRUE)))
})

test_that("the render Enhancement builds the document from the Pipeline", {
  skip_if_not(rmarkdown::pandoc_available(), "pandoc is not available")
  res <- run_pipeline("notebooks", "report.Rmd", "targets_report.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "total")$result, "match")
  expect_equal(target_result(res, "report_html")$result, "not_compared")
  expect_length(res$outdated_after_build, 0)
})

# --- v2: Pipeline setup (tar_source(), tar_option_set()) -----------------------

setup_dir <- file.path(fixtures, "setup", "project")

setup_finding <- function(scan, setup) {
  Filter(function(f) identical(f$setup, setup), scan$findings)
}

test_that("the scan finds what belongs in tar_source() and tar_option_set()", {
  scan <- check_env$flow_scan(setup_dir, "analysis.R")
  src <- finding(scan, "sourced_file")[[1]]
  expect_equal(src$path, "helpers.R")
  expect_true(src$functions_only)
  expect_equal(as.character(unlist(src$functions)), "summarise_groups")
  folder <- finding(scan, "sourced_folder")[[1]]
  expect_equal(folder$path, "utils")
  expect_length(unlist(folder$files_with_work), 0)
  expect_length(finding(scan, "branch_candidate"), 0)
  expect_equal(finding(scan, "script_function")[[1]]$name, "scale01")
  expect_match(setup_finding(scan, "global_options")[[1]]$code, "contrasts")
  expect_equal(setup_finding(scan, "seed")[[1]]$suggest, "tar_option_set(seed = 42)")
  expect_length(setup_finding(scan, "memory"), 2)
  expect_equal(setup_finding(scan, "tolerated_error")[[1]]$where, "analysis.R:22")
})

test_that("sourced files with work, library setup and load_all are told apart", {
  dir <- tempfile(); dir.create(dir)
  writeLines(c("helper <- function(x) x", "cfg <- read.csv('cfg.csv')"),
             file.path(dir, "setup.R"))
  writeLines(c("source('setup.R')", ".libPaths('C:/lib')", "renv::activate()",
               "source('renv/activate.R')", "pkgload::load_all('mypkg')"),
             file.path(dir, "s.R"))
  scan <- check_env$flow_scan(dir, "s.R")
  src <- finding(scan, "sourced_file")[[1]]
  expect_false(src$functions_only)
  expect_equal(as.numeric(unlist(src$work_lines)), 2)
  expect_match(src$message, "setup_functions.R")
  expect_length(setup_finding(scan, "environment_setup"), 3)
  expect_equal(setup_finding(scan, "dev_package")[[1]]$path, "mypkg")
})

test_that("options kept in the Pipeline script or a hook keep it equivalent", {
  res <- run_pipeline("setup", "analysis.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  d <- target_result(res, "d")
  expect_true(d$stochastic)
  expect_equal(d$result, "match")   # set.seed() moved into the function
  expect_equal(res$tolerated_errors[[1]]$target, "extra")
  expect_length(res$outdated_after_build, 0)
  expect_equal(run_pipeline("setup", "analysis.R", "targets_hook.R")$status, "equivalent")
})

test_that("dropping options() the script relies on is caught", {
  res <- run_pipeline("setup", "analysis.R", "targets_nooptions.R")
  expect_equal(res$status, "not_equivalent")
  expect_equal(target_result(res, "coefs")$result, "mismatch")
})

test_that("a load_all() package with imports = is equivalent", {
  skip_if_not_installed("pkgload")
  res <- run_fixture("devpkg", "script.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "y")$result, "match")
})

# --- v2: Invalidation Check ----------------------------------------------------

input_result <- function(res, file) {
  Filter(function(i) i$file == file, res$invalidation$inputs)[[1]]
}

test_that("changing each input reruns exactly what changes in the scripts", {
  res <- run_pipeline("hidden", "taxes.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_equal(input_result(res, "data/rates.csv")$result, "pass")
  expect_equal(input_result(res, "data/sales.csv")$origin, "read by the code")
  expect_equal(input_result(res, "data/notes.txt")$result, "unused")
})

test_that("an input read inside a function without tracking is a hidden dependency", {
  res <- run_pipeline("hidden", "taxes.R", "targets_untracked.R")
  expect_equal(res$status, "not_equivalent")
  rates <- input_result(res, "data/rates.csv")
  expect_equal(rates$result, "fail")
  expect_equal(rates$origin, "data file in the project")   # the scan couldn't see it
  expect_true(all(vapply(rates$targets, function(t) t$result, "") == "hidden_dependency"))
  expect_match(res$errors[[1]], "Hidden dependency: changing data/rates.csv")
})

test_that("the invalidation check can be skipped", {
  res <- run_pipeline("hidden", "taxes.R", "targets_untracked.R", invalidation = FALSE)
  expect_equal(res$status, "equivalent")
  expect_null(res$invalidation)
})

test_that("files are changed in small, valid ways", {
  f <- tempfile(fileext = ".csv")
  writeLines(c("a,b", "1,2", "3,4", ""), f)
  expect_true(check_env$perturb_file(f))
  expect_equal(nrow(read.csv(f)), 3)
  writeLines("a,b", f)
  expect_false(check_env$perturb_file(f))
  r <- tempfile(fileext = ".rds")
  saveRDS(data.frame(x = 1:2), r)
  expect_true(check_env$perturb_file(r))
  expect_equal(nrow(readRDS(r)), 3)
  saveRDS(list(a = 1), r)
  expect_false(check_env$perturb_file(r))
  expect_false(check_env$perturb_file(tempfile(fileext = ".xlsx")))
})

test_that("computed paths and session reads are flagged for review", {
  scan <- check_env$flow_scan(file.path(fixtures, "hidden", "project"), "taxes.R")
  hidden <- finding(scan, "hidden_input")
  expect_equal(vapply(hidden, function(f) f$input, ""), c("dynamic_path", "session"))
  expect_equal(hidden[[1]]$code, "read.csv(rates_file)")
  expect_equal(hidden[[2]]$where, "taxes.R:6")
})

test_that("Targets downstream of an always-run Target don't count as outdated", {
  dir <- tempfile(); dir.create(dir)
  writeLines(c("today <- Sys.Date()", "label <- format(today)"), file.path(dir, "s.R"))
  writeLines(c("library(targets)",
               "list(tar_target(today, Sys.Date(), cue = tar_cue('always')),",
               "     tar_target(label, format(today)))"), file.path(dir, "_targets.R"))
  res <- check_env$targetfy_check(dir, "s.R",
                                  list(targets = list(today = "today", label = "label")))
  expect_equal(res$status, "equivalent")
  expect_length(res$outdated_after_build, 0)
})

# --- v2: more targets/tarchetypes tools ----------------------------------------

test_that("branch candidates say which kind of branching fits", {
  scan <- check_env$flow_scan(file.path(fixtures, "branch_styles", "project"), "analysis.R")
  styles <- vapply(finding(scan, "branch_candidate"), function(f) f$style, "")
  expect_equal(styles, c("static", "groups", "replicate"))
  dir <- tempfile(); dir.create(dir)
  writeLines(c("res <- numeric(50)", "for (i in 1:50) res[i] <- mean(rnorm(5))",
               "files <- list.files('data')", "out <- lapply(files, nchar)"),
             file.path(dir, "s.R"))
  styles <- vapply(finding(check_env$flow_scan(dir, "s.R"), "branch_candidate"),
                   function(f) f$style, "")
  expect_equal(styles, c("replicate", "dynamic"))
})

test_that("tar_map(), tar_group_by() and tar_rep() Conversions are equivalent", {
  res <- run_fixture("branch_styles", "analysis.R")
  expect_equal(res$status, "equivalent")
  expect_equal(target_result(res, "fits")$result, "match")
  expect_equal(target_result(res, "group_means")$result, "match")
  expect_equal(target_result(res, "sims")$result, "structure_match")
})

test_that("web inputs, connections and unsaveable models are flagged", {
  dir <- tempfile(); dir.create(dir)
  writeLines(c("library(torch)", "library(DBI)",
               "d <- read.csv('https://example.org/d.csv')",
               "download.file('https://example.org/z.zip', 'data/z.zip')",
               "con <- dbConnect(RSQLite::SQLite(), 'db.sqlite')"), file.path(dir, "s.R"))
  scan <- check_env$flow_scan(dir, "s.R")
  urls <- Filter(function(f) identical(f$input, "url"), scan$findings)
  expect_equal(vapply(urls, function(f) f$url, ""),
               c("https://example.org/d.csv", "https://example.org/z.zip"))
  objs <- vapply(finding(scan, "unsaveable_object"), function(f) f$object, "")
  expect_setequal(objs, c("connection", "torch"))
  reads <- unlist(lapply(scan$statements, function(s) unlist(s$files_read)))
  expect_false(any(grepl("^https", reads)))
})

test_that("a _targets.yaml project entry leaves the check and the main project alone", {
  dir <- tempfile(); dir.create(dir)
  file.copy(list.files(file.path(fixtures, "existing_pipeline", "project"), full.names = TRUE),
            dir, recursive = TRUE)
  yaml <- file.path(dir, "_targets.yaml")
  targets::tar_config_set(script = "targets_analysis.R", store = "_targets_analysis",
                          project = "analysis", config = yaml)
  expect_equal(targets::tar_config_get("script", project = "analysis", config = yaml),
               "targets_analysis.R")
  expect_equal(targets::tar_config_get("script", project = "main", config = yaml),
               "_targets.R")
  map <- jsonlite::read_json(file.path(dir, "targetfy-map_analysis.json"),
                             simplifyVector = FALSE)
  res <- check_env$targetfy_check(dir, "analysis.R", map, pipeline = "targets_analysis.R",
                                  invalidation = FALSE)
  expect_equal(res$status, "equivalent")
})

# --- v2: patterns from a real targets repository ---------------------------------

rw_dir <- file.path(fixtures, "realworld", "project")

test_that("a real-style notebook: labels, cache, versions and display lines", {
  t <- check_env$tangle(file.path(rw_dir, "inst", "tuning.Rmd"))
  labels <- vapply(t$chunks, function(c) as.character(c$label), "")
  expect_equal(labels[1:3], c("setup", "data", NA))
  expect_length(grep("cache = TRUE", t$warnings), 2)
  scan <- check_env$flow_scan(rw_dir, "inst/tuning.Rmd")
  re <- finding(scan, "reassigned")
  versions <- stats::setNames(vapply(re, function(f) f$versions, 0),
                              vapply(re, function(f) f$name, ""))
  expect_equal(versions[["fits"]], 2)
  expect_true(all(c("grid", "best", "d") %in% names(versions)))
  disp <- finding(scan, "display_only")[[1]]
  expect_true(all(c("inst/tuning.Rmd:15", "inst/tuning.Rmd:38",
                    "inst/tuning.Rmd:39") %in% unlist(disp$where)))
})

test_that("a failing display-only line is skipped and reported, plots write no file", {
  res <- run_pipeline("realworld", "inst/tuning.Rmd", "targets_tuning.R")
  expect_equal(res$status, "equivalent")
  expect_null(res$script_failure)
  expect_equal(res$display_errors[[1]]$where, "inst/tuning.Rmd:39")
  expect_match(res$display_errors[[1]]$message, "leftover_from_the_console")
  expect_length(res$files, 0)   # no Rplots.pdf
})

test_that("a statement that changes something is never skipped on error", {
  expect_true(check_env$is_display_only(quote(head(d))))
  expect_true(check_env$is_display_only(quote(d$x)))
  expect_false(check_env$is_display_only(quote(x <- f())))
  expect_false(check_env$is_display_only(quote(stopifnot(nrow(d) > 0))))
  expect_false(check_env$is_display_only(quote(write.csv(d, "out.csv"))))
  expect_false(check_env$is_display_only(quote(library(dplyr))))
  expect_false(check_env$is_display_only(quote(tar_option_set(packages = "x"))))
  # obj$method() can change obj (knitr options, R6 objects)
  expect_false(check_env$is_display_only(quote(knitr::opts_chunk$set(echo = TRUE))))
  expect_false(check_env$is_display_only(quote(model$fit(x))))
  expect_true(check_env$is_display_only(quote(summary(model$fit))))
})

test_that("files that are already targets code are recognised", {
  scan <- check_env$flow_scan(rw_dir, c("report.qmd", "_targets_other.R"))
  roles <- vapply(finding(scan, "already_targets"), function(f) f$role, "")
  expect_equal(roles, c("report", "pipeline"))
  expect_equal(scan$scripts[["report.qmd"]]$targets_role, "report")
})

# --- v2.1 ---------------------------------------------------------------------

test_that("a parameterized render loop suggests tar_render_rep(), and converts", {
  scan <- check_env$flow_scan(file.path(fixtures, "render_rep", "project"), "analysis.R")
  bc <- finding(scan, "branch_candidate")[[1]]
  expect_equal(bc$style, "render_rep")
  rc <- finding(scan, "render_call")[[1]]
  expect_equal(rc$suggest, "tar_render_rep()")
  expect_equal(as.character(unlist(rc$document)), "report.Rmd")
  expect_true(rc$repeated)
  res <- run_pipeline("render_rep", "analysis.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_setequal(vapply(res$files, function(f) f$file, ""),
                  paste0("report_", c("north", "south", "east"), ".html"))
})

test_that("a single render suggests tar_render() and is never skipped as display", {
  st <- check_env$new_flow()
  check_env$flow_walk(quote(quarto::quarto_render("a.qmd")), st)
  expect_true("quarto_render" %in% st$flags)
  expect_false("param_render" %in% st$flags)
  expect_false(check_env$is_display_only(quote(rmarkdown::render("a.Rmd"))))
})

test_that("a database read is flagged, and tar_change() tracks it", {
  scan <- check_env$flow_scan(file.path(fixtures, "external", "project"), "orders.R")
  ext <- Filter(function(f) identical(f$input, "external"), finding(scan, "hidden_input"))
  expect_length(ext, 1)
  expect_match(ext[[1]]$message, "tar_change")
  res <- run_pipeline("external", "orders.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_equal(res$invalidation$inputs[[1]]$result, "pass")
  res <- run_pipeline("external", "orders.R", "targets_untracked.R")
  expect_equal(res$status, "not_equivalent")
  expect_match(paste(unlist(res$errors), collapse = " "), "tar_change")
})

test_that("packages the Pipeline needs but renv.lock lacks are listed", {
  r <- check_env$renv_status(file.path(fixtures, "external", "project"), "_targets.R")
  expect_setequal(as.character(r$needed), c("targets", "tarchetypes", "DBI", "RSQLite"))
  expect_equal(as.character(r$missing), "DBI")
  expect_null(check_env$renv_status(file.path(fixtures, "render_rep", "project"), "_targets.R"))
})

test_that("a torch model needs tar_format(): plain RDS breaks once it's read back", {
  skip_if_not(requireNamespace("torch", quietly = TRUE) && torch::torch_is_installed())
  res <- run_pipeline("torch", "model.R", "_targets.R", invalidation = FALSE)
  expect_equal(res$status, "equivalent")
  res <- run_pipeline("torch", "model.R", "targets_rds.R", invalidation = FALSE)
  expect_equal(res$status, "error")
  expect_equal(res$failed_targets[[1]]$target, "pred")
  expect_match(res$failed_targets[[1]]$error, "external pointer")
})

test_that("crew workers need options() in tar_hook_before()", {
  skip_if_not(requireNamespace("crew", quietly = TRUE))
  # targets < 1.9 reads a `worker` column crew 1.3 no longer reports.
  skip_if(packageVersion("targets") < "1.9.0" && packageVersion("crew") >= "1.3.0",
          "targets too old for this crew")
  res <- run_pipeline("setup", "analysis.R", "targets_crew.R", invalidation = FALSE)
  expect_equal(res$status, "equivalent")
  res <- run_pipeline("setup", "analysis.R", "targets_crewnohook.R", invalidation = FALSE)
  expect_equal(res$status, "not_equivalent")
})

test_that("a format = \"url\" Target is equivalent and listed as an untested web input", {
  # skip_if_offline() also skips "on CRAN", which a local run counts as.
  skip_if_not(curl::has_internet(), "offline")
  res <- run_pipeline("url", "cars.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  expect_length(res$outdated_after_build, 0)
  expect_match(as.character(unlist(res$invalidation$web_inputs)), "^https://")
})

test_that("tar_quarto_rep() matches a quarto_render() loop; support files aren't results", {
  skip_if_not_installed("quarto")
  skip_if(is.null(quarto::quarto_path()), "Quarto not on the PATH")
  scan <- check_env$flow_scan(file.path(fixtures, "render_rep", "project"), "analysis_quarto.R")
  expect_equal(finding(scan, "render_call")[[1]]$suggest, "tar_quarto_rep()")
  res <- run_pipeline("render_rep", "analysis_quarto.R", "targets_quarto.R")
  expect_equal(res$status, "equivalent")
  expect_setequal(vapply(res$files, function(f) f$file, ""),
                  paste0("qreport_", c("north", "south", "east"), ".html"))
  expect_gt(res$render_support_files, 0)
})

test_that("a keras model needs tar_format(): plain RDS breaks once it's read back", {
  skip_if_not_installed("keras3")
  skip_if_not(reticulate::virtualenv_exists("r-keras"), "no r-keras Python environment")
  res <- run_pipeline("keras", "model.R", "_targets.R", invalidation = FALSE)
  expect_equal(res$status, "equivalent")
  res <- run_pipeline("keras", "model.R", "targets_rds.R", invalidation = FALSE)
  expect_equal(res$status, "error")
  expect_equal(res$failed_targets[[1]]$target, "pred")
})

test_that("a .stan file is an input, and cmdstanr fits are flagged", {
  scan <- check_env$flow_scan(file.path(fixtures, "stan", "project"), "fit.R")
  reads <- unlist(lapply(scan$statements, function(s) unlist(s$files_read)))
  expect_true("model.stan" %in% reads)
  objs <- vapply(finding(scan, "unsaveable_object"), function(f) f$object, "")
  expect_true("cmdstanr" %in% objs)
  # Model code written from R isn't a file to track.
  st <- check_env$new_flow()
  check_env$flow_walk(quote(cmdstanr::cmdstan_model(cmdstanr::write_stan_file(code))), st)
  expect_length(st$dynamic_reads, 0)
  expect_true("cmdstanr" %in% st$flags)
})

has_cmdstan <- function() requireNamespace("cmdstanr", quietly = TRUE) &&
  !is.null(tryCatch(cmdstanr::cmdstan_path(), error = function(e) NULL))

test_that("a cmdstanr fit must keep its draws, and the .stan file must be tracked", {
  skip_if_not(has_cmdstan(), "cmdstanr or CmdStan not installed")
  res <- run_pipeline("stan", "fit.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  stan_input <- Filter(function(i) i$file == "model.stan", res$invalidation$inputs)
  expect_equal(stan_input[[1]]$result, "pass")
  res <- run_pipeline("stan", "fit.R", "targets_rds.R", invalidation = FALSE)
  expect_equal(res$status, "not_equivalent")
  fit <- Filter(function(t) t$target == "fit", res$targets)[[1]]
  expect_match(fit$detail, "can't be read back")
  res <- run_pipeline("stan", "fit.R", "targets_untracked.R")
  expect_equal(res$status, "not_equivalent")
  expect_match(paste(unlist(res$errors), collapse = " "), "model.stan")
})

test_that("stantargets' tar_stan_mcmc() matches the script", {
  skip_if_not(has_cmdstan(), "cmdstanr or CmdStan not installed")
  skip_if_not_installed("stantargets")
  res <- run_pipeline("stan", "fit.R", "targets_stantargets.R")
  expect_equal(res$status, "equivalent")
  stan_input <- Filter(function(i) i$file == "model.stan", res$invalidation$inputs)
  expect_equal(stan_input[[1]]$result, "pass")
})

test_that("ggplots are compared by what they draw", {
  skip_if_not_installed("ggplot2")
  mk <- function(d, geom = ggplot2::geom_point()) ggplot2::ggplot(d, ggplot2::aes(x, y)) + geom
  d <- data.frame(x = 1:3, y = c(2, 1, 3))
  expect_true(check_env$values_match(mk(d), mk(d)))
  expect_false(check_env$values_match(mk(d), mk(d, ggplot2::geom_line())))
  expect_false(check_env$values_match(mk(d), mk(transform(d, y = y + 1))))
  expect_false(check_env$values_match(mk(d), mk(d) + ggplot2::labs(title = "t")))
})

test_that("a plot Target returns the plot; the image file is saved from it", {
  skip_if_not_installed("ggplot2")
  res <- run_pipeline("plots", "sales.R", "_targets.R")
  expect_equal(res$status, "equivalent")
  plot <- Filter(function(t) t$target == "revenue_plot", res$targets)[[1]]
  expect_equal(plot$result, "match")
  expect_equal(res$files[[1]]$file, "revenue.png")
  # Returning only the file's path loses the plot the script built.
  res <- run_pipeline("plots", "sales.R", "targets_path.R", invalidation = FALSE)
  expect_equal(res$status, "not_equivalent")
})
