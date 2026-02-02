#' @importFrom tree prune.misclass
#' @include descriptives.R


default_choice_set_tree_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  participants <- c("`Gender`", "`Age`")
  all_microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )

  c(
    `Survey and Microexpressions` = sprintf(
      "`Choice.Product.Name` ~ %s",
      paste(
        gsub(
          " ", ".",
          c(participants, survey, self_reported, all_microexpressions)
        ),
        collapse = " + "
      )
    )
  )
}

default_preferences_tree_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  all_microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )

  c(
    `Survey and Microexpressions` = sprintf(
      "`Preference` ~ %s",
      paste(
        gsub(
          " ", ".",
          c(survey, self_reported, all_microexpressions)
        ),
        collapse = " + "
      )
    )
  )
}

default_boosting_cost_grid <- function() {
  10^seq(-4, -1, length = 100)
}

compare_tree <- function(data, tree_formulas, output_type) {
  data <- na.omit(data) |>
    dplyr::mutate(dplyr::across(where(is.character), as.factor))
  names(data) <- make.names(names(data))
  lapply(tree_formulas, function(f) {
    f <- formula(f)
    fit <- tree::tree(f, data)
    fit$call$formula <- f
    fit$call$data <- data

    cv_fit <- tree::cv.tree(fit, FUN = prune.misclass)
    mincp <- cv_fit$k[which.min(cv_fit$dev)]
    mincpsize <- cv_fit$size[which.min(cv_fit$dev)]
    pruned_fit <- tree::prune.tree(
      fit,
      best = mincpsize, method = "misclass"
    )
    pruned_fit$data <- data

    plot_data <- tibble::tibble(
      `Complexity parameter` = cv_fit$k,
      `Classification error` = cv_fit$dev,
      `Tree size` = cv_fit$size
    )
    fig <- ggplot2::ggplot(plot_data, ggplot2::aes(
      x = `Complexity parameter`,
      y = `Classification error`
    )) +
      ggplot2::geom_point() +
      ggplot2::geom_line() +
      ggplot2::geom_point(
        ggplot2::aes(
          x = mincp,
          y = min(cv_fit$dev),
          color = sprintf("Minimum error\nat CP= %.3f", mincp)
        )
      ) +
      ggplot2::labs(
        x = "Complexity parameter (CP)",
        y = "Error rate",
        color = NULL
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
        legend.position = c(0.28, 0.90),
        legend.background = ggplot2::element_rect(
          fill = "transparent",
          colour = "black"
        ),
        legend.key = ggplot2::element_rect(
          fill = "transparent", colour = NA
        ),
      )
    print(fig)

    stargazer::stargazer(
      as.data.frame.matrix(confusion_matrix(pruned_fit)),
      summary = FALSE, rownames = TRUE,
      type = output_type
    )
  })
}

#' @export
compare_choice_set_tree <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_tree_formulas = default_choice_set_tree_formulas(),
           exposure_type = "all",
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    compare_tree(choices, choice_set_tree_formulas, output_type)
  }

#' @export
compare_preferences_tree <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_tree_formulas = default_preferences_tree_formulas(),
           reduction = `-`,
           exposure_type = "all",
           output_type = "html") {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpressions_aggregator, microexpression_filters,
        participant_filters, reduction
      ) |>
      dplyr::mutate(`Preference` = as.factor(
        ifelse(`Preference`, "Right", "Left")
      ))
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    compare_tree(preferences, preferences_tree_formulas, output_type)
  }

compare_random_forest <- function(data, tree_formulas, output_type) {
  data <- na.omit(data) |>
    dplyr::mutate(dplyr::across(where(is.character), as.factor))
  names(data) <- make.names(names(data))
  lapply(names(tree_formulas), function(fn) {
    f <- formula(tree_formulas[[fn]])
    fit <- randomForest::randomForest(f,
      data = as.data.frame(data),
      importance = TRUE
    )
    randomForest::varImpPlot(fit, main = fn)
    stargazer::stargazer(
      as.data.frame.matrix(fit$confusion),
      summary = FALSE, rownames = TRUE,
      type = output_type,
      column.sep.width = "15pt"
    )
  })
}

#' @export
compare_choice_set_random_forest <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_tree_formulas = default_choice_set_tree_formulas(),
           exposure_type = "all",
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    compare_random_forest(choices, choice_set_tree_formulas, output_type)
  }

#' @export
compare_preferences_random_forest <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_tree_formulas = default_preferences_tree_formulas(),
           reduction = `-`,
           exposure_type = "all",
           output_type = "html") {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpressions_aggregator, microexpression_filters,
        participant_filters, reduction
      ) |>
      dplyr::mutate(`Preference` = as.factor(
        ifelse(`Preference`, "Right", "Left")
      ))
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    compare_random_forest(preferences, preferences_tree_formulas, output_type)
  }


boosting_consolidating_figure_notes <- function(number_of_trees,
                                                tree_depth,
                                                lambda_grid) {
  paste0(
    "Note: Decision tree boosting using ", number_of_trees, " trees with ",
    "a depth equal to ", tree_depth, ". The trees are estimated with ",
    "cost parameters ${10}^k$ for ", length(lambda_grid), " different $k$ ",
    "equidistantly selected from $[", sprintf("%0.4f", min(lambda_grid)), ", ",
    max(lambda_grid), "]$. ",
    "The relative influence plot is drawn for the  cost parameter that ",
    "minimizes the prediction error. The variables are ordered from top ",
    "to bottom according to their mean relative influence across the ",
    "two consolidation methods."
  )
}

compare_boosting_fits <- function(data, tree_formulas, distribution,
                                  lambda_grid, output_type) {
  set.seed(mex_env$seed)
  number_of_trees <- 100
  tree_depth <- 5
  data <- data |>
    dplyr::mutate(dplyr::across(where(is.character), as.factor))
  names(data) <- make.names(names(data))
  fits <- mclapply(names(tree_formulas), function(fn) {
    f <- formula(tree_formulas[[fn]])
    ests <- lapply(lambda_grid, function(lambda) {
      gbm::gbm(f,
        data = as.data.frame(data),
        distribution = distribution,
        n.trees = number_of_trees, shrinkage = lambda,
        interaction.depth = tree_depth
      )
    })

    response_variables <- ifelse(
      distribution == "bernoulli", "Preference", "Choice"
    )
    notes <- boosting_consolidating_figure_notes(
      number_of_trees, tree_depth, lambda_grid
    )
    if (output_type == "html") {
      notes <- paste0("<p>", notes, "<p>\n")
    }
    list(
      model = ests[[which.max(sapply(ests, function(est) {
        mean((data[[response_variables]] - est$fit)^2)
      }))]], number_of_trees = number_of_trees, tree_depth = tree_depth,
      name = fn,
      notes = notes
    )
  })
  fits
}

compare_boosting <- function(data, tree_formulas, distribution,
                             lambda_grid, output_type) {
  fits <- compare_boosting_fits(
    data, tree_formulas, distribution,
    lambda_grid, output_type
  )
  lapply(fits, function(fit) {
    fig <- random_forest_histogram(fit$model)

    cat(sprintf("Number of trees = %0.2f<br>\n", fit$number_of_trees))
    cat(sprintf("Interaction depth = %0.2f<br>\n", fit$tree_depth))
    cat(sprintf(
      "Cost parameter = %0.2f<br>\n",
      fit$model$shrinkage
    ))
    print(fig)
  })
}

#' @export
compare_choice_set_boosting <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_tree_formulas = default_choice_set_tree_formulas(),
           lambda_grid = default_boosting_cost_grid(),
           exposure_type = "all",
           output_type = "html",
           consolidating_figure = FALSE) {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    call <- compare_boosting
    if (consolidating_figure) {
      call <- compare_boosting_fits
    }
    call(
      choices, choice_set_tree_formulas, "multinomial", lambda_grid,
      output_type
    )
  }

#' @export
compare_preferences_boosting <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_tree_formulas = default_preferences_tree_formulas(),
           lambda_grid = default_boosting_cost_grid(),
           reduction = `-`,
           exposure_type = "all",
           output_type = "html",
           consolidating_figure = FALSE) {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpressions_aggregator, microexpression_filters,
        participant_filters, reduction
      )
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    call <- compare_boosting
    if (consolidating_figure) {
      call <- compare_boosting_fits
    }
    call(
      preferences, preferences_tree_formulas, "bernoulli", lambda_grid,
      output_type
    )
  }
