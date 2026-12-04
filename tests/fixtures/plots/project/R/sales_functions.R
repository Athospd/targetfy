plot_revenue <- function(sales) {
  ggplot(sales, aes(month, revenue)) +
    geom_line() +
    labs(title = "Monthly revenue")
}

save_plot <- function(plot, path) {
  ggsave(path, plot, width = 4, height = 3)
  path
}

# The old way: the plot only exists as a file.
write_revenue_plot <- function(sales, path) save_plot(plot_revenue(sales), path)
