#' @include datasets.R


default_choice_set_shrinkage_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  participants <- c("`Gender`", "`Age`")
  all_microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )

  c(
    `Survey and Microexpressions` = sprintf(
      "`Choice` ~ %s",
      paste(c(participants, survey, self_reported, all_microexpressions),
        collapse = " + "
      )
    )
  )
}

default_preferences_shrinkage_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  participants <- c("`Gender`", "`Age`")
  all_microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )
  c(
    `Survey and Microexpressions` = sprintf(
      "`Preference` ~ %s",
      paste(c(participants, survey, self_reported, all_microexpressions),
        collapse = " + "
      )
    )
  )
}

default_shrinkage_cost_grid <- function() {
  10^seq(5, -2, length = 100)
}

preferences_shrinkage_table_notes <- function() {
  paste0(
    "Note: The Lasso and Ridge models are estimated with cost parameters ",
    "$\\lambda={10}^k$ for 100 different values of $k$ equidistantly ",
    "selected from $\\left[-2,\\ 5\\right]$. Only the coefficients for ",
    "the best $\\lambda$ are presented. The best $\\lambda$ is selected by ",
    "minimizing the 10-fold cross-validation error. The exhaustive subset ",
    "selection is calculated by estimating the regressions for all ",
    "$k=0, 1, ..., 20$ combinations of variables and selecting for each $k$ ",
    "the combination that minimizes the MSE. The exhaustive subset order ",
    "column shows the number of regression covariates for which each ",
    "variable first appears in the MSE-minimizing combination of variables."
  )
}

compare_shrinkage <- function(data,
                              shrinkage_formulas,
                              force_in,
                              lambda_grid,
                              output_type,
                              filename = NULL,
                              notes = NULL) {
  lapply(shrinkage_formulas, function(f) {
    f <- formula(f)
    features <- model.matrix(f, data = data)[, -1]
    response <- model.response(model.frame(f, data = data))
    ridge_fit <- glmnet::cv.glmnet(features, response,
      alpha = 0,
      lambda = lambda_grid
    )
    lasso_fit <- glmnet::cv.glmnet(features, response,
      alpha = 1,
      lambda = lambda_grid
    )
    subset_fit <- leaps::regsubsets(as.formula(f),
      data = data, force.in = force_in, really.big = TRUE,
      nvmax = 20, nbest = 1
    )
    ridge_coefs <- c(
      predict(ridge_fit, s = ridge_fit$lambda.min, type = "coefficients")[, 1],
      `Best lambda` = ridge_fit$lambda.min
    )
    lasso_coefs <- c(
      predict(lasso_fit, s = lasso_fit$lambda.min, type = "coefficients")[, 1],
      `Best lambda` = lasso_fit$lambda.min
    )
    not_forced <- seq_len(ncol(summary(subset_fit)$which))
    not_forced <- not_forced[!(not_forced %in% force_in)]
    subset_order <- sapply(c(
      sapply(
        colnames(summary(subset_fit)$which[, force_in]),
        function(x) which(colnames(summary(subset_fit)$which) == x)
      ),
      apply(
        summary(subset_fit)$which[, not_forced], 2, function(x) {
          min(c(100, which(x) + length(force_in)))
        }
      ),
      100
    ), function(x) {
      ifelse(x == 100, "", sprintf("%02d", x))
    })
    out <- tibble::tibble(
      Variable = gsub("Survey ", "", names(ridge_coefs)),
      `Ridge Coefficients` = sprintf("%0.3f", as.vector(ridge_coefs)),
      `Lasso Coefficients` = sprintf("%0.3f", as.vector(lasso_coefs)),
      `Exhaustive Subset Order` = subset_order
    )
    stargazer::stargazer(
      out,
      summary = FALSE, rownames = FALSE, type = output_type,
      notes = notes, notes.align = "l", notes.append = FALSE,
      out = filename, float = FALSE
    )
  })
}

#' @export
compare_choice_set_shrinkage <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_shrinkage_formulas =
             default_choice_set_shrinkage_formulas(),
           lambda_grid = default_shrinkage_cost_grid(),
           output_type = "html", filename = NULL) {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpression_aggregator, microexpression_filters, participant_filters
    )
    compare_shrinkage(
      choices, choice_set_shrinkage_formulas, 1:7, lambda_grid, output_type,
      filename = filename
    )
  }

#' @export
compare_preferences_shrinkage <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_shrinkage_formulas =
             default_preferences_shrinkage_formulas(),
           reduction = `-`,
           lambda_grid = default_shrinkage_cost_grid(),
           output_type = "html", filename = NULL) {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpression_aggregator, microexpression_filters,
        participant_filters, reduction
      )
    compare_shrinkage(
      preferences, preferences_shrinkage_formulas, NULL,
      lambda_grid, output_type,
      filename = filename,
      preferences_shrinkage_table_notes()
    )
  }
