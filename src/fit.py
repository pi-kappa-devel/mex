import pandas as pd
import numpy as np
import tensorflow as tf
import sqlite3


def make_participant_network(inputs, data_type):
    concat = tf.keras.layers.Concatenate(name="Participant_Input")(inputs)
    norm = tf.keras.layers.LayerNormalization(name="Participant_Normalization")(concat)
    dense1 = tf.keras.layers.Dense(64, activation="relu", name="Dense1")(norm)
    dropout1 = tf.keras.layers.Dropout(0.5)(dense1)
    dense2 = tf.keras.layers.Dense(32, activation="relu", name="Dense2")(dropout1)
    if data_type == "choices":
        output = tf.keras.layers.Dense(6, activation="softmax", name="Output")(dense2)
    elif data_type == "preferences":
        output = tf.keras.layers.Dense(1, activation="sigmoid", name="Output")(dense2)
    else:
        raise ValueError(f"Unhandled data type: {data_type}")
    return output


def make_rnn_subnetwork(me_input, sv_input, lstm_units, dense_units):
    name = me_input.name.split("_")[0]
    mask = tf.keras.layers.Masking(mask_value=-1, name=f"{name}_Masking")(me_input)
    lstm = tf.keras.layers.LSTM(
        lstm_units, name=f"{name}_LSTM", recurrent_dropout=0.5, dropout=0.5
    )(mask)
    norm = tf.keras.layers.LayerNormalization(name=f"{name}_Normalization")(lstm)
    concat = tf.keras.layers.Concatenate(name=f"{name}_Concat")([norm, sv_input])
    dense = tf.keras.layers.Dense(dense_units, activation="relu", name=f"{name}_Dense")(
        concat
    )
    dropout = tf.keras.layers.Dropout(0.5, name=f"{name}_Dropout")(dense)
    return dropout


def make_dense_subnetwork(input, units):
    name = input.name.split("_")[0]
    dense = tf.keras.layers.Dense(units, activation="relu", name=f"{name}_Dense")(input)
    dropout = tf.keras.layers.Dropout(0.5, name=f"{name}_Dropout")(dense)
    return dropout


def make_choice_rnn_model(gen):
    me_inputs = [
        tf.keras.layers.Input(
            shape=(gen.sequence_length, gen.no_emotion_cols), name=f"{product}_ME_Input"
        )
        for _, product in gen.product_names.items()
    ]
    sv_inputs = [
        tf.keras.layers.Input(shape=[gen.no_survey_cols], name=f"{product}_SV_Input")
        for _, product in gen.product_names.items()
    ]
    inputs = me_inputs + sv_inputs

    product_networks = [
        make_rnn_subnetwork(me_inputs[i], sv_inputs[i], 32, 32)
        for i in range(len(me_inputs))
    ]

    output = make_participant_network(product_networks, data_type=gen.data_type)

    model = tf.keras.models.Model(inputs=inputs, outputs=output)

    return model


def make_preference_rnn_model(gen):
    me_inputs = [
        tf.keras.layers.Input(
            shape=(gen.sequence_length, gen.no_emotion_cols), name="Left_ME_Input"
        ),
        tf.keras.layers.Input(
            shape=(gen.sequence_length, gen.no_emotion_cols), name="Right_ME_Input"
        ),
    ]
    sv_inputs = [
        tf.keras.layers.Input(shape=[gen.no_survey_cols], name="Left_SV_Input"),
        tf.keras.layers.Input(shape=[gen.no_survey_cols], name="Right_SV_Input"),
    ]

    side_networks = [
        make_rnn_subnetwork(me_inputs[i], sv_inputs[i], 128, 128)
        for i in range(len(me_inputs))
    ]

    output = make_participant_network(side_networks, data_type=gen.data_type)

    model = tf.keras.models.Model(inputs=me_inputs + sv_inputs, outputs=output)

    return model


def make_choice_dense_model(gen):
    inputs = [
        tf.keras.layers.Input(
            shape=[gen.no_emotion_cols + gen.no_survey_cols], name=f"{product}_Input"
        )
        for _, product in gen.product_names.items()
    ]

    product_networks = [
        make_dense_subnetwork(inputs[i], 64) for i in range(len(inputs))
    ]

    output = make_participant_network(product_networks, data_type=gen.data_type)

    model = tf.keras.models.Model(inputs=inputs, outputs=output)

    return model


def make_preference_dense_model(gen):
    inputs = [
        tf.keras.layers.Input(shape=[gen.no_left_features], name="Left_Input"),
        tf.keras.layers.Input(shape=[gen.no_right_features], name="Right_Input"),
    ]

    side_networks = [make_dense_subnetwork(inputs[i], 128) for i in range(len(inputs))]

    output = make_participant_network(side_networks, data_type="preferences")

    model = tf.keras.models.Model(inputs=inputs, outputs=output)

    return model


def make_model(train_gen, validation_fold, learning_rate=0.001):
    model_type = train_gen.model_type
    data_type = train_gen.data_type
    emotion_type = train_gen.emotion_type
    exposure_type = train_gen.exposure_type

    if model_type == "rnn" and data_type == "choices":
        model = make_choice_rnn_model(train_gen)
    elif model_type == "rnn" and data_type == "preferences":
        model = make_preference_rnn_model(train_gen)
    elif model_type == "dense" and data_type == "choices":
        model = make_choice_dense_model(train_gen)
    elif model_type == "dense" and data_type == "preferences":
        model = make_preference_dense_model(train_gen)
    elif model_type == "benchmark":

        def model():
            return None

    else:
        raise ValueError(
            f"Unhandled case: data_type={data_type}, model_type={model_type}"
        )

    model.data_type = data_type
    model.model_type = model_type
    model.emotion_type = emotion_type
    model.exposure_type = exposure_type
    model.validation_fold = validation_fold

    basename = (
        f"{data_type}_{model_type}_{emotion_type}_{exposure_type}_{validation_fold:02d}"
    )
    if model_type == "benchmark":
        model.filename = f"models/{basename}.feather"
    else:
        model.filename = f"models/{basename}.h5"
    model.logfile = f"logs/{basename}.log"

    if model_type != "benchmark":
        if data_type == "choices":
            loss = tf.keras.losses.CategoricalCrossentropy()
            metrics = [
                tf.keras.metrics.CategoricalAccuracy(),
                tf.keras.metrics.AUC(),
                tf.keras.metrics.Precision(),
                tf.keras.metrics.Recall(),
            ]
        elif data_type == "preferences":
            loss = tf.keras.losses.BinaryCrossentropy()
            metrics = [
                tf.keras.metrics.BinaryAccuracy(),
                tf.keras.metrics.AUC(),
                tf.keras.metrics.Precision(),
                tf.keras.metrics.Recall(),
            ]
        else:
            raise ValueError(f"Unhandled data type: {data_type}")
        model.compile(
            optimizer=tf.keras.optimizers.Adam(learning_rate),
            loss=loss,
            metrics=metrics,
        )

    return model


class LogModN(tf.keras.callbacks.Callback):
    def __init__(self, n):
        self.n = n
        self.best_train = 0
        self.best_valid = 0
        super().__init__()

    def report(self, epoch, logs):
        if epoch == 0:
            header = (
                f"| {'Epoch':>10} | {' | '.join([f'{k:>10}' for k in logs.keys()])} "
                f"| {'Best Train':>10} | {'Best Valid':>10} |"
            )
            print(header, flush=True)
        if (int(epoch) % self.n) == 0:
            new_best_train = ""
            new_best_valid = ""
            if "categorical_accuracy" in logs:
                if logs["categorical_accuracy"] > self.best_train:
                    self.best_train = logs["categorical_accuracy"]
                    new_best_train = "*"
                if logs["val_categorical_accuracy"] > self.best_valid:
                    self.best_valid = logs["val_categorical_accuracy"]
                    new_best_valid = "*"
            elif "binary_accuracy" in logs:
                if logs["binary_accuracy"] > self.best_train:
                    self.best_train = logs["binary_accuracy"]
                    new_best_train = "*"
                if logs["val_binary_accuracy"] > self.best_valid:
                    self.best_valid = logs["val_binary_accuracy"]
                    new_best_valid = "*"
            formatted_values = (
                [f"{int(epoch):10}"]
                + [f"{v:{max(10, len(k))}.4e}" for k, v in logs.items()]
                + [f"{new_best_train:>10}", f"{new_best_valid:>10}"]
            )
            values = f"| {' | '.join(formatted_values)} |"
            print(values, flush=True)

    def on_epoch_end(self, epoch, logs=None):
        self.report(epoch, logs)

    def on_train_end(self, logs=None):
        self.report(self.params["epochs"], logs)


class CheckpointModN(tf.keras.callbacks.ModelCheckpoint):
    def __init__(self, n, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.n = n

    def on_epoch_end(self, epoch, logs=None):
        if (epoch + 1) % self.n == 0:
            super().on_epoch_end(epoch, logs)


def make_train_callbacks(model):
    data_type = model.data_type
    if data_type == "choices":
        checkpoint_monitor = "categorical_accuracy"
        early_stopping_monitor = "val_categorical_accuracy"
    elif data_type == "preferences":
        checkpoint_monitor = "binary_accuracy"
        early_stopping_monitor = "val_binary_accuracy"
    else:
        raise ValueError(f"Unhandled data type: {data_type}")
    return [
        CheckpointModN(
            n=model.mod_n,
            filepath=model.filename,
            monitor=checkpoint_monitor,
            save_best_only=True,
        ),
        tf.keras.callbacks.LearningRateScheduler(
            lambda epoch, lr: float(lr * tf.math.exp(-0.01))
        ),
        tf.keras.callbacks.EarlyStopping(
            monitor=early_stopping_monitor,
            patience=int(0.01 * model.no_epochs),
            restore_best_weights=True,
        ),
        LogModN(model.mod_n),
    ]


def test_model(test_gen, validation_fold):
    model = make_model(test_gen, validation_fold)
    if test_gen.model_type != "benchmark":
        model = tf.keras.models.load_model(model.filename)
        test_metrics = model.evaluate(
            test_gen, verbose=0, batch_size=test_gen.batch_size, return_dict=True
        )
    else:
        test_metrics = pd.read_feather(model.filename)
    return test_metrics


def choices_sample_distribution(generator):
    return (
        pd.DataFrame({"Choice": generator.product_names.keys()})
        .join(
            (
                generator.sd.groupby("Choice")["Participant ID"].nunique()
                / generator.sd["Participant ID"].nunique()
            ).rename("Frequency"),
            on="Choice",
            how="left",
        )
        .fillna(0)
        .set_index("Choice")
    )


def preferences_sample_distribution(generator):
    avg1 = generator.fd.query("`Left Product ID`<`Right Product ID`")[
        "Preference"
    ].mean()
    return pd.DataFrame(
        {"Preference": [0, 1], "Frequency": [1 - avg1, avg1]}
    ).set_index("Preference")


def save_test_metrics(model, test_metrics):
    conn = sqlite3.connect("out/results.db")
    c = conn.cursor()
    if model.model_type == "benchmark":
        metrics = ["average_accuracy", "mode_accuracy"]
    elif model.data_type == "choices":
        metrics = ["loss", "categorical_accuracy", "auc", "precision", "recall"]
    elif model.data_type == "preferences":
        metrics = ["loss", "binary_accuracy", "auc", "precision", "recall"]
    else:
        raise ValueError(f"Unhandled data type: {model.data_type}")
    c.execute(
        """
        INSERT INTO results(
            data_type, model_type, emotion_type, exposure_type, validation_fold,
            """
        + ", ".join(metrics)
        + """)
        VALUES (?, ?, ?, ?, ?, """
        + ", ".join(["?"] * len(metrics))
        + """)
        ON CONFLICT(data_type, model_type, emotion_type, exposure_type, validation_fold)
        DO UPDATE SET
            """
        + ", ".join([f"{m}=excluded.{m}" for m in metrics]),
        (
            model.data_type,
            model.model_type,
            model.emotion_type,
            model.exposure_type,
            model.validation_fold,
            *test_metrics.values(),
        ),
    )
    conn.commit()
    conn.close()


def train_model(test_gen, train_gen, valid_gen, validation_fold):
    model = make_model(train_gen, validation_fold)
    print(f"Model: {model.filename}")
    model_type = train_gen.model_type

    model.no_epochs = 10000
    model.mod_n = 500

    if model_type != "benchmark":
        model.data_type = train_gen.data_type
        callbacks = make_train_callbacks(model)
        model.summary()

        model.fit(
            train_gen,
            validation_data=valid_gen,
            epochs=model.no_epochs,
            verbose=0,
            batch_size=train_gen.batch_size,
            callbacks=callbacks,
        )

        model = tf.keras.models.load_model(model.filename)
        test_metrics = model.evaluate(
            test_gen, verbose=0, batch_size=test_gen.batch_size, return_dict=True
        )
        print(f"Test Metrics:\n{test_metrics}")
        model.data_type = train_gen.data_type
        model.model_type = model_type
        model.emotion_type = train_gen.emotion_type
        model.exposure_type = train_gen.exposure_type
        model.validation_fold = validation_fold
        save_test_metrics(model, test_metrics)
    else:
        if train_gen.data_type == "choices":
            distribution = choices_sample_distribution
        elif train_gen.data_type == "preferences":
            distribution = preferences_sample_distribution
        else:
            raise ValueError(f"Unhandled data type: {model.data_type}")
        train_dist = distribution(train_gen).rename(
            columns={"Frequency": "Train Frequency"}
        )
        test_dist = distribution(test_gen).rename(
            columns={"Frequency": "Test Frequency"}
        )
        dist = train_dist.merge(test_dist, left_index=True, right_index=True)
        print(f"Average train and test {train_gen.data_type} distribution:\n{dist}")
        mean_accuracy = np.inner(dist["Train Frequency"], dist["Test Frequency"])
        print(f"Avg Accuracy: {mean_accuracy:.4f}")
        mode_accuracy = dist["Test Frequency"][dist["Train Frequency"].idxmax()]
        print(f"Mode Accuracy: {mode_accuracy:.4f}")
        dist.reset_index().to_feather(model.filename)
        save_test_metrics(
            model, {"average_accuracy": mean_accuracy, "mode_accuracy": mode_accuracy}
        )
