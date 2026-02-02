#' @importFrom RPostgres dbConnect dbGetQuery
#' @importFrom DBI dbDriver
#' @importFrom parallel mclapply


mex_env <- new.env()
mex_env$selection$experiment <- "exp24" # {exp22, exp24}
mex_env$selection$microexpression_reader <- "noldus" # {noldus, imotions}
mex_env$selection$participant_filters["Consistent"] <- 0 # {0, 1}
mex_env$selection$participant_filters["Transitive"] <- 0 # {0, 1}
mex_env$selection$participant_filters["Ad attention"] <- 0.0 # [0, 1]
mex_env$selection$participant_filters["Ad confidence"] <- 0.0 # [0, 1]
mex_env$selection$participant_filters["Drop NA"] <- 1 # [0, 1]
mex_env$selection$microexpression_filters["High pass"] <- 0.0 # [0, 1]
mex_env$selection$microexpression_filters["Low pass"] <- 1.0 # [0, 1]
mex_env$selection$microexpression_filters["Min count"] <- 0 # {0...100}
mex_env$selection$microexpression_filters["Drop NA"] <- 1 # [0, 1]


.onLoad <- function(libname, pkgname) {
  reticulate::use_python("/usr/bin/python3.10", required = TRUE)
  mex_env$seed <- 84035
  tensorflow::set_random_seed(mex_env$seed)
  set.seed(mex_env$seed)
}

#' @export
set_transitivity_filter <- function(transitivity) {
  mex_env$selection$participant_filters["Transitive"] <- transitivity
}

#' @export
set_consistency_filter <- function(consistency) {
  if (consistency) {
    set_transitivity_filter(1)
  }
  mex_env$selection$participant_filters["Consistent"] <- consistency
}

#' @export
set_ad_attention_filter <- function(ad_attention) {
  mex_env$selection$participant_filters["Ad attention"] <- ad_attention
}

load_ini_if_null <- function() {
  if (is.null(mex_env$ini)) {
    mex_env[["ini"]] <- ini::read.ini(
      paste0(system.file(package = "mex"), "/microexpressions.ini")
    )
  }
  mex_env$ini
}

create_connection_if_null <- function() {
  if (is.null(mex_env$connection) || !DBI::dbIsValid(mex_env$connection)) {
    cat(
      "Creating connection to database ",
      load_ini_if_null()$database, "\n",
      sep = ""
    )
    ini <- load_ini_if_null()

    mex_env[["connection"]] <- DBI::dbConnect(
      drv = RPostgres::Postgres(),
      user = ini$postgres$user,
      password = ini$postgres$password,
      host = ini$postgres$host,
      dbname = ini$postgres$dbname
    )
  }

  mex_env$connection
}

load_table_if_null <- function(table) {
  if (is.null(mex_env$cache[[table]])) {
    connection <- create_connection_if_null()

    exp <- mex_env$selection$experiment
    mex_env$cache[[table]] <- tibble::as_tibble(
      RPostgres::dbGetQuery(
        connection, paste0('SELECT * from "', exp, '"."', table, '";')
      )
    )
  }
  mex_env$cache[[table]]
}

participant_table <- function() {
  load_table_if_null("participants")
}

product_table <- function() {
  load_table_if_null("products")
}

#' @export
experiment_survey_table <- function() {
  load_table_if_null("experiment_survey")
}

survey_table <- function() {
  load_table_if_null("marketing_survey")
}

noldus_table <- function() {
  load_table_if_null("noldus")
}

imotions_table <- function() {
  load_table_if_null("imotions")
}

choice_table <- function() {
  load_table_if_null("choices")
}

ranking_table <- function() {
  load_table_if_null("rankings")
}

preferences_table <- function() {
  load_table_if_null("preferences")
}

experiment_survey_data <-
  function(exposure_type,
           participant_filters = default_participant_filters()) {
    help_msg <- paste0(
      "Exposure type should have a value from c(",
      paste(exposure_types(), collapse = ", "), ")."
    )
    if (missing(exposure_type) || !exposure_type %in% exposure_types()) {
      stop(help_msg)
    }
    filter <- Reduce(function(f, g) function(x) g(f(x)), participant_filters)
    data <- filter(experiment_survey_table())
    if (exposure_type != "all") {
      exposure_type <- paste0(
        toupper(substr(exposure_type, 1, 1)),
        tolower(substr(exposure_type, 2, nchar(exposure_type)))
      )
      data <- data |>
        dplyr::filter(`Exposure Type` == exposure_type)
    }
    data
  }

survey_data <- function(scaled = TRUE) {
  data <- survey_table()
  if (scaled) {
    data <- data |>
      dplyr::mutate(dplyr::across(
        -c("Participant ID", "Product ID", "Ad watched before"),
        ~ . / 7.0
      ))
  }
  data
}

microexpression_data <-
  function(reader = default_microexpression_reader(), scaled = TRUE) {
    help_msg <- paste0(
      "Reader should have a value from c(",
      paste(facereaders(), collapse = ", "), ")."
    )
    data <- NULL
    if (reader == "noldus") {
      data <- noldus_table()
    } else if (reader == "imotions") {
      data <- imotions_table()
    } else {
      stop("Unknown face reader software '", reader, "'. ", help_msg, sep = "")
    }
    data <- data |>
      dplyr::inner_join(participant_table(), by = "Participant ID") |>
      dplyr::select(names(data))
    if (scaled) {
      data <- data |>
        dplyr::mutate(Valence = Valence / 2.0 + 0.5)
    }
    data
  }

participant_product_emotion_data <- function(participant_id, product_id) {
  survey <- survey_data() |>
    dplyr::filter(`Participant ID` == participant_id &
      `Product ID` == product_id) |>
    dplyr::select(c(
      "Participant ID", "Product ID",
      survey_variables("emotions")
    )) |>
    dplyr::rename_with(~ paste0("SR ", .x),
      .cols = survey_variables("emotions")
    )
  microexpression_data() |>
    dplyr::filter(`Participant ID` == participant_id &
      `Product ID` == product_id) |>
    dplyr::rename_with(~ paste0("ME ", .x),
      .cols = microexpression_variables("all")
    ) |>
    dplyr::left_join(survey, by = c("Participant ID", "Product ID"))
}

limit_data_to_exposure_type <- function(data, exposure_type) {
  participants <- experiment_survey_data(exposure_type) |>
    dplyr::distinct(`Participant ID`)
  data |>
    dplyr::inner_join(participants, by = "Participant ID")
}

microexpression_variables <- function(type, prefix) {
  help_msg <- paste0(
    "Type should have a value from c(",
    paste(emotion_types(), collapse = ", "), ")."
  )
  if (missing(type)) {
    stop(help_msg)
  }

  all <- names(
    microexpression_data() |>
      dplyr::select(-c("Participant ID", "Product ID", "Time Point"))
  )

  variables <- c()
  if (type == "core") {
    variables <- all[!(all %in% c("Valence", "Arousal"))]
  } else if (type == "synthetic") {
    variables <- c("Valence", "Arousal")
  } else if (type == "common") {
    if (mex_env$selection$experiment == "exp22") {
      variables <- c("Happy", "Sad")
    } else if (mex_env$selection$experiment == "exp24") {
      variables <- microexpression_variables("all")
    }
  } else if (type == "all") {
    variables <- all
  } else {
    stop("Unknown emotion type '", type, "'. ", help_msg, sep = "")
  }

  if (missing(prefix)) {
    variables
  } else {
    paste0("`", paste(prefix, variables), "`")
  }
}

prefered <- function(participant, left, right) {
  # nolint start
  `Participant ID` <- `Left ID` <- `Right ID` <- Preference <- Choice <- NULL
  # nolint end

  choice <- preferences_table() |>
    dplyr::filter(`Participant ID` == participant &
      `Left ID` == left & `Right ID` == right)

  if (!nrow(choice)) {
    choice <- preferences_table() |>
      dplyr::filter(`Participant ID` == participant &
        `Left ID` == right & `Right ID` == left)
  }

  choice <- choice |>
    dplyr::mutate(Choice = ifelse(Preference, `Right ID`, `Left ID`)) |>
    dplyr::select(Choice) |>
    c()

  choice[[1]] == left
}

sort_preferences <- function(participant) {
  products <- 1:6
  sorted <- c()
  changed <- FALSE
  no_changes <- 0
  left <- products[1]
  while (length(products) > 1) {
    if (!changed) {
      no_changes <<- 0
      left <<- products[1]
    }
    changed <<- FALSE
    for (right in products[products != left]) {
      if (!prefered(participant, left, right)) {
        no_changes <<- no_changes + 1
        if (no_changes > length(products) - 1) {
          return(rep(-1, 6))
        }
        left <<- right
        changed <<- TRUE
        break
      }
    }
    if (!changed) {
      sorted <- c(sorted, left)
      products <- products[products != left]
    }
  }
  c(sorted, products)
}

transitive_preferences <- function() {
  load_table_if_null("transitive_preferences")
}

intransitive_participants <- function() {
  participant_table() |>
    dplyr::anti_join(transitive_preferences(), by = c("Participant ID"))
}

inconsistent_participants <- function() {
  participants <- participant_table()
  participants |>
    dplyr::inner_join(transitive_preferences(), by = c("Participant ID")) |>
    dplyr::inner_join(choice_table(), by = c("Participant ID")) |>
    dplyr::filter(`Choice 1` != `Product ID`) |>
    dplyr::select(names(participants))
}

preferences_survey_data <- function(scaled = TRUE) {
  data <- load_table_if_null("preferences_with_marketing_survey") |>
    dplyr::rename_with(function(x) {
      ifelse(
        grepl(paste0(survey_variables(type = "emotions"), collapse = "|"), x),
        gsub("Survey_", "SR ", x),
        gsub("Survey_", "Survey ", x)
      )
    })
  if (scaled) {
    data <- data |>
      dplyr::mutate(dplyr::across(
        -c(
          "Participant ID", "Left ID", "Right ID", "Preference",
          "Left_Survey Ad watched before", "Right_Survey Ad watched before"
        ),
        ~ . / 7.0
      ))
  }
  data
}

products <- function() {
  product_table() |>
    dplyr::select(c("Product Name")) |>
    dplyr::pull()
}

experiment_survey_variables <- function() {
  names(experiment_survey_table() |>
    dplyr::select(-c("Participant ID", "Product ID")))
}

survey_variable_types <- function() {
  c("all", "emotions", "product")
}

emotion_types <- function() {
  c("core", "synthetic", "common", "all")
}

survey_variables <- function(type,
                             prefix,
                             emotion_type = "all",
                             scaled = TRUE) {
  help_msg <- paste0(
    "Type should have a value from c(",
    paste(survey_variable_types(), collapse = ", "), ")."
  )
  if (missing(type)) {
    stop(help_msg)
  }

  all <- names(survey_data(scaled) |>
    dplyr::select(-c("Participant ID", "Product ID")))
  exp <- mex_env$selection$experiment
  if (exp == "exp22") {
    emotion_variables <- c("Excited", "Bored", "Sad", "Happy")
  } else if (exp == "exp24") {
    emotion_variables <- microexpression_variables("all")
  }

  variables <- c()
  if (type == "all") {
    variables <- all
  } else if (type == "emotions") {
    if (exp == "exp22") {
      if (emotion_type %in% c("core", "all")) {
        variables <- emotion_variables
      } else if (emotion_type == "common") {
        variables <- all[all %in% c("Sad", "Happy")]
      } else {
        stop("Unspported emotion type '", emotion_type, "'.")
      }
    } else {
      if (emotion_type %in% c("all", "common")) {
        variables <- emotion_variables
      } else if (emotion_type == "core") {
        variables <- emotion_variables[
          !(emotion_variables %in% c("Valence", "Arousal"))
        ]
      } else if (emotion_type == "synthetic") {
        variables <- c("Valence", "Arousal")
      } else {
        stop("Unspported emotion type '", emotion_type, "'.")
      }
    }
  } else if (type == "product") {
    variables <- all[!(all %in% emotion_variables)]
  } else {
    stop("Unknown survey variable type '", type, "'. ", help_msg, sep = "")
  }

  if (missing(prefix)) {
    variables
  } else {
    paste0("`", paste(prefix, variables), "`")
  }
}

#' @export
facereaders <- function() {
  if (mex_env$selection$experiment == "exp22") {
    c("noldus", "imotions")
  } else if (mex_env$selection$experiment == "exp24") {
    c("noldus")
  }
}

#' @export
exposure_types <- function() {
  c("video", "picture", "mixed", "all")
}

#' @export
default_sample_selection_parameters <- function() {
  mex_env$selection
}

default_sample_selection_hash <- function() {
  selection <- default_sample_selection_parameters()
  paste0(
    selection$microexpression_reader, "-",
    as.numeric(selection$participant_filters["Consistent"] * 1e16 +
      selection$participant_filters["Transitive"] * 1e15 +
      selection$participant_filters["Ad attention"] * 1e14 +
      selection$participant_filters["Ad confidence"] * 1e11 +
      selection$microexpression_filters["High pass"] * 1e8 +
      selection$microexpression_filters["Low pass"] * 1e5 +
      selection$microexpression_filters["Min count"])
  )
}

#' @export
default_output_filename <- function(basename) {
  paste0(
    basename, "-", default_sample_selection_hash(), "-",
    mex_env$seed, ".html"
  )
}

top_rankings <- function(...) {
  # nolint start
  `Participant ID` <- Ranking <- NULL
  # nolint end
  ranking_table() |>
    dplyr::group_by(`Participant ID`) |>
    dplyr::filter(Ranking == max(Ranking)) |>
    dplyr::ungroup()
}

ranking_of <- function(product) {
  # nolint start
  `Product Name` <- NULL
  # nolint end
  ranking_table() |>
    dplyr::left_join(product_table(), by = c("Product ID")) |>
    dplyr::filter(`Product Name` == product)
}

consistency_filter <- function(data) {
  parameters <- default_sample_selection_parameters()$participant_filters
  if (parameters["Consistent"]) {
    data <- data |>
      dplyr::anti_join(inconsistent_participants(), by = c("Participant ID"))
  }
  data
}

transitivity_filter <- function(data) {
  parameters <- default_sample_selection_parameters()$participant_filters
  if (parameters["Transitive"]) {
    data <- data |>
      dplyr::anti_join(intransitive_participants(), by = c("Participant ID"))
  }
  data
}

ad_attention_filter <- function(data) {
  # nolint start
  `Participant ID` <- `Ad attention` <- `Product in Ad` <- NULL
  # nolint end
  parameters <- default_sample_selection_parameters()$participant_filters
  data |> dplyr::inner_join(
    experiment_survey_table() |>
      dplyr::group_by(`Participant ID`) |>
      dplyr::summarise(`Ad attention` = mean(`Product in Ad`)) |>
      dplyr::filter(`Ad attention` >= parameters["Ad attention"]) |>
      dplyr::select(`Participant ID`),
    by = c("Participant ID")
  )
}

ad_confidence_filter <- function(data) {
  # nolint start
  `Participant ID` <- `Level of confidence` <- NULL
  # nolint end
  parameters <- default_sample_selection_parameters()$participant_filters
  data |> dplyr::inner_join(
    experiment_survey_table() |>
      dplyr::group_by(`Participant ID`) |>
      dplyr::summarise(`Level of confidence` = mean(`Level of confidence`)) |>
      dplyr::filter(`Level of confidence` >= parameters["Ad confidence"]) |>
      dplyr::select(`Participant ID`),
    by = c("Participant ID")
  )
}

participant_na_filter <- function(data) {
  if (!default_sample_selection_parameters()$participant_filters["Drop NA"]) {
    data
  } else {
    data |> dplyr::inner_join(
      na.omit(participant_table()) |>
        dplyr::select(`Participant ID`),
      by = c("Participant ID")
    )
  }
}

#' @export
default_participant_filters <- function() {
  c(
    consistency_filter, transitivity_filter,
    ad_attention_filter, ad_confidence_filter,
    participant_na_filter
  )
}

microexpression_pass_filter <-
  function(data,
           reader = default_microexpression_reader(),
           scaled = TRUE) {
    # nolint start
    `Participant ID` <- `Product ID` <- `Time Point` <- `Neutral` <- NULL
    # nolint end
    parameters <- default_sample_selection_parameters()$microexpression_filters
    data |> dplyr::inner_join(
      microexpression_data(reader, scaled) |>
        dplyr::group_by(`Participant ID`, `Product ID`) |>
        dplyr::filter(
          dplyr::row_number() >= dplyr::n() * parameters["High pass"] &
            dplyr::row_number() <= dplyr::n() * parameters["Low pass"] &
            sum(!is.na(`Neutral`)) >= parameters["Min count"]
        ) |>
        dplyr::select(`Participant ID`, `Product ID`, `Time Point`),
      by = c("Participant ID", "Product ID", "Time Point")
    )
  }

microexpression_na_filter <- function(data) {
  parameters <- default_sample_selection_parameters()
  if (!parameters$microexpression_filters["Drop NA"]) {
    data
  } else {
    emotion_variables <- microexpression_variables("all")
    non_na <- data |>
      dplyr::filter(dplyr::if_any(emotion_variables, ~ !is.na(.x))) |>
      dplyr::group_by(`Participant ID`) |>
      dplyr::reframe(no_time_points = dplyr::n_distinct(`Product ID`)) |>
      dplyr::filter(no_time_points == 6) |>
      dplyr::select(`Participant ID`)
    data |> dplyr::inner_join(non_na, by = c("Participant ID"))
  }
}

#' @export
default_microexpression_reader <- function() {
  default_sample_selection_parameters()$microexpression_reader
}

#' @export
set_default_microexpression_reader <- function(reader) {
  mex_env$selection$microexpression_reader <- reader
}

#' @export
default_microexpression_filters <- function() {
  c(microexpression_pass_filter, microexpression_na_filter)
}

#' @export
default_microexpression_aggregators <- function() {
  c(
    `Average emotions` = quote(~ mean(as.numeric(.))),
    `Extreme emotions` = quote(~ max(as.numeric(.))),
    `Worst case emotions` = quote(~ min(as.numeric(.))),
    `Fluctuations of emotions` = quote(~ sd(as.numeric(.)))
  )
}

#' @export
default_evaluation <-
  function(call,
           aggregators = default_microexpression_aggregators()) {
    invisible(lapply(names(aggregators), function(name) {
      cat("<h4>", name, "</h4>\n")
      call(eval(default_microexpression_aggregators()[[name]]))
    }))
  }

#' @export
consolidating_evaluation <-
  function(call,
           output_consolidator,
           aggregators = default_microexpression_aggregators()) {
    l <- lapply(names(aggregators), function(name) {
      list(
        name = name,
        evaluation = call(eval(default_microexpression_aggregators()[[name]]))
      )
    })
    output_consolidator(l)
  }

aggregate_microexpression_data <-
  function(aggregator,
           filters = default_microexpression_filters(),
           reader = default_microexpression_reader(),
           scaled = TRUE) {
    # nolint start
    `Participant ID` <- `Product ID` <- `Time Point` <- NULL
    # nolint end
    variables <- microexpression_variables(type = "all")
    filter <- Reduce(function(f, g) function(x) g(f(x)), filters)
    filter(microexpression_data(reader, scaled)) |>
      dplyr::filter(dplyr::if_all(variables, ~ !is.na(.x))) |>
      dplyr::group_by(`Participant ID`, `Product ID`) |>
      dplyr::arrange(`Product ID`, `Participant ID`, `Time Point`) |>
      dplyr::summarize(
        dplyr::across(dplyr::all_of(variables), aggregator),
        .groups = "drop"
      ) |>
      dplyr::distinct(`Participant ID`, `Product ID`, .keep_all = TRUE) |>
      dplyr::rename_with(function(x) {
        ifelse(x %in% variables, paste0("ME ", x), x)
      })
  }

#' @export
preferences_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           scaled = TRUE) {
    aggregated <- aggregate_microexpression_data(
      microexpression_aggregator,
      c(microexpression_filters, participant_filters),
      scaled = scaled
    )
    preferences_survey_data(scaled) |>
      dplyr::left_join(participant_table(), by = c("Participant ID")) |>
      dplyr::inner_join(
        aggregated |> dplyr::rename_with(function(x) paste0("Left_", x)),
        by = c(
          "Participant ID" = "Left_Participant ID",
          "Left ID" = "Left_Product ID"
        )
      ) |>
      dplyr::inner_join(
        aggregated |> dplyr::rename_with(function(x) paste0("Right_", x)),
        by = c(
          "Participant ID" = "Right_Participant ID",
          "Right ID" = "Right_Product ID"
        )
      )
  }

preferences_reduced_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           reduction = `-`,
           scaled = TRUE) {
    aggregated <- preferences_survey_aggregate_microexpression_data(
      microexpression_aggregator,
      microexpression_filters,
      participant_filters,
      scaled
    )
    left <- aggregated |>
      dplyr::select(dplyr::starts_with("Left_"))
    right <- aggregated |>
      dplyr::select(dplyr::starts_with("Right_"))
    reduced <- reduction(right, left)
    names(reduced) <- gsub("Right_", "Reduced_", names(right))
    aggregated[, names(reduced)] <- reduced
    aggregated |>
      dplyr::select(
        -dplyr::starts_with("Left_"),
        -dplyr::starts_with("Right_")
      ) |>
      dplyr::rename_with(function(x) gsub("Reduced_", "", x))
  }

product_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           scaled = TRUE) {
    filter <- Reduce(function(f, g) function(x) g(f(x)), participant_filters)
    survey <- survey_data(scaled)
    if (scaled) {
      survey <- survey |>
        dplyr::mutate(dplyr::across(
          dplyr::all_of(survey_variables(type = "all")), ~ . / 7.0
        ))
    }
    survey <- survey |>
      dplyr::rename_with(function(x) {
        ifelse(
          x %in% survey_variables(type = "emotions"),
          paste0("SR ", x),
          paste0("Survey ", x)
        )
      })
    reader <- aggregate_microexpression_data(
      microexpression_aggregator,
      microexpression_filters,
      scaled = scaled
    )
    filter(experiment_survey_table()) |>
      dplyr::left_join(participant_table(), by = c("Participant ID")) |>
      dplyr::left_join(product_table(), by = c("Product ID")) |>
      dplyr::left_join(
        survey,
        by = c(
          "Participant ID" = "Survey Participant ID",
          "Product ID" = "Survey Product ID"
        )
      ) |>
      dplyr::inner_join(reader, by = c("Participant ID", "Product ID"))
  }

#' @export
choice_set_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           scaled = TRUE) {
    # nolint start
    `Choice Participant ID` <- `Choice Product ID` <- `Product ID` <- NULL
    # nolint end
    product_survey_aggregate_microexpression_data(
      microexpression_aggregator, microexpression_filters, participant_filters,
      scaled
    ) |>
      dplyr::left_join(
        choice_table() |>
          dplyr::left_join(product_table(), by = c("Product ID")) |>
          dplyr::rename_with(function(x) paste0("Choice ", x)),
        by = c("Participant ID" = "Choice Participant ID")
      ) |>
      dplyr::mutate(`Choice` = `Product ID` == `Choice Product ID`)
  }

observed_choice_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           scaled = TRUE) {
    # nolint start
    `Choice` <- NULL
    # nolint end
    choice_set_survey_aggregate_microexpression_data(
      microexpression_aggregator, microexpression_filters, participant_filters,
      scaled
    ) |> dplyr::filter(`Choice`)
  }

ranking_survey_aggregate_microexpression_data <-
  function(microexpression_aggregator,
           microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters(),
           scaled = TRUE) {
    product_survey_aggregate_microexpression_data(
      microexpression_aggregator, microexpression_filters, participant_filters,
      scaled
    ) |>
      dplyr::left_join(ranking_table(), by = c("Participant ID", "Product ID"))
  }


#' @export
sample_counts <-
  function(microexpression_filters = default_microexpression_filters(),
           participant_filters = default_participant_filters()) {
    choice_set <- choice_set_survey_aggregate_microexpression_data(
      mean, microexpression_filters, participant_filters
    )
    preferences <- preferences_survey_aggregate_microexpression_data(
      mean, microexpression_filters, participant_filters
    )
    list(
      `Choice set obs` = nrow(choice_set),
      `Preferences obs` = nrow(preferences),
      `No. of participants` = preferences |>
        dplyr::select(`Participant ID`) |>
        dplyr::n_distinct()
    )
  }


maybe_select_participants <- function(participants, exposure_type) {
  if (is.null(participants)) {
    participants <- experiment_survey_data(exposure_type) |>
      dplyr::select(`Participant ID`) |>
      dplyr::distinct()
  } else {
    participants <- tibble::tibble(`Participant ID` = participants)
  }
  participants
}


#' @export
microexpression_rnn_choice_data <- function(reader,
                                            emotion_type,
                                            exposure_type,
                                            participants = NULL) {
  participants <- maybe_select_participants(participants, exposure_type)
  emotion_variables <- microexpression_variables(emotion_type)

  md <- microexpression_data(reader = reader, scaled = TRUE) |>
    dplyr::inner_join(participants, by = "Participant ID") |>
    dplyr::select(
      `Participant ID`, `Product ID`, `Time Point`,
      dplyr::all_of(emotion_variables)
    ) |>
    dplyr::arrange(`Participant ID`, `Product ID`, `Time Point`) |>
    dplyr::group_by(`Participant ID`, `Product ID`) |>
    dplyr::mutate(
      dplyr::across(
        all_of(emotion_variables),
        function(y) {
          nas <- is.na(y)
          if (!any(nas)) {
            return(y)
          }
          x <- seq_along(y)
          at <- which(nas)
          f <- y
          f[at] <- sapply(
            approx(x, y, xout = at, rule = 2)[["y"]],
            function(x) if (x < 0) 0 else if (x > 1) 1 else x
          )
          f
        }
      )
    ) |>
    dplyr::ungroup()
  md |>
    dplyr::distinct(`Participant ID`, `Product ID`, `Time Point`) |>
    tidyr::expand(`Participant ID`, `Product ID`, `Time Point`) |>
    dplyr::left_join(
      md,
      by = c("Participant ID", "Product ID", "Time Point")
    ) |>
    dplyr::left_join(
      choice_table() |>
        dplyr::rename(`Choice` = `Product ID`),
      by = "Participant ID"
    ) |>
    dplyr::mutate(
      dplyr::across(
        dplyr::all_of(emotion_variables), function(x) tidyr::replace_na(x, -1)
      )
    )
}

#' @export
survey_dl_choice_data <- function(survey_variable_type,
                                  exposure_type,
                                  emotion_type = "all",
                                  participants = NULL) {
  participants <- maybe_select_participants(participants, exposure_type)
  variables <- survey_variables(
    survey_variable_type,
    emotion_type = emotion_type
  )

  survey_data(scaled = TRUE) |>
    dplyr::inner_join(participants, by = "Participant ID") |>
    dplyr::select(
      `Participant ID`, `Product ID`,
      dplyr::all_of(variables)
    ) |>
    dplyr::left_join(
      choice_table() |>
        dplyr::rename(`Choice` = `Product ID`),
      by = "Participant ID"
    )
}

#' @export
microexpression_rnn_preferences_data <- function(reader,
                                                 emotion_type,
                                                 exposure_type,
                                                 participants = NULL) {
  participants <- maybe_select_participants(participants)
  emotion_variables <- microexpression_variables(emotion_type)

  md <- microexpression_data(reader = reader, scaled = TRUE) |>
    dplyr::inner_join(participants, by = "Participant ID") |>
    dplyr::select(
      `Participant ID`, `Product ID`, `Time Point`,
      dplyr::all_of(emotion_variables)
    ) |>
    dplyr::arrange(`Participant ID`, `Product ID`, `Time Point`) |>
    dplyr::group_by(`Participant ID`, `Product ID`) |>
    dplyr::mutate(
      dplyr::across(
        all_of(emotion_variables),
        function(y) {
          nas <- is.na(y)
          if (!any(nas)) {
            return(y)
          }
          x <- seq_along(y)
          at <- which(nas)
          f <- y
          f[at] <- sapply(
            approx(x, y, xout = at, rule = 2)[["y"]],
            function(x) if (x < 0) 0 else if (x > 1) 1 else x
          )
          f
        }
      )
    ) |>
    dplyr::ungroup()
  md |>
    dplyr::distinct(`Participant ID`, `Product ID`, `Time Point`) |>
    tidyr::expand(`Participant ID`, `Product ID`, `Time Point`) |>
    dplyr::left_join(
      md,
      by = c("Participant ID", "Product ID", "Time Point")
    ) |>
    dplyr::left_join(
      choice_table() |>
        dplyr::rename(`Choice` = `Product ID`),
      by = "Participant ID"
    ) |>
    dplyr::mutate(
      dplyr::across(
        dplyr::all_of(emotion_variables), function(x) tidyr::replace_na(x, -1)
      )
    )
}
