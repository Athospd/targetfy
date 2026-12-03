library(targets)
library(stantargets)

tar_option_set(memory = "transient")

list(
  tar_target(obs_file, "data/obs.csv", format = "file"),
  tar_target(obs, read.csv(obs_file)),
  tar_stan_mcmc(
    lin,
    stan_files = "model.stan",
    data = list(N = nrow(obs), x = obs$x, y = obs$y),
    seed = 42, chains = 2, iter_warmup = 300, iter_sampling = 300, refresh = 0,
    return_draws = FALSE, return_diagnostics = FALSE, return_summary = FALSE
  ),
  tar_target(summ, lin_mcmc_model$summary())
)
