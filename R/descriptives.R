#' @include datasets.R


age_product_ranking_stats <- function(filters = default_participant_filters()) {
  filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
  filter(ranking_table()) |>
    dplyr::filter(`Ranking` == 6) |>
    dplyr::left_join(participant_table(), by = c("Participant ID")) |>
    dplyr::left_join(product_table(), by = c("Product ID")) |>
    dplyr::mutate(`Total Count` = dplyr::n()) |>
    dplyr::group_by(`Product Name`) |>
    dplyr::summarize(
      `Share` = dplyr::n() / dplyr::first(`Total Count`),
      `Mean Age` = mean(`Age`), `Median Age` = median(`Age`),
      `Std Dev Age` = sd(`Age`),
      .groups = "drop"
    )
}

age_choice_stats <- function(filters = default_participant_filters()) {
  filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
  filter(choice_table()) |>
    dplyr::left_join(product_table(), by = c("Product ID")) |>
    dplyr::left_join(participant_table(), by = c("Participant ID")) |>
    dplyr::mutate(`Total Count` = dplyr::n()) |>
    dplyr::group_by(`Product Name`) |>
    dplyr::summarize(
      `Share` = dplyr::n() / dplyr::first(`Total Count`),
      `Mean Age` = mean(`Age`), `Median Age` = median(`Age`),
      `Std Dev Age` = sd(`Age`),
      .groups = "drop"
    )
}

gender_stats <- function(filters = default_participant_filters()) {
  filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
  filter(participant_table()) |>
    dplyr::distinct(`Participant ID`, `Gender`) |>
    dplyr::mutate(`Gender` = as.factor(`Gender`)) |>
    dplyr::group_by(`Gender`) |>
    dplyr::summarize(`Count` = dplyr::n(), .groups = "drop")
}

gender_ranking_stats <- function(filters = default_participant_filters()) {
  filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
  filter(ranking_table()) |>
    dplyr::filter(`Ranking` == 6) |>
    dplyr::left_join(participant_table(), by = c("Participant ID")) |>
    dplyr::left_join(product_table(), by = c("Product ID")) |>
    dplyr::mutate(
      `Female Count` = sum(`Gender` == "Female"),
      `Male Count` = sum(`Gender` == "Male")
    ) |>
    dplyr::group_by(`Product Name`) |>
    dplyr::summarize(
      `Female Share` = sum(`Gender` == "Female") / first(`Female Count`),
      `Male Share` = sum(`Gender` == "Male") / first(`Male Count`),
      .groups = "drop"
    ) |>
    dplyr::select(`Product Name`, `Female Share`, `Male Share`)
}

ranking_observed_choice_agreement_stats <-
  function(filters = default_participant_filters()) {
    filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
    filter(choice_table()) |>
      dplyr::left_join(product_table(), by = c("Product ID")) |>
      dplyr::left_join(ranking_table(),
        by = c("Participant ID", "Product ID")
      ) |>
      dplyr::group_by(`Product Name`) |>
      dplyr::summarise(
        `Mean Choice Rank` = mean(`Ranking`),
        `Median Choice Rank` = median(`Ranking`),
        `Standard Deviation` = sd(`Ranking`)
      )
  }

gender_ranking_observed_choice_agreement_stats <-
  function(filters = default_participant_filters()) {
    filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
    filter(choice_table()) |>
      dplyr::left_join(product_table(), by = c("Product ID")) |>
      dplyr::left_join(ranking_table(),
        by = c("Participant ID", "Product ID")
      ) |>
      dplyr::left_join(participant_table(), by = c("Participant ID")) |>
      dplyr::group_by(`Product Name`, `Gender`) |>
      dplyr::summarise(
        `Mean Choice Rank` = mean(`Ranking`),
        `Median Choice Rank` = median(`Ranking`),
        `Standard Deviation` = sd(`Ranking`),
        .groups = "drop"
      )
  }


observed_classes <- function(fit) {
  if (any(class(fit) %in% c(
    "lda", "qda", "tree",
    "singlenode", "glm", "svm"
  ))) {
    return(fit$y)
  } else if (is(fit, "keras.src.models.functional.Functional")) {
    return(unlist(fit$y))
  } # expecting knn case
  fit$observed
}

predicted_classes <- function(fit, threshold = NA) {
  if (is(fit, "lda") || is(fit, "qda")) {
    return(predict(fit)$class)
  } else if (is(fit, "tree") || is(fit, "singlenode")) {
    return(predict(fit, fit$data, type = "class"))
  } else if (is(fit, "glm")) {
    predicted <- rep(0, length(fit$y))
    predicted[predict(fit, type = "response") > threshold] <- 1
    return(predicted)
  } else if (is(fit, "keras.src.models.functional.Functional")) {
    predicted <- tensorflow::tf$keras$Model$predict(
      fit, fit$data,
      verbose = 0
    ) |>
      keras::k_argmax() |>
      as.vector() |>
      as.factor()
    levels(predicted) <- levels(as.factor(unlist(fit$y)))
    return(predicted)
  } else if (is(fit, "svm")) {
    return(fit$fitted)
  } # expecting knn case
  fit$predicted
}

confusion_matrix <- function(fit, threshold = 0.5) {
  observed <- observed_classes(fit)
  if (!is.factor(observed)) {
    observed <- as.factor(observed)
  }
  predicted <- predicted_classes(fit, threshold)
  if (!is.factor(predicted)) {
    predicted <- as.factor(predicted)
  }
  non_predicted_levels <- !(levels(observed) %in% levels(predicted))
  if (sum(non_predicted_levels) > 0) {
    levels(predicted) <- c(
      levels(predicted),
      levels(observed)[non_predicted_levels]
    )
  }
  confusion <- table(predicted, observed)
  prediction_rates <- diag(confusion) / rowSums(confusion)
  prediction_rates[is.na(prediction_rates)] <- 0
  cbind(confusion, `Error` = 1 - prediction_rates)
}

prediction_rate <- function(fit, threshold = 0.5) {
  confusion <- confusion_matrix(fit, threshold)
  sum(diag(confusion)) / sum(confusion)
}

false_positives <- function(fit, threshold = 0.5) {
  confusion <- confusion_matrix(fit, threshold)
  confusion[1, 2] / sum(confusion[, 2])
}

false_negatives <- function(fit, threshold = 0.5) {
  confusion <- confusion_matrix(fit, threshold)
  confusion[2, 1] / sum(confusion[, 1])
}

true_positives <- function(fit, threshold = 0.5) {
  1 - false_positives(fit, threshold)
}

true_negatives <- function(fit, threshold = 0.5) {
  1 - false_negatives(fit, threshold)
}

random_forest_histogram <- function(fit) {
  plot_data <- tibble::tibble(summary(fit, plotit = FALSE)) |>
    dplyr::mutate(
      var = reorder(gsub("\\.", " ", var), rel.inf)
    ) |>
    dplyr::rename(
      `Variable` = var,
      `Relative influence` = rel.inf
    )

  ggplot2::ggplot(
    plot_data, ggplot2::aes(x = `Variable`, y = `Relative influence`)
  ) +
    ggplot2::geom_bar(stat = "identity") +
    ggplot2::coord_flip() +
    ggplot2::theme(
      panel.grid.major = ggplot2::element_blank(),
      panel.grid.minor = ggplot2::element_blank(),
      panel.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      plot.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      legend.position = c(0.28, 0.90),
      legend.background = ggplot2::element_rect(
        fill = "transparent",
        colour = "black"
      ),
      legend.key = ggplot2::element_rect(fill = "transparent", colour = NA),
    )
}

#' @export
random_forest_consolidating_histogram <- function(fits) {
  plot_data <- Reduce(rbind, lapply(fits, function(fit) {
    tibble::tibble(summary(fit$evaluation[[1]]$model, plotit = FALSE)) |>
      dplyr::mutate(
        var = gsub("Survey ", "", gsub("\\.", " ", var))
      ) |>
      dplyr::rename(
        `Variable` = var,
        `Relative Influence` = rel.inf
      ) |>
      dplyr::mutate(
        `Emotion consolidation` = fit$name
      )
  })) |>
    dplyr::group_by(`Variable`) |>
    dplyr::mutate(
      `Mean Relative Influence` = mean(`Relative Influence`)
    ) |>
    dplyr::ungroup() |>
    dplyr::arrange(`Mean Relative Influence`, `Emotion consolidation`) |>
    dplyr::mutate(
      `Variable` = reorder(`Variable`, `Mean Relative Influence`)
    )
  fig <- ggplot2::ggplot(
    plot_data, ggplot2::aes(
      x = `Variable`,
      y = `Relative Influence`,
      fill = `Emotion consolidation`,
      pattern = `Emotion consolidation`
    )
  ) +
    ggpattern::geom_bar_pattern(
      position = "dodge",
      stat = "identity",
      color = "black",
      pattern_fill = "black",
      pattern_angle = 45,
      pattern_density = 0.1,
      pattern_spacing = 0.025,
      pattern_key_scale_factor = 0.6
    ) +
    ggplot2::coord_flip() +
    ggplot2::theme(
      panel.grid.major = ggplot2::element_blank(),
      panel.grid.minor = ggplot2::element_blank(),
      panel.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      plot.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      legend.position = c(0.70, 0.20),
      legend.background = ggplot2::element_rect(
        fill = "transparent",
        colour = "black"
      ),
      legend.key = ggplot2::element_rect(fill = "transparent", colour = NA),
    ) +
    ggpattern::scale_pattern_manual(
      values = c("none", "stripe", "wave", "crosshatch", "weave")
    )
  print(fig)
  cat(fits[[1]]$evaluation[[1]]$notes)
}

roc_curves <- function(fits) {
  plot_data <- Reduce(
    rbind,
    lapply(fits, function(fit) {
      observed <- observed_classes(fit)
      predicted <- predicted_classes(fit)
      model_name <- sprintf(
        "%s (%.2f%%)", fit$name, prediction_rate(fit) * 100
      )
      group_name <- gsub("Ad, Prod.", "Survey", model_name)
      tibble::tibble(
        `Index` = 1:(length(observed) + 1),
        `Cutoffs` = c(predicted, Inf),
        `Observed` = c(observed, -1)
      ) |>
        dplyr::arrange(dplyr::desc(`Cutoffs`)) |>
        dplyr::mutate(
          `True positives` = cumsum(`Observed` == 2) / sum(`Observed` == 2),
          `False positives` = cumsum(`Observed` == 1) / sum(`Observed` == 1),
          `Model` = model_name,
          `Group` = group_name
        )
    }), tibble::tibble(
      `Index` = NULL,
      `Cutoffs` = NULL,
      `Observed` = NULL,
      `True positives` = NULL,
      `False positives` = NULL,
      `Model` = NULL,
      `Group` = NULL
    )
  )

  labels_map <- setNames(plot_data$Model, plot_data$Group)
  ggplot2::ggplot(
    plot_data,
    ggplot2::aes(
      x = `False positives`, y = `True positives`,
      group = `Group`, colour = `Group`, linetype = `Group`
    )
  ) +
    ggplot2::geom_line() +
    ggplot2::scale_color_discrete(labels = labels_map) +
    ggplot2::scale_linetype_discrete(labels = labels_map) +
    ggplot2::geom_abline(slope = 1, intercept = 0, linetype = "dashed") +
    ggplot2::scale_x_continuous(
      name = "False Positive Rate",
      breaks = seq(0, 1, 0.1),
      labels = scales::percent
    ) +
    ggplot2::scale_y_continuous(
      name = "True Positive Rate",
      breaks = seq(0, 1, 0.1),
      labels = scales::percent
    ) +
    ggplot2::theme(
      panel.grid.major = ggplot2::element_blank(),
      panel.grid.minor = ggplot2::element_blank(),
      panel.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      plot.background = ggplot2::element_rect(
        fill = "transparent",
        colour = NA
      ),
      legend.position = c(0.69, 0.22),
      legend.background = ggplot2::element_rect(
        fill = "transparent",
        colour = "black"
      ),
      legend.key = ggplot2::element_rect(fill = "transparent", colour = NA),
      legend.text = ggplot2::element_text(size = 12)
    ) +
    ggplot2::labs(color = "Model", linetype = "Model")
}

da_probability_plot <- function(fit) {
  stats <- age_choice_stats()
  data <- sapply(products(), function(x) {
    stats$`Share`[which(x == stats$`Product Name`)]
  })
  preds <- colMeans(predict(fit[[1]])$posterior)[products()]
  plot_data <- tibble::tibble(
    Product = c(names(data), names(preds)),
    Probability = c(data, preds),
    Type = c(
      rep("Data", length(products())),
      rep("Posterior", length(products()))
    )
  )

  prediction_rate(fit[[1]])
  ggplot2::ggplot(plot_data) +
    ggplot2::geom_point(
      ggplot2::aes(
        x = `Product`,
        y = `Probability`,
        color = `Type`,
        shape = `Type`
      ),
      size = 3
    ) +
    ggplot2::scale_shape_manual(values = c(Data = 4, Posterior = 16)) +
    ggplot2::ggtitle(sprintf(
      "%s (%.2f%%)",
      fit[[1]]$title, prediction_rate(fit[[1]]) * 100
    )) +
    ggplot2::guides(size = "none") +
    ggplot2::theme(
      legend.background = ggplot2::element_rect(
        fill = "transparent", color = "black"
      ),
      legend.key = ggplot2::element_rect(fill = "transparent", color = NA),
      legend.position = c(0.80, 0.80),
      panel.background = ggplot2::element_rect(
        fill = "transparent",
        color = NA
      ),
      panel.grid.major = ggplot2::element_blank(),
      panel.grid.minor = ggplot2::element_blank(),
      plot.background = ggplot2::element_rect(
        fill = "transparent",
        color = NA
      ),
      plot.title = ggplot2::element_text(size = 11)
    )
}

#' @export
da_consolidating_figure <- function(fits) {
  skip <- any(sapply(fits, function(fit) {
    any(sapply(fit$evaluation, is.null))
  }))
  if (skip) {
    return()
  }
  annotation <- function(text) {
    ggplot2::ggplot() +
      ggplot2::annotate(
        "text",
        x = 4, y = 5 * length(fits),
        size = 6, label = text
      ) +
      ggplot2::theme_void()
  }

  layout <- "\nABC\nDEF\nGHI\n"
  if (length(fits) > 3) {
    layout <- paste0(layout, "JKL\nMOP\n")
  }

  plot <- da_probability_plot(list(fits[[1]]$evaluation$Survey)) +
    da_probability_plot(list(fits[[1]]$evaluation$`SR Emotions`)) +
    da_probability_plot(list(fits[[1]]$evaluation$`Survey & SR Emotions`))

  for (fit in fits) {
    plot <- plot +
      annotation(fit$name) +
      da_probability_plot(list(fit$evaluation$`ME Emotions`)) +
      da_probability_plot(list(fit$evaluation$`Survey & ME Emotions`))
  }
  plot <- plot +
    patchwork::plot_layout(
      design = layout
    ) +
    patchwork::plot_annotation(
      theme = ggplot2::theme(plot.margin = ggplot2::margin(0, 0, 0, 0))
    )
  print(plot)
  cat(fits[[1]]$evaluation$Survey$notes)
}

#' @export
da_exposure_consolidating_figure <- function(fits) {
  skip <- any(sapply(fits, function(fit) {
    any(sapply(fit$evaluation, is.null))
  }))
  if (skip) {
    return()
  }
  annotation <- function(text) {
    ggplot2::ggplot() +
      ggplot2::annotate(
        "text",
        x = 4, y = 5 * length(fits),
        size = 6, label = text
      ) +
      ggplot2::theme_void()
  }

  layout <- "\nABC\nDEF\nGHI\nJKL\nMNO\nPQR\n"
  if (length(fits) != 3) {
    stop("Expected 3 exposure classes")
  }

  plot <- NULL
  exposure_types <- c("All", "Video", "Poster")
  for (i in seq_along(fits)) {
    fit <- fits[[i]]
    if (length(fit) != 5) {
      stop("Expected 5 models per exposure class")
    }
    if (is.null(plot)) {
      plot <- annotation(exposure_types[i]) +
        da_probability_plot(fit["SR Emotions"]) +
        da_probability_plot(fit["ME Emotions"]) +
        da_probability_plot(fit["Ad & Prod."]) +
        da_probability_plot(fit["Ad, Prod. & SR Emotions"]) +
        da_probability_plot(fit["Ad, Prod. & ME Emotions"])
    } else {
      plot <- plot +
        annotation(exposure_types[i]) +
        da_probability_plot(fit["SR Emotions"]) +
        da_probability_plot(fit["ME Emotions"]) +
        da_probability_plot(fit["Ad & Prod."]) +
        da_probability_plot(fit["Ad, Prod. & SR Emotions"]) +
        da_probability_plot(fit["Ad, Prod. & ME Emotions"])
    }
  }

  plot <- plot +
    patchwork::plot_layout(
      design = layout
    ) +
    patchwork::plot_annotation(
      theme = ggplot2::theme(plot.margin = ggplot2::margin(0, 0, 0, 0))
    )
  print(plot)
  cat(fits[[1]]$evaluation$Survey$notes)
}

#' @export
dl_consolidating_figure <- function(fits) {
  mean_fits <- lapply(fits, function(fit) {
    evaluation <- lapply(fit$evaluation, function(eval) {
      train_confusion <- Reduce(function(x, y) {
        x + y$train_confusion
      }, eval, init = matrix(0, 3, 3)) / length(eval)
      test_confusion <- Reduce(function(x, y) {
        x + y$test_confusion
      }, eval, init = matrix(0, 3, 3)) / length(eval)
      as.data.frame(list(
        `Used Features` = rep(eval[[1]]$title, 2),
        `Error Type` = c("Train", "Test"),
        `Prediction Error` = c(train_confusion[3, 3], test_confusion[3, 3])
      ))
    })
    Reduce(rbind, evaluation) |>
      dplyr::mutate(Used.Features = dplyr::case_when(
        grepl("ME", Used.Features) ~ gsub(
          "ME",
          gsub("emotions", "ME", tolower(fit$name)),
          Used.Features
        ),
        .default = Used.Features
      ))
  })
  plot_data <- Reduce(rbind, mean_fits) |>
    dplyr::group_by(Used.Features, Error.Type) |>
    dplyr::arrange(Used.Features, Error.Type) |>
    dplyr::filter(dplyr::row_number() == 1) |>
    dplyr::ungroup() |>
    dplyr::rename(
      `Prediction Error` = `Prediction.Error`,
      `Used Features` = Used.Features,
      `Error Type` = Error.Type
    ) |>
    dplyr::mutate(
      `Used Features` = gsub("&", "&\n", `Used Features`),
      vjust = ifelse(`Error Type` == "Test", 2.5, -2.0)
    )
  fig <- ggplot2::ggplot(
    plot_data, ggplot2::aes(
      x = `Used Features`,
      y = `Prediction Error`,
      fill = `Error Type`,
      pattern = `Error Type`
    )
  ) +
    ggpattern::geom_bar_pattern(
      position = ggplot2::position_dodge2(
        padding = 0.0
      ),
      stat = "identity",
      color = "black",
      pattern_fill = "black",
      pattern_angle = 45,
      pattern_density = 0.1,
      pattern_spacing = 0.025,
      pattern_key_scale_factor = 0.6,
      width = 0.5
    ) +
    ggplot2::geom_text(
      ggplot2::aes(label = sprintf("%.2f%%", `Prediction Error` * 100)),
      vjust = plot_data$vjust,
      hjust = -0.1
    ) +
    ggplot2::ylim(c(0, max(plot_data$`Prediction Error`) + .02)) +
    ggplot2::coord_flip() +
    ggplot2::theme(
      panel.grid.major = ggplot2::element_blank(),
      panel.grid.minor = ggplot2::element_blank(),
      panel.background = ggplot2::element_rect(
        fill = "transparent",
        color = NA
      ),
      plot.background = ggplot2::element_rect(
        fill = "transparent",
        color = NA
      ),
      legend.position = c(-0.05, 0.65),
      legend.background = ggplot2::element_rect(
        fill = "transparent",
        color = "black"
      ),
      legend.key = ggplot2::element_rect(fill = "transparent", color = NA),
    ) +
    ggpattern::scale_pattern_manual(
      values = c("none", "stripe", "wave", "crosshatch", "weave")
    )
  print(fig)
  cat(fits[[1]]$evaluation[[1]][[1]]$notes)

  plot_data <- plot_data |>
    dplyr::mutate(`Used Features` = gsub(
      "\n", " ", gsub("&", "and", `Used Features`)
    ))
  stargazer::stargazer(
    plot_data,
    summary = FALSE, rownames = TRUE,
    type = "html", digits = 2
  )
}

participant_product_emotion_series <- function(data) {
  colors <- c(
    "red", "green", "blue", "yellow", "black", "purple",
    "orange", "cyan", "magenta", "brown"
  )
  colors <- c(colors, colors)
  lines <- c("solid", "dashed")
  data |>
    dplyr::rowwise() |>
    dplyr::mutate(
      `Time Point` = as.integer(as.numeric(strsplit(
        `Time Point`, ":"
      )[[1]][3]) * 10)
    ) |>
    tidyr::pivot_longer(
      c(
        gsub("`", "", microexpression_variables("all", "ME")),
        gsub("`", "", microexpression_variables("all", "SR"))
      ),
      names_to = "Emotion", values_to = "Value"
    ) |>
    dplyr::mutate(
      `Emotion Type` = dplyr::case_when(
        grepl("ME", `Emotion`) ~ "ME",
        grepl("SR", `Emotion`) ~ "SR"
      ),
      `Emotion` = gsub("ME|SR", "", `Emotion`)
    ) |>
    ggplot2::ggplot(ggplot2::aes(
      x = `Time Point`, y = `Value`, color = `Emotion`,
      linetype = `Emotion Type`
    )) +
    ggplot2::geom_line() +
    ggplot2::scale_color_manual(values = colors) +
    ggplot2::scale_linetype_manual(values = lines)
}
