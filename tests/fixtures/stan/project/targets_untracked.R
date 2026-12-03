library(targets)

tar_source()
tar_option_set(packages = "cmdstanr", memory = "transient")

list(
  tar_target(obs_file, "data/obs.csv", format = "file"),
  tar_target(obs, read.csv(obs_file)),
  tar_target(fit, fit_model("model.stan", obs)),
  tar_target(summ, fit$summary())
)
