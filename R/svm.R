#' @include descriptives.R


default_choice_set_svm_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  participants <- c("`Gender`", "`Age`")
  all_microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )
  c(
    `SR Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(participants, self_reported), collapse = " + ")
    ),
    `ME Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(participants, all_microexpressions), collapse = " + ")
    ),
    `Ad, Prod. & SR Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(participants, survey, self_reported), collapse = " + ")
    ),
    `Ad, Prod. & ME Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(participants, survey, all_microexpressions), collapse = " + ")
    )
  )
}

default_preferences_svm_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(
    type = "emotions", prefix = "SR", emotion_type = "all"
  )
  microexpressions <- microexpression_variables(
    type = "all", prefix = "ME"
  )
  c(
    `SR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(self_reported), collapse = " + ")
    ),
    `ME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(microexpressions), collapse = " + ")
    ),
    `Ad, Prod. & SR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, self_reported), collapse = " + ")
    ),
    `Ad, Prod. & ME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, microexpressions), collapse = " + ")
    )
  )
}

default_svm_cost_grid <- function() {
  c(0.001, 0.01, 0.1, 1, 10)
}

default_svm_degree_grid <- function() {
  c(1, 2, 3, 4, 5)
}

default_svm_radius_grid <- function() {
  c(0.01, 0.1, 1, 5, 10)
}

svm_figure_notes <- function(fits,
                             k_validation,
                             kernel,
                             cost_grid,
                             degree_grid = NULL,
                             radius_grid = NULL) {
  costs <- paste0(sapply(fits, function(fit) {
    paste0(
      fit$cost, " (",
      gsub("Survey & ", "S", gsub(" emotions", "", fit$name)), ")"
    )
  }), collapse = ", ")
  degrees <- paste0(sapply(fits, function(fit) {
    paste0(
      fit$degree, " (",
      gsub("Survey & ", "S", gsub(" emotions", "", fit$name)), ")"
    )
  }), collapse = ", ")
  radii <- paste0(sapply(fits, function(fit) {
    paste0(
      fit$gamma, " (",
      gsub("Survey & ", "S", gsub(" emotions", "", fit$name)), ")"
    )
  }), collapse = ", ")
  best <- ""
  if (kernel == "liner") {
    best <- paste0("The best cost parameters are ", degrees, ".")
  } else if (kernel == "polynomial") {
    best <- paste0(
      "The best cost parameters are ", costs,
      " and the best polynomial degrees are ", degrees, "."
    )
  } else if (kernel == "radial") {
    best <- paste0(
      "The best cost parameters are ", costs,
      " and the best radii are ", radii, "."
    )
  }

  notes <- paste0(
    "Note: ROC curves of four SVM fits with a ", kernel, " kernel. The solid ",
    "red line is obtained by a model using only emotion variables measured ",
    "by microexpressions, the green dotted line by a model using only ",
    "self-reported emotion variables, the blue dash-dotted line by a ",
    "model using survey and microexpression emotion variables, and the purple ",
    "dashed line by a model using survey and self-reported emotion variables. ",
    "Lines curved towards the upper left corner represent models with better ",
    "classification properties. The models are obtained as best fits from ",
    k_validation, "-fold cross-validation over the set of {",
    paste0(cost_grid, collapse = ", "), "} margin violation cost parameters"
  )
  if (kernel == "polynomial") {
    notes <- paste0(
      notes, " and the set of {", paste0(degree_grid, collapse = ", "), "} ",
      "polynomial degrees"
    )
  } else if (kernel == "radial") {
    notes <- paste0(
      notes, " and the set of {", paste0(radius_grid, collapse = ", "), "} ",
      "radii"
    )
  }
  notes <- paste0(
    notes, ". ", best,
    " The percentages in parentheses next to the model names ",
    "in the legend give the classification accuracies of each model fit."
  )
}

compare_svm <- function(data,
                        svm_formulas,
                        kernel,
                        cost_grid,
                        output_type,
                        degree_grid = NULL,
                        radius_grid = NULL) {
  set.seed(mex_env$seed)
  k_validation <- 15
  data <- na.omit(data) |>
    dplyr::sample_frac(1) |>
    dplyr::mutate(folds = dplyr::row_number() %% k_validation + 1)

  ranges <- list(cost = cost_grid)
  callback <- NULL
  if (kernel == "polynomial") {
    ranges$degree <- degree_grid
    callback <- function(f, train, c, p) {
      e1071::svm(
        f,
        data = train, kernel = kernel, cost = c, degree = p, scale = TRUE
      )
    }
  } else if (kernel == "radial") {
    ranges$radius <- radius_grid
    callback <- function(f, train, c, p) {
      e1071::svm(
        f,
        data = train, kernel = kernel, cost = c, gamma = p, scale = TRUE
      )
    }
  } else {
    callback <- function(f, train, c, p) {
      e1071::svm(
        f,
        data = train, kernel = kernel, cost = c, scale = TRUE
      )
    }
  }
  params <- expand.grid(ranges)

  fits <- mclapply(names(svm_formulas), function(fn) {
    f <- formula(svm_formulas[fn])
    svm_cv <- mclapply(seq_len(nrow(params)), function(i) {
      c <- params[i, 1]
      p <- params[i, 2]
      errors <- mclapply(1:k_validation, function(k) {
        train <- data[data$folds != k, ]
        test <- data[data$folds == k, ]
        fit <- callback(f, train, c, p)
        pred <- predict(fit, test)
        mean(pred != test[, f[[2]]][[1]])
      })
      mean(unlist(errors))
    })
    best <- which.min(svm_cv)
    c <- params[best, 1]
    p <- params[best, 2]
    svm_fit <- callback(f, data, c, p)
    svm_fit$name <- fn
    svm_fit$y <- data[, f[[2]]][[1]]
    svm_fit$data <- data
    svm_fit
  })

  if (length(levels(fits[[1]]$y)) == 2) {
    print(roc_curves(fits))
    cat(
      "<p>", svm_figure_notes(
        fits, k_validation, kernel, cost_grid, degree_grid, radius_grid
      ),
      "<p>\n"
    )
  }

  confusion_data <- as.data.frame.matrix(
    Reduce(cbind, lapply(fits, function(fit) {
      out <- confusion_matrix(fit)
      colnames(out) <- paste0(
        paste0(sapply(
          strsplit(gsub("and", "&", fit$name), " "),
          function(x) {
            substr(x, 1, 1)
          }
        ), collapse = ""),
        " ", colnames(out)
      )
      rbind(out, c(rep(NA, length(levels(fit$y))), 1 - prediction_rate(fit)))
    }), NULL)
  )

  stargazer::stargazer(
    confusion_data,
    summary = FALSE, rownames = TRUE,
    type = output_type, digits = 2
  )
}

prepare_svm_preferences_data <- function(microexpressions_aggregator,
                                         microexpression_filters,
                                         participant_filters, reduction) {
  preferences_reduced_survey_aggregate_microexpression_data(
    microexpressions_aggregator, microexpression_filters,
    participant_filters, reduction
  ) |>
    dplyr::mutate(`Preference` = as.factor(
      ifelse(`Preference`, "Right", "Left")
    ))
}

#' @export
compare_choice_set_svc <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_svm_formulas = default_choice_set_svm_formulas(),
           cost_grid = default_svm_cost_grid(),
           exposure_type = "all",
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    compare_svm(
      choices, choice_set_svm_formulas,
      kernel = "linear", cost_grid, output_type
    )
  }

#' @export
compare_preferences_svc <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_svm_formulas = default_preferences_svm_formulas(),
           reduction = `-`,
           cost_grid = default_svm_cost_grid(),
           exposure_type = "all",
           output_type = "html") {
    preferences <- prepare_svm_preferences_data(
      microexpressions_aggregator, microexpression_filters,
      participant_filters, reduction
    )
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    compare_svm(
      preferences, preferences_svm_formulas,
      kernel = "linear", cost_grid, output_type
    )
  }

#' @export
compare_choice_set_polynomial_svm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_svm_formulas = default_choice_set_svm_formulas(),
           cost_grid = default_svm_cost_grid(),
           degree_grid = default_svm_degree_grid(),
           exposure_type = "all",
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    compare_svm(
      choices, choice_set_svm_formulas,
      kernel = "polynomial", cost_grid, output_type, degree_grid = degree_grid
    )
  }

#' @export
compare_preferences_polynomial_svm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_svm_formulas = default_preferences_svm_formulas(),
           reduction = `-`,
           cost_grid = default_svm_cost_grid(),
           degree_grid = default_svm_degree_grid(),
           exposure_type = "all",
           output_type = "html") {
    preferences <- prepare_svm_preferences_data(
      microexpressions_aggregator, microexpression_filters,
      participant_filters, reduction
    )
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    compare_svm(
      preferences, preferences_svm_formulas,
      kernel = "polynomial", cost_grid, output_type, degree_grid = degree_grid
    )
  }

#' @export
compare_choice_set_radial_svm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_svm_formulas = default_choice_set_svm_formulas(),
           cost_grid = default_svm_cost_grid(),
           radius_grid = default_svm_radius_grid(),
           exposure_type = "all",
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    choices <- limit_data_to_exposure_type(choices, exposure_type)
    compare_svm(
      choices, choice_set_svm_formulas,
      kernel = "radial", cost_grid, output_type, radius_grid = radius_grid
    )
  }

#' @export
compare_preferences_radial_svm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_svm_formulas = default_preferences_svm_formulas(),
           reduction = `-`,
           cost_grid = default_svm_cost_grid(),
           radius_grid = default_svm_radius_grid(),
           exposure_type = "all",
           output_type = "html") {
    preferences <- prepare_svm_preferences_data(
      microexpressions_aggregator, microexpression_filters,
      participant_filters, reduction
    )
    preferences <- limit_data_to_exposure_type(preferences, exposure_type)
    compare_svm(
      preferences, preferences_svm_formulas,
      kernel = "radial", cost_grid, output_type, radius_grid = radius_grid
    )
  }
