library(targets)

tar_source()
tar_option_set(packages = "cmdstanr", memory = "transient")

list(
  tar_target(obs_file, "data/obs.csv", format = "file"),
  tar_target(obs, read.csv(obs_file)),
  tar_target(model_file, "model.stan", format = "file"),
  tar_target(fit, sample_model(model_file, obs)),
  tar_target(summ, fit$summary())
)
