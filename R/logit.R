#' @include linear.R


additional_logit_lines <- function(est) {
  add_lines <- NULL
  if (is(est[[1]], "glm")) {
    add_lines <- list(
      c(
        "Accuracy",
        sapply(est, function(x) sprintf("%.2f", prediction_rate(x)))
      ),
      c(
        "Sensitivity",
        sapply(est, function(x) sprintf("%.2f", true_positives(x)))
      ),
      c(
        "Specificity",
        sapply(est, function(x) sprintf("%.2f", true_negatives(x)))
      )
    )
  }
  add_lines
}

format_choice_set_logit_table <- function(est, output_type) {
  stargazer::stargazer(
    est,
    omit = c("^`Product Name.*", "^`Survey .*", "^(Gender)|(Age).*"),
    omit.labels = c(
      "Product Fixed Effects", "Survey Variables", "Participant Variables"
    ),
    type = output_type, add.lines = additional_logit_lines(est)
  )
}

preferences_logit_table_notes <- function() {
  paste0(
    "Participant variables are the participants’ gender and age. The survey ",
    "variables are described in Appendix B. SR variables ",
    "indicate the self-reported emotions. ME variables indicate the ",
    "emotions measured by microexpressions. Statistical significance for ",
    "$p<0.1$ is denoted with a single asterisk, $p<0.05$ with two asterisks, ",
    "and $p<0.01$ with three asterisks. The prediction rate is the ",
    "percentage of choices correctly predicted by the model. The ",
    "sensitivity is the percentage of true positives, and the specificity ",
    "is the percentage of true negatives."
  )
}

format_preference_logit_table <-
  function(est,
           output_type,
           notes = preferences_logit_table_notes(),
           filename = NULL) {
    stargazer::stargazer(
      est,
      out = filename,
      omit = c(
        paste("^`*Survey (?!",
          paste0(survey_variables(type = "emotions"), collapse = "|"), ")",
          sep = ""
        ),
        "^(Gender)|(Age).*"
      ),
      omit.labels = c("Survey Variables", "Participant Variables"),
      type = output_type, add.lines = additional_logit_lines(est),
      notes = notes, notes.align = "l",
      notes.append = FALSE, perl = TRUE
    )
  }


#' @export
compare_choice_set_logit <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_lm_formulas(),
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpression_aggregator, microexpression_filters, participant_filters
    )
    est <- lapply(choice_set_formulas, function(f) {
      glm(f, family = "binomial", data = choices)
    })
    format_choice_set_logit_table(est, output_type)
  }

#' @export
compare_preferences_logit <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_formulas = default_preferences_lm_formulas(),
           reduction = `-`,
           output_type = "html") {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpression_aggregator, microexpression_filters,
        participant_filters, reduction
      )
    est <- lapply(preferences_formulas, function(f) {
      glm(f, family = "binomial", data = preferences)
    })
    format_preference_logit_table(est, output_type)
  }

#' @export
compare_preferences_aggregators_logit <-
  function(microexpression_aggregators,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_formulas = default_preferences_lm_formulas(),
           reduction = `-`,
           output_type = "html") {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        eval(microexpression_aggregators[[1]]), microexpression_filters,
        participant_filters, reduction
      )
    est <- lapply(preferences_formulas, function(f) {
      glm(f, family = "binomial", data = preferences)
    })
    preferences_formulas <- preferences_formulas[
      grep("ME", names(preferences_formulas))
    ]
    for (i in 2:length(microexpression_aggregators)) {
      preferences <-
        preferences_reduced_survey_aggregate_microexpression_data(
          eval(microexpression_aggregators[[i]]), microexpression_filters,
          participant_filters, reduction
        )
      est <- c(est, lapply(preferences_formulas, function(f) {
        glm(f, family = "binomial", data = preferences)
      }))
    }
    format_preference_logit_table(est, output_type,
      notes = paste0(
        preferences_logit_table_notes(),
        paste0(sapply(seq_along(microexpression_aggregators), function(i) {
          paste0(
            " The estimations of columns (", 1 + 2 * i, ") and (",
            2 + 2 * i, ") use ",
            tolower(names(microexpression_aggregators[i])), "."
          )
        }), collapse = "")
      )
    )
  }
