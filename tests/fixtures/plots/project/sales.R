library(ggplot2)
sales <- read.csv("data/sales.csv")
revenue_plot <- ggplot(sales, aes(month, revenue)) +
  geom_line() +
  labs(title = "Monthly revenue")
ggsave("revenue.png", revenue_plot, width = 4, height = 3)
