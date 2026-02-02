DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1  FROM pg_type t
    LEFT JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
    WHERE (t.typrelid = 0 OR (
        SELECT c.relkind = 'c' FROM pg_catalog.pg_class c
        WHERE c.oid = t.typrelid))
      AND NOT EXISTS(
        SELECT 1 FROM pg_catalog.pg_type el
        WHERE el.oid = t.typelem AND el.typarray = t.oid)
      AND n.nspname NOT IN ('pg_catalog', 'information_schema')
      AND t.typname = 'gender'
      AND n.nspname = 'exp24'
  ) THEN
    CREATE TYPE "exp24".gender AS ENUM ('Female',
                                 'Male',
                                 'Other');
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1  FROM pg_type t
    LEFT JOIN pg_catalog.pg_namespace n ON n.oid = t.typnamespace
    WHERE (t.typrelid = 0 OR (
        SELECT c.relkind = 'c' FROM pg_catalog.pg_class c
        WHERE c.oid = t.typrelid))
      AND NOT EXISTS(
        SELECT 1 FROM pg_catalog.pg_type el
        WHERE el.oid = t.typelem AND el.typarray = t.oid)
      AND n.nspname NOT IN ('pg_catalog', 'information_schema')
      AND t.typname = 'exposure_type'
      AND n.nspname = 'exp24'
  ) THEN
    CREATE TYPE "exp24".exposure_type AS ENUM ('Video',
                                 'Picture',
                                 'Mixed');
  END IF;
END $$;


DROP TABLE IF EXISTS "exp24"."participants" CASCADE;
CREATE TABLE IF NOT EXISTS "exp24"."participants"
(
    "Participant ID" SERIAL NOT NULL,
    "Gender" "exp24".gender,
    "Age" smallint,
    "Own Emotion Control 1" smallint,
    "Own Emotion Control 2" smallint,
    CONSTRAINT "participants_primary_key" PRIMARY KEY ("Participant ID")
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS "exp24"."participants" OWNER to mex;

INSERT INTO "exp24"."participants"
SELECT DISTINCT "Participant ID"::int ,
                CASE
                  WHEN "Gender" = '0' THEN 'Male'::"exp24"."gender"
                  WHEN "Gender" = '1' THEN 'Female'::"exp24"."gender"
                  ELSE 'Other'::"exp24"."gender"
                END "Gender",
                "Age"::smallint "Age",
                "Own Emotion Control 1"::smallint "Own Emotion Control 1",
                "Own Emotion Control 2"::smallint "Own Emotion Control 2"
FROM "exp24"."source_noldus"
ORDER BY "Participant ID"
ON CONFLICT DO NOTHING;


DROP TABLE IF EXISTS "exp24"."products" CASCADE;
CREATE TABLE IF NOT EXISTS "exp24"."products"
(
    "Product ID" SERIAL NOT NULL,
    "Product Name" text COLLATE pg_catalog."default",
    CONSTRAINT "products_primary_key" PRIMARY KEY ("Product ID"),
    CONSTRAINT "unique_products_name" UNIQUE ("Product Name")
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS "exp24"."products" OWNER to mex;

INSERT INTO "exp24"."products"("Product Name")
SELECT DISTINCT "Product ID" FROM "exp24"."source_noldus"
ON CONFLICT DO NOTHING;


DROP TABLE IF EXISTS "exp24"."noldus";
CREATE TABLE IF NOT EXISTS "exp24"."noldus"
(
    "Participant ID" integer NOT NULL,
    "Product ID" integer NOT NULL,
    "Time Point" time without time zone NOT NULL ,
    "Neutral" numeric,
    "Happy" numeric,
    "Sad" numeric,
    "Angry" numeric,
    "Surprised" numeric,
    "Scared" numeric,
    "Disgusted" numeric,
    "Contempt" numeric,
    "Valence" numeric,
    "Arousal" numeric,
    CONSTRAINT "noldus_primary_key" PRIMARY KEY ("Participant ID", "Product ID", "Time Point"),
    CONSTRAINT "noldus_participant_id_to_participants_participant_id" FOREIGN KEY ("Participant ID")
        REFERENCES "exp24"."participants" ("Participant ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID,
    CONSTRAINT "noldus_product_id_to_products_product_id" FOREIGN KEY ("Product ID")
        REFERENCES "exp24"."products" ("Product ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS "exp24"."noldus" OWNER to mex;

COMMENT ON COLUMN "exp24"."noldus"."Neutral" IS 'Noldus neutrality measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Happy" IS 'Noldus happiness measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Sad" IS 'Noldus sadness measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Angry" IS 'Noldus anger measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Surprised" IS 'Noldus surprise measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Scared" IS 'Noldus fear measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Disgusted" IS 'Noldus disgust measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Contempt" IS 'Noldus contempt measurement. Values in [0,1]. Core emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Valence" IS 'Noldus valence measurement. Values in [-1,1]. Synthetic emotion.';
COMMENT ON COLUMN "exp24"."noldus"."Arousal" IS 'Noldus arousal measurement. Values in [0,1]. Synthetic emotion.';

CREATE OR REPLACE FUNCTION "exp24"."curate_expression_measurment" ("measurment" text)
  RETURNS numeric AS $$
  SELECT CASE WHEN "measurment" in ('FIT_FAILED', '#REF!') THEN NULL ELSE "measurment"::numeric END;
$$
LANGUAGE SQL;

INSERT INTO "exp24"."noldus"
SELECT "so"."Participant ID"::int, "pr"."Product ID",
       "so"."Second"::time "Time Point",
       "exp24"."curate_expression_measurment"("so"."Neutral") "Neutral",
       "exp24"."curate_expression_measurment"("so"."Happy") "Happy",
       "exp24"."curate_expression_measurment"("so"."Sad") "Sad",
       "exp24"."curate_expression_measurment"("so"."Angry") "Angry",
       "exp24"."curate_expression_measurment"("so"."Surprised") "Surprised",
       "exp24"."curate_expression_measurment"("so"."Scared") "Scared",
       "exp24"."curate_expression_measurment"("so"."Disgusted") "Disgusted",
       "exp24"."curate_expression_measurment"("so"."Contempt") "Contempt",
       "exp24"."curate_expression_measurment"("so"."Valence") "Valence",
       "exp24"."curate_expression_measurment"("so"."Arousal") "Arousal"
FROM "exp24"."source_noldus" "so"
LEFT JOIN "exp24"."products" "pr" ON "pr"."Product Name" = "so"."Product ID"
ON CONFLICT DO NOTHING;


DROP TABLE IF EXISTS "exp24"."experiment_survey" CASCADE;
CREATE TABLE IF NOT EXISTS "exp24"."experiment_survey"
(
    "Participant ID" integer NOT NULL,
    "Product ID" integer NOT NULL,
    "Product in Ad" smallint,
    "Level of confidence" smallint,
    "Exposure Type" "exp24".exposure_type NOT NULL,
    CONSTRAINT "experiment_survey_primary_key" PRIMARY KEY ("Participant ID", "Product ID"),
    CONSTRAINT "experiment_survey_participant_id_fkey" FOREIGN KEY ("Participant ID")
        REFERENCES "exp24"."participants" ("Participant ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID,
    CONSTRAINT "experiment_survey_product_id_fkey" FOREIGN KEY ("Product ID")
        REFERENCES "exp24"."products" ("Product ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS "exp24"."experiment_survey" OWNER to mex;


CREATE OR REPLACE FUNCTION "exp24"."select_experiment_survey_data"("product" text)
  RETURNS SETOF "exp24"."experiment_survey"
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
stmt text;
BEGIN
  stmt := CONCAT('
  SELECT DISTINCT "so"."Participant ID"::int, "pr"."Product ID",
                  "so"."Product in Ad:', product, '"::smallint,
                  "so"."Level of confidence:', product, '"::smallint,
                  CASE WHEN "so"."Control: Picture (1) or Video (0)" = ''0'' THEN ''Video''
                       WHEN "so"."Control: Picture (1) or Video (0)" = ''1'' THEN ''Picture''
                       ELSE ''Mixed'' END::"exp24".exposure_type
  FROM "exp24"."source_noldus" "so"
  LEFT JOIN "exp24"."products" "pr" ON "pr"."Product Name" = "so"."Product ID"
  WHERE "pr"."Product Name" = ''', product, ''';'
  );
  RETURN QUERY EXECUTE stmt;
END
$BODY$;

INSERT INTO "exp24"."experiment_survey"
SELECT * FROM "exp24"."select_experiment_survey_data"('Twix') UNION
SELECT * FROM "exp24"."select_experiment_survey_data"('Ritter') UNION
SELECT * FROM "exp24"."select_experiment_survey_data"('Giotto') UNION
SELECT * FROM "exp24"."select_experiment_survey_data"('Milka') UNION
SELECT * FROM "exp24"."select_experiment_survey_data"('Mentos') UNION
SELECT * FROM "exp24"."select_experiment_survey_data"('Haribo')
ON CONFLICT DO NOTHING;


DROP TABLE IF EXISTS "exp24"."marketing_survey" CASCADE;
CREATE TABLE IF NOT EXISTS "exp24"."marketing_survey"
(
    "Participant ID" integer NOT NULL,
    "Product ID" integer NOT NULL,
    "Happy" smallint NOT NULL,
    "Sad" smallint NOT NULL,
    "Angry" smallint NOT NULL,
    "Surprised" smallint NOT NULL,
    "Scared" smallint NOT NULL,
    "Disgusted" smallint NOT NULL,
    "Contempt" smallint NOT NULL,
    "Neutral" smallint NOT NULL,
    "Valence" smallint NOT NULL,
    "Arousal" smallint NOT NULL,
    "I like it" smallint,
    "High quality" smallint,
    "Enjoyable" smallint,
    "Appetizing" smallint,
    "Purchase Intention 1" smallint,
    "Purchase Intention 2" smallint,
    "Purchase Intention 3" smallint,
    "Purchase Intention 4" smallint,
    "Ad watched before" smallint,
    "Product Knowledge" smallint,
    "Product Consumption" smallint,
    "Ad Likability" smallint,
    "Ad Effectiveness" smallint,
    "Product Rating" smallint,
    CONSTRAINT "marketing_survey_primary_key" PRIMARY KEY ("Participant ID", "Product ID"),
    CONSTRAINT "marketing_survey_participant_id_to_participants_participant_id" FOREIGN KEY ("Participant ID")
        REFERENCES "exp24"."participants" ("Participant ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID,
    CONSTRAINT "marketing_survey_product_id_to_products_product_id" FOREIGN KEY ("Product ID")
        REFERENCES "exp24"."products" ("Product ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS "exp24"."marketing_survey" OWNER to mex;

COMMENT ON COLUMN "exp24"."marketing_survey"."Happy" IS 'Product happiness survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Sad" IS 'Product sadness survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Angry" IS 'Product anger survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Surprised" IS 'Product surprise survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Scared" IS 'Product fear survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Disgusted" IS 'Product disgust survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Contempt" IS 'Product contempt survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Neutral" IS 'Product neutrality survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Valence" IS 'Product valence survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Arousal" IS 'Product arousal survey measurement. Question: Please indicate how well you felt the following when watching the ad [7=Very high Intensity, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."I like it" IS 'Product likability survey measurement. Question: Please rate your level of agreement with the following statements about the product featured in the ad [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."High quality" IS 'Product quality survey measurement. Question: Please rate your level of agreement with the following statements about the product featured in the ad [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Enjoyable" IS 'Product enjoyment survey measurement. Question: Please rate your level of agreement with the following statements about the product featured in the ad [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Appetizing" IS 'Product appetizingness survey measurement. Question: Please rate your level of agreement with the following statements about the product featured in the ad [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Purchase Intention 1" IS 'Product purchase intention survey measurement: If I accidentally bump into the product in the store, I''ll buy it. Question: Please rate your agreement with the following statements about the purchase of the product presented in the advertisement [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Purchase Intention 2" IS 'Product purchase intention survey measurement: I will search and buy the product the next time I am in a store that sells it. Question: Please rate your agreement with the following statements about the purchase of the product presented in the advertisement [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Purchase Intention 3" IS 'Product purchase intention survey measurement: I would recommend someone else to buy the product. Question: Please rate your agreement with the following statements about the purchase of the product presented in the advertisement [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Purchase Intention 4" IS 'Product purchase intention survey measurement: I am excited to try the product after watching the ad. Question: Please rate your agreement with the following statements about the purchase of the product presented in the advertisement [7=Strongly Agree, 1=Strongly Disagree].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Ad watched before" IS 'Question: Have you watched this ad before? [Yes, No, Maybe].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Product Knowledge" IS 'Question: Do you know the product featured in the ad? [7=Very much, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Product Consumption" IS 'Question: To what extent do you consume the advertised product? [7=Very much, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Ad Likability" IS 'Advertisement likability survey measurement. Question: How much do you like the ad? [7=Very much, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Ad Effectiveness" IS 'Advertisement effectiveness survey measurement. Question: How effective is the advertisement in your opinion? [7=Very much, 1=Not at all].';
COMMENT ON COLUMN "exp24"."marketing_survey"."Product Rating" IS 'Product rating survey measurement. Question: Based on the ad you watched, how would you rate the product overall? [7=Very good, 1=Very bad].';

CREATE OR REPLACE FUNCTION "exp24"."marketing_survey_columns"(product text)
  RETURNS text[]
  LANGUAGE SQL
AS $BODY$
  SELECT ARRAY_AGG("column_name")
  FROM "information_schema"."columns"
  WHERE "table_schema" = 'exp24'
    AND "table_name" = 'source_noldus'
    AND "column_name" ~ CONCAT('.*', product, '.*')
    AND "column_name" !~ '(Product in Ad:)|(Level of confidence:)|(Preference:)';
$BODY$;

CREATE OR REPLACE FUNCTION "exp24"."select_marketing_survey_data"("product" text)
  RETURNS SETOF "exp24"."marketing_survey"
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
cols text;
stmt text;
BEGIN
  WITH defs AS (
    SELECT CONCAT('"so"."',
                  UNNEST("exp24"."marketing_survey_columns"("product")),
                  '"::smallint "',
                  REGEXP_REPLACE(UNNEST("exp24"."marketing_survey_columns"("product")), 
                                 "product", ''), '"') "def"
  )
  SELECT ARRAY_TO_STRING(ARRAY_AGG("def"), ', ') FROM "defs"
  INTO cols;

  stmt := CONCAT('
  SELECT DISTINCT "so"."Participant ID"::int, "pr"."Product ID",',
                  cols, '
  FROM "exp24"."source_noldus" "so"
  LEFT JOIN "exp24"."products" "pr" ON "pr"."Product Name" = "so"."Product ID"
  WHERE "pr"."Product Name" = ''', product, ''';'
  );
  RETURN QUERY EXECUTE stmt;
END
$BODY$;

INSERT INTO "exp24"."marketing_survey"
SELECT * FROM "exp24"."select_marketing_survey_data"('Twix') UNION
SELECT * FROM "exp24"."select_marketing_survey_data"('Ritter') UNION
SELECT * FROM "exp24"."select_marketing_survey_data"('Giotto') UNION
SELECT * FROM "exp24"."select_marketing_survey_data"('Milka') UNION
SELECT * FROM "exp24"."select_marketing_survey_data"('Mentos') UNION
SELECT * FROM "exp24"."select_marketing_survey_data"('Haribo')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION "exp24"."make_product_preferences_table_name"(
  "column_name" text)
  RETURNS text
  LANGUAGE SQL
AS $BODY$
  SELECT REGEXP_REPLACE(column_name, '(: )|/', '_', 'g');
$BODY$;

CREATE OR REPLACE FUNCTION "exp24"."create_product_preferences_table"("comparisson" text)
  RETURNS VOID
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
"left" text := (REGEXP_MATCH("comparisson", 'Preference: (.*)/(.*)'))[1];
"right" text := (REGEXP_MATCH("comparisson", 'Preference: (.*)/(.*)'))[2];
"left_id" bigint;
"right_id" bigint;
"table_name" text := "exp24"."make_product_preferences_table_name"("comparisson");
stmt text;
BEGIN
  RAISE NOTICE 'Creating table %', "table_name";

  SELECT "Product ID" FROM "exp24"."products" WHERE "Product Name" = "left" INTO "left_id";
  SELECT "Product ID" FROM "exp24"."products" WHERE "Product Name" = "right" INTO "right_id";

  stmt := CONCAT('
  CREATE TABLE IF NOT EXISTS "exp24"."', "table_name", '" AS (
    SELECT DISTINCT "Participant ID"::int, ', "left_id", '::bigint "Left ID",
                    ', "right_id", '::bigint "Right ID",
                     CASE WHEN "Preference: ', "left", '/', "right", '" = ''', "left", '''
                       THEN 0 ELSE 1
                     END "Preference"
    FROM "exp24"."source_noldus");
  ALTER TABLE IF EXISTS "exp24"."', "table_name", '" OWNER TO "mex";'
  );
  EXECUTE stmt;
END
$BODY$;

CREATE OR REPLACE FUNCTION "exp24"."remove_binary_choice_table"("comparisson" text)
  RETURNS VOID
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
"table_name" text := "exp24"."make_product_preferences_table_name"("comparisson");
stmt text;
BEGIN
  RAISE NOTICE 'Deleting table %', "table_name";
  stmt := CONCAT('DROP TABLE IF EXISTS "exp24"."', "table_name", '";');
  EXECUTE stmt;
END
$BODY$;

CREATE OR REPLACE FUNCTION "exp24"."make_preferences_table"()
  RETURNS VOID
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
stmt text;
BEGIN
  PERFORM "exp24"."create_product_preferences_table"("column_name")
  FROM "information_schema"."columns"
  WHERE "table_schema" = 'exp24'
    AND "table_name" = 'source_noldus'
    AND "column_name" LIKE 'Preference%';

  RAISE NOTICE 'Creating preferences table';
  SELECT CONCAT('
  DROP TABLE IF EXISTS "exp24"."preferences";
  CREATE TABLE "exp24"."preferences" AS (
    SELECT *
    FROM "exp24"."', ARRAY_TO_STRING(ARRAY_AGG(
        "exp24"."make_product_preferences_table_name"("column_name")
    ), '" UNION  SELECT * FROM "exp24"."'), '");
  ALTER TABLE IF EXISTS "exp24"."preferences" OWNER TO "mex";'
  )
  FROM "information_schema"."columns"
  WHERE "table_schema" = 'exp24'
    AND "table_name" = 'source_noldus'
    AND "column_name" LIKE 'Preference%'
  INTO stmt;

  EXECUTE stmt;

  PERFORM "exp24"."remove_binary_choice_table"("column_name")
  FROM "information_schema"."columns"
  WHERE "table_schema" = 'exp24'
    AND "table_name" = 'source_noldus'
    AND "column_name" LIKE 'Preference%';
END
$BODY$;

SELECT "exp24"."make_preferences_table"();


CREATE OR REPLACE FUNCTION "exp24"."create_preferences_with_marketing_survey_view"()
  RETURNS VOID
  LANGUAGE PLPGSQL
AS $BODY$
DECLARE
"left_cols" text[];
"right_cols" text[];
stmt text;
BEGIN
  SELECT ARRAY_AGG(CONCAT('"lm"."', "column_name", '" "Left_Survey_', "column_name", '"')),
         ARRAY_AGG(CONCAT('"rm"."', "column_name", '" "Right_Survey_', "column_name", '"'))
  FROM "information_schema"."columns"
  WHERE "table_schema" = 'exp24'
    AND "table_name" = 'marketing_survey'
    AND "column_name" !~ 'ID$'
  INTO "left_cols", "right_cols";

  stmt := CONCAT('
  CREATE OR REPLACE VIEW "exp24"."preferences_with_marketing_survey" AS
  SELECT "pr"."Participant ID", "pr"."Left ID", "pr"."Right ID",
         "pr"."Preference",',
         ARRAY_TO_STRING("left_cols", ', '), ', ',
         ARRAY_TO_STRING("right_cols", ', '), '
  FROM "exp24"."preferences" "pr"
  LEFT JOIN "exp24"."marketing_survey" "lm" ON
    "pr"."Left ID" = "lm"."Product ID" AND
    "pr"."Participant ID" = "lm"."Participant ID"
  LEFT JOIN "exp24"."marketing_survey" "rm" ON
    "pr"."Right ID" = "rm"."Product ID" AND
    "pr"."Participant ID" = "rm"."Participant ID";'
  );
  EXECUTE stmt;
END
$BODY$;

SELECT "exp24"."create_preferences_with_marketing_survey_view"();


DROP TABLE IF EXISTS "exp24"."choices";
CREATE TABLE IF NOT EXISTS "exp24"."choices"
(
    "Participant ID" integer NOT NULL,
    "Product ID" integer NOT NULL,
    CONSTRAINT choices_pkey PRIMARY KEY ("Participant ID"),
    CONSTRAINT choices_participant_id_fkey FOREIGN KEY ("Participant ID")
        REFERENCES exp24.participants ("Participant ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID,
    CONSTRAINT choices_product_id_fkey FOREIGN KEY ("Product ID")
        REFERENCES exp24.products ("Product ID") MATCH SIMPLE
        ON UPDATE NO ACTION
        ON DELETE NO ACTION
        NOT VALID
)
TABLESPACE pg_default;
ALTER TABLE IF EXISTS exp24.choices OWNER to mex;

COMMENT ON COLUMN "exp24"."choices"."Product ID" IS 'Product ID of the chosen product. Question: You can now choose one of the products. You will get this product afterwards.';

INSERT INTO "exp24"."choices"
SELECT DISTINCT "Participant ID"::int, "pr"."Product ID"
FROM "exp24".source_noldus "so"
LEFT JOIN "exp24"."products" "pr" ON "pr"."Product Name" = "so"."Actual Choice";


CREATE OR REPLACE VIEW "exp24"."transitive_preferences" AS
WITH c2 AS (
  SELECT
    "Participant ID" pid,
    CASE
      WHEN "Left ID" < "Right ID" THEN "Left ID"
      ELSE "Right ID" END lid,
    CASE
      WHEN "Left ID" > "Right ID" THEN "Left ID"
      ELSE "Right ID" END rid, 
    CASE
      WHEN "Preference" = 0 THEN "Left ID"
      ELSE "Right ID" END t1,  
    CASE
      WHEN "Preference" = 1 THEN "Left ID"
      ELSE "Right ID" END t2
  FROM exp24.preferences
  ORDER by "Participant ID", lid, rid),
c3 AS (
  SELECT  c2.pid, c2.t1, c2.t2, r.t2 t3 FROM c2
  INNER JOIN c2 r ON c2.pid = r.pid AND c2.t2 = r.t1),
c4 AS (
  SELECT c3.*, r.t2 t4 FROM c3
  INNER JOIN c2 r ON c3.pid = r.pid AND c3.t3 = r.t1),
c5 AS (
  SELECT c4.*, r.t2 t5 FROM c4
  INNER JOIN c2 r ON c4.pid = r.pid AND c4.t4 = r.t1),
c6 AS (
  SELECT c5.*, r.t2 t6 FROM c5
  INNER JOIN c2 r ON c5.pid = r.pid AND c5.t5 = r.t1),
tr AS (
  SELECT c6.pid, COUNT(c6.pid) = 1 transitive FROM c6
  GROUP BY c6.pid)
SELECT
  c6.pid "Participant ID",
  c6.t1 "Choice 1", c6.t2 "Choice 2", c6.t3 "Choice 3",
  c6.t4 "Choice 4", c6.t5 "Choice 5", c6.t6 "Choice 6"
FROM c6
LEFT JOIN tr ON tr.pid = c6.pid
WHERE tr.transitive
