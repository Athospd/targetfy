library(targets)
library(tarchetypes)

tar_source("R")
tar_option_set(packages = "ggplot2")

list(
  tar_file_read(sales, "data/sales.csv", read = read.csv(!!.x)),
  tar_file(revenue_plot, write_revenue_plot(sales, "revenue.png"))
)
