library(targets)
library(tarchetypes)

tar_source("R")
tar_option_set(packages = "ggplot2")

list(
  tar_file_read(sales, "data/sales.csv", read = read.csv(!!.x)),
  tar_target(revenue_plot, plot_revenue(sales)),
  tar_file(revenue_png, save_plot(revenue_plot, "revenue.png"))
)
