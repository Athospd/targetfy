sample_model <- function(model_file, obs) {
  mod <- cmdstanr::cmdstan_model(model_file)
  mod$sample(
    data = list(N = nrow(obs), x = obs$x, y = obs$y),
    seed = 42, chains = 2, iter_warmup = 300, iter_sampling = 300, refresh = 0
  )
}

fit_model <- function(model_file, obs) {
  fit <- sample_model(model_file, obs)
  # The draws live in temporary CSV files: read them in so they're stored with the fit.
  fit$draws()
  try(fit$sampler_diagnostics(), silent = TRUE)
  fit
}
