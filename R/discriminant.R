#' @include datasets.R


default_choice_set_da_formulas <- function() {
  survey <- survey_variables(type = "product", prefix = "Survey")
  self_reported <- survey_variables(
    type = "emotions", prefix = "SR", emotion_type = "core"
  )
  core_microexpressions <- microexpression_variables(
    type = "core", prefix = "ME"
  )

  c(
    `Ad & Prod.` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(survey, collapse = " + ")
    ),
    `SR Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(self_reported, collapse = " + ")
    ),
    `ME Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(core_microexpressions, collapse = " + ")
    ),
    `Ad, Prod. & SR Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(survey, self_reported), collapse = " + ")
    ),
    `Ad, Prod. & ME Emotions` = sprintf(
      "`Choice Product Name` ~ %s",
      paste(c(survey, core_microexpressions), collapse = " + ")
    )
  )
}

da_figure_notes <- function(da) {
  da_name <- ifelse(is(da, "lda"), "LDA", "QDA")
  paste0(
    "Note: Each row summarizes the results of ", da_name, " with 5 product ",
    "classes. The upper-left sub-figure represents the benchmark cases of ",
    "using only survey variables. The second column contains the results of ",
    "using only emotion variables. The third column contains the results of ",
    "combining survey and emotion variables. The first focuses on ",
    "self-reported emotions, and the remaining on microexpression emotion ",
    "variables. The parenthesized percentages in each title give the ",
    "prediction rate of the fit (correct classifications over number of ",
    "observations). Red circles give the product share choices observed in ",
    "the data. Turquoise triangles give the share of observations classified ",
    "in a product class by ", da_name, "."
  )
}

compare_choice_set_da_fits <-
  function(da,
           microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_da_formulas(),
           output_type = "html",
           exposure_type = "all") {
    exposure_participants <- experiment_survey_data(exposure_type) |>
      dplyr::distinct(`Participant ID`)
    choices <- na.omit(choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    )) |>
      dplyr::filter(
        `Participant ID` %in% exposure_participants$`Participant ID`
      )

    fits <- lapply(names(choice_set_formulas), function(fn) {
      f <- choice_set_formulas[[fn]]
      fit <- NULL
      tryCatch(
        {
          fit <- da(as.formula(f), data = choices)
        },
        error = function(e) {
          message(paste0("Error while fitting case ", fn, ": ", e$message))
        }
      )
      if (is.null(fit)) {
        return(NULL)
      }
      fit[["y"]] <- choices$`Choice Product Name`
      fit[["title"]] <- fn
      fit[["notes"]] <- da_figure_notes(da)
      if (output_type == "html") {
        fit[["notes"]] <- paste0(
          "<p>", fit[["notes"]], "</p>"
        )
      }
      fit
    })
    names(fits) <- names(choice_set_formulas)
    fits
  }

compare_choice_set_da <-
  function(da,
           microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_da_formulas(),
           output_type = "html",
           exposure_type = "all") {
    est <- compare_choice_set_da_fits(
      da,
      microexpressions_aggregator,
      microexpression_filters,
      participant_filters,
      choice_set_formulas,
      output_type,
      exposure_type
    )

    fig <- Reduce(`+`, lapply(
      names(est),
      function(n) da_probability_plot(est[n])
    )) +
      patchwork::plot_layout(
        ncol = 3,
        widths = grid::unit(6.5, "cm"), heights = grid::unit(5, "cm")
      ) +
      patchwork::plot_annotation(
        theme = ggplot2::theme(plot.margin = ggplot2::margin(0, 0, 0, 0))
      )

    print(fig)
  }

#' @export
compare_choice_set_lda <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_da_formulas(),
           output_type = "html",
           exposure_type = "all",
           consolidating_figure = FALSE) {
    call <- compare_choice_set_da
    if (consolidating_figure) {
      call <- compare_choice_set_da_fits
    }
    call(
      MASS::lda,
      microexpressions_aggregator,
      microexpression_filters,
      participant_filters,
      choice_set_formulas,
      output_type,
      exposure_type
    )
  }

#' @export
compare_choice_set_qda <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_da_formulas(),
           output_type = "html",
           exposure_type = "all",
           consolidating_figure = FALSE) {
    call <- compare_choice_set_da
    if (consolidating_figure) {
      call <- compare_choice_set_da_fits
    }
    call(
      MASS::qda,
      microexpressions_aggregator,
      microexpression_filters,
      participant_filters,
      choice_set_formulas,
      output_type,
      exposure_type
    )
  }

#' @export
compare_choice_set_exposure_lda <-
  function(microexpressions_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           choice_set_formulas = default_choice_set_da_formulas(),
           output_type = "html") {
    choices <- na.omit(choice_set_survey_aggregate_microexpression_data(
      microexpressions_aggregator, microexpression_filters, participant_filters
    ))

    fits <- lapply(c("all", "video", "picture"), function(exposure_type) {
      participants <- experiment_survey_data(exposure_type) |>
        dplyr::distinct(`Participant ID`)
      data <- choices |>
        dplyr::filter(
          `Participant ID` %in% participants$`Participant ID`
        )
      exposure_fits <- lapply(names(choice_set_formulas), function(fn) {
        f <- choice_set_formulas[[fn]]
        fit <- NULL
        tryCatch(
          {
            fit <- MASS::lda(as.formula(f), data = data)
          },
          error = function(e) {
            message(paste0("Error while fitting case ", fn, ": ", e$message))
          }
        )
        if (is.null(fit)) {
          return(NULL)
        }
        fit[["y"]] <- data$`Choice Product Name`
        fit[["title"]] <- fn
        fit[["notes"]] <- paste0(
          "Note: Each row summarizes the results of LDA with 5 product ",
          "classes. The upper-left sub-figure represents the benchmark cases ",
          "of using only survey variables. The second column contains the ",
          "results of using only emotion variables. The third column contains ",
          "the results of combining survey and emotion variables. The first ",
          "focuses on self-reported emotions, and the remaining on ",
          "microexpression emotion variables. The parenthesized percentages ",
          "in each title give the prediction rate of the fit (correct ",
          "classifications over number of observations). Red circles give the ",
          "product share choices observed in the data. Turquoise triangles ",
          "give the share of observations classified in a product class by LDA."
        )
        if (output_type == "html") {
          fit[["notes"]] <- paste0(
            "<p>", fit[["notes"]], "</p>"
          )
        }
        fit
      })
      names(exposure_fits) <- names(choice_set_formulas)
      exposure_fits
    })
    da_exposure_consolidating_figure(fits)
  }
