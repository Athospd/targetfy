library(cmdstanr)
obs <- read.csv("data/obs.csv")
mod <- cmdstan_model("model.stan")
fit <- mod$sample(
  data = list(N = nrow(obs), x = obs$x, y = obs$y),
  seed = 42, chains = 2, iter_warmup = 300, iter_sampling = 300, refresh = 0
)
summ <- fit$summary()
