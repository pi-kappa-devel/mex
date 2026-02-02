#' @include descriptives.R


default_choice_set_lm_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(type = "emotions", prefix = "SR")
  participants <- c("`Gender`", "`Age`")
  core_microexpressions <- microexpression_variables(
    type = "core", prefix = "ME"
  )
  synthetic_microexpressions <- microexpression_variables(
    type = "synthetic", prefix = "ME"
  )
  common_survey_emotions <- survey_variables(
    type = "emotions", prefix = "SR", emotion_type = "common"
  )
  common_microexpressions_emotions <- microexpression_variables(
    type = "common", prefix = "ME"
  )
  c(
    `Survey` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey), collapse = " + ")
    ),
    `Survey & SR Emotions` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey, self_reported), collapse = " + ")
    ),
    `Survey & Core ME Emotions` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey, core_microexpressions), collapse = " + ")
    ),
    `Survey & Synthetic ME Emotions` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey, synthetic_microexpressions),
        collapse = " + "
      )
    ),
    `Survey & CSR Emotions` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey, common_survey_emotions), collapse = " + ")
    ),
    `Survey & CME Emotions` = sprintf(
      "`Choice` ~ `Product Name` - 1 + %s",
      paste(c(participants, survey, common_microexpressions_emotions),
        collapse = " + "
      )
    )
  )
}

default_preferences_lm_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  core_self_reported <- survey_variables(
    type = "emotions", emotion_type = "core", prefix = "SR"
  )
  core_microexpressions <- microexpression_variables(
    type = "core", prefix = "ME"
  )
  synthetic_self_reported <- survey_variables(
    type = "emotions", emotion_type = "synthetic", prefix = "SR"
  )
  synthetic_microexpressions <- microexpression_variables(
    type = "synthetic", prefix = "ME"
  )
  c(
    `Survey` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey), collapse = " + ")
    ),
    `Survey & CSR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, core_self_reported), collapse = " + ")
    ),
    `Survey & SSR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, synthetic_self_reported), collapse = " + ")
    ),
    `Survey & SR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, core_self_reported, synthetic_self_reported),
        collapse = " + "
      )
    ),
    `Survey & CME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, core_microexpressions), collapse = " + ")
    ),
    `Survey & SME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, synthetic_microexpressions), collapse = " + ")
    ),
    `Survey & ME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, core_microexpressions, synthetic_microexpressions),
        collapse = " + "
      )
    )
  )
}

default_preference_exposure_lm_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(
    type = "emotions", emotion_type = "all", prefix = "SR"
  )
  microexpressions <- microexpression_variables(type = "all", prefix = "ME")
  c(
    `Survey` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey), collapse = " + ")
    ),
    `Survey & SR Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, self_reported), collapse = " + ")
    ),
    `Survey & ME Emotions` = sprintf(
      "`Preference` ~ %s",
      paste(c(survey, microexpressions), collapse = " + ")
    )
  )
}

format_choice_set_lm_table <- function(est, output_type) {
  stargazer::stargazer(
    est,
    omit = c("^`Product Name.*", "^`Survey .*", "^(Gender)|(Age).*"),
    omit.labels = c(
      "Product Fixed Effects", "Survey Variables", "Participant Variables"
    ),
    type = output_type
  )
}

format_preference_lm_table <- function(est, output_type) {
  stargazer::stargazer(
    est,
    omit = c(
      paste("^`*Survey (?!",
        paste0(survey_variables(type = "emotions"), collapse = "|"), ")",
        sep = ""
      ),
      "^(Gender)|(Age).*"
    ),
    omit.labels = c("Survey Variables", "Participant Variables"),
    type = output_type, perl = TRUE
  )
}

#' @export
compare_choice_set_lm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_lm_formulas(),
           reader = default_microexpression_reader(),
           output_type = "html") {
    choices <- choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )
    est <- lapply(choice_set_formulas, function(f) lm(f, data = choices))
    format_choice_set_lm_table(est, output_type)
  }


#' @export
compare_preferences_lm <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           preferences_formulas = default_preferences_lm_formulas(),
           reader = default_microexpression_reader(),
           reduction = `-`,
           output_type = "html") {
    preferences <-
      preferences_reduced_survey_aggregate_microexpression_data(
        microexpressions_aggregator, microexpression_filters,
        participant_filters, reduction
      )
    est <- lapply(preferences_formulas, function(f) {
      lm(f, data = preferences)
    })
    format_preference_lm_table(est, output_type)
  }
