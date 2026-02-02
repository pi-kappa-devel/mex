import tensorflow as tf
import numpy as np
import pandas as pd

global rng


def set_rng_seed(seed):
    global rng
    rng = np.random.default_rng(seed)


def participant_samples(exposure_type, test_share, valid_share):
    participants = pd.read_csv("data/experiment_survey_data.csv")
    if exposure_type != "all":
        participants = participants.query(
            f'`Exposure Type` == "{exposure_type.capitalize()}"'
        )
    participants = participants["Participant ID"].unique().tolist()
    test_participants = rng.choice(
        participants, int(test_share * len(participants)), replace=False
    ).tolist()
    non_test_participants = np.setdiff1d(participants, test_participants).tolist()
    train_participants = rng.choice(
        non_test_participants,
        int((1 - valid_share) * len(non_test_participants)),
        replace=False,
    ).tolist()
    valid_participants = np.setdiff1d(
        non_test_participants, train_participants
    ).tolist()

    assert (
        np.setdiff1d(
            participants,
            np.concatenate([train_participants, valid_participants, test_participants]),
        ).size
        == 0
    ), "Participant train, test, and validation subset are not mutually exclusive"

    return test_participants, train_participants, valid_participants


def preference_data(generator):
    pt = (
        pd.read_csv("data/preferences.csv")
        .query(f"`Participant ID` in {generator.participants}")
        .rename(columns={"Left ID": "Left Product ID", "Right ID": "Right Product ID"})
    )
    rpt = pt.rename(
        columns={
            "Left Product ID": "Right Product ID",
            "Right Product ID": "Left Product ID",
        }
    )
    rpt["Preference"] = (pt["Preference"] != 1).astype(int)
    pt = pd.concat([pt, rpt], axis=0).sort_values(
        ["Participant ID", "Left Product ID", "Right Product ID"]
    )

    return pt


def microexpression_data(generator):
    md_keys = generator.sd_keys + ["Time Point"]
    md_cols = md_keys + generator.emotion_cols + ["Choice"]
    md = pd.read_csv("data/microexpression_rnn_choice_data.csv").query(
        f"`Participant ID` in {generator.participants}"
    )
    md = md[md_cols].sort_values(md_keys)
    assert (
        md.groupby("Participant ID")["Product ID"].nunique().unique()
        == generator.no_products
    ), "Expected same number of products per participant"

    md["Time Point"] = md.groupby(generator.sd_keys)["Time Point"].cumcount()
    no_time_points = md["Time Point"].max() + 1
    window_quotient = np.ceil(no_time_points / generator.sequence_length).astype(int)
    no_time_points = window_quotient * generator.sequence_length

    md = (
        md[generator.sd_keys]
        .drop_duplicates()
        .join(pd.DataFrame({"Time Point": np.arange(0, no_time_points)}), how="cross")
        .join(md.set_index(md_keys)[generator.emotion_cols], on=md_keys, how="left")
        .fillna(-1)
        .join(
            md[["Participant ID", "Choice"]]
            .drop_duplicates()
            .set_index("Participant ID"),
            on=["Participant ID"],
            how="left",
        )
    )

    no_windows = no_time_points - generator.sequence_length + 1

    md["PCount"] = md.groupby("Participant ID").ngroup()
    md["PPCount"] = md.groupby(generator.sd_keys).cumcount()

    md["PPSeqBegin"] = (md["PPCount"] - generator.sequence_length + 1).clip(lower=0)
    md["PPSeqEnd"] = (md["PPCount"]).clip(upper=no_windows - 1)

    md["SeqBegin"] = md["PPSeqBegin"] + md["PCount"] * no_windows
    md["SeqEnd"] = md["PPSeqEnd"] + md["PCount"] * no_windows

    return md, md_keys, md_cols, no_windows


class DataGenerator(tf.keras.utils.Sequence):
    def __init__(
        self,
        survey_variable_type,
        emotion_type,
        exposure_type,
        participants,
        shuffle=True,
    ):
        super().__init__()
        self.survey_variable_type = survey_variable_type
        self.emotion_type = emotion_type
        self.exposure_type = exposure_type
        self.participants = participants
        self.no_participants = len(self.participants)
        self.shuffle = shuffle

        products = (
            pd.read_csv("data/products.csv")
            .sort_values("Product ID")["Product Name"]
            .tolist()
        )
        self.product_names = {i + 1: product for i, product in enumerate(products)}
        self.no_products = len(self.product_names)

        core_emotions = [
            "Neutral",
            "Happy",
            "Sad",
            "Angry",
            "Surprised",
            "Scared",
            "Disgusted",
            "Contempt",
        ]
        synthetic_emotions = ["Valence", "Arousal"]
        self.all_emotions = core_emotions + synthetic_emotions
        if emotion_type == "core":
            self.emotion_cols = core_emotions
        elif emotion_type == "synthetic":
            self.emotion_cols = synthetic_emotions
        elif emotion_type == "all":
            self.emotion_cols = self.all_emotions
        self.no_emotion_cols = len(self.emotion_cols)

        self.sd_keys = ["Participant ID", "Product ID"]
        self.sd = (
            pd.read_csv("data/survey_dl_choice_data.csv")
            .query(f"`Participant ID` in {participants}")
            .sort_values(self.sd_keys)
        )
        if survey_variable_type == "product":
            self.sd = self.sd.drop(self.all_emotions + ["Choice"], axis=1)
        else:
            self.sd = self.sd.drop(
                np.setdiff1d(self.all_emotions, self.emotion_cols), axis=1
            )
        assert (
            self.sd.groupby("Participant ID")["Product ID"].nunique().unique()
            == self.no_products
        ), "Expected same number of products per participant"

        self.survey_cols = [
            col for col in self.sd.columns if col not in self.sd_keys + ["Choice"]
        ]
        self.no_survey_cols = len(self.survey_cols)


class RNNChoiceDataGenerator(DataGenerator):
    def __init__(
        self,
        reader,
        survey_variable_type,
        emotion_type,
        exposure_type,
        sequence_length,
        participants,
        shuffle=True,
    ):
        super().__init__(
            survey_variable_type, emotion_type, exposure_type, participants, shuffle
        )
        self.data_type = "choices"
        self.model_type = "rnn"
        self.reader = reader
        self.sequence_length = sequence_length
        self.batch_size = 256

        self.md, self.md_keys, self.md_cols, self.no_windows = microexpression_data(
            self
        )

        self.indices = np.arange(self.__len__())
        self.on_epoch_end()

    def __len__(self):
        return np.ceil((self.md["SeqBegin"].max() + 1) / self.batch_size).astype(int)

    def __getitem__(self, sbindex):
        bindex = self.indices[sbindex]
        ibegin = bindex * self.batch_size
        iend = np.minimum((bindex + 1) * self.batch_size, self.md["SeqBegin"].max())
        indices = np.arange(ibegin, iend)
        rng.shuffle(indices)
        mds = pd.concat(
            [
                self.md.query(f"SeqBegin <= {index} and SeqEnd >= {index}")
                for index in indices
            ]
        )
        sds = mds.iloc[np.arange(0, mds.shape[0], self.sequence_length)].join(
            self.sd.set_index(self.sd_keys), on=self.sd_keys, how="left"
        )
        lpos = np.arange(0, mds.shape[0], self.sequence_length * self.no_products)
        lds = mds.iloc[lpos]["Choice"].to_numpy()
        me_features = {
            f"{product}_ME_Input": tf.convert_to_tensor(
                mds[mds["Product ID"] == key][self.emotion_cols]
                .to_numpy()
                .reshape(-1, self.sequence_length, self.no_emotion_cols),
                dtype=tf.float32,
            )
            for key, product in self.product_names.items()
        }
        sv_features = {
            f"{product}_SV_Input": tf.convert_to_tensor(
                sds[sds["Product ID"] == key][self.survey_cols]
                .to_numpy()
                .reshape(-1, self.no_survey_cols),
                dtype=tf.float32,
            )
            for key, product in self.product_names.items()
        }
        X = me_features | sv_features
        y = np.zeros((len(lds), self.no_products), dtype=np.int32)
        y[np.arange(len(lds)), lds - 1] = 1
        y = tf.convert_to_tensor(y)
        return X, y

    def on_epoch_end(self):
        if self.shuffle:
            self.indices = rng.permutation(self.indices)


class DenseChoiceDataGenerator(DataGenerator):
    def __init__(self, emotion_type, exposure_type, participants, shuffle=True):
        super().__init__("all", emotion_type, exposure_type, participants, shuffle)
        self.data_type = "choices"
        self.model_type = "dense"
        self.batch_size = 1
        self.survey_cols = np.setdiff1d(self.survey_cols, self.emotion_cols).tolist()
        self.no_survey_cols = len(self.survey_cols)

        self.indices = np.arange(self.__len__())
        self.on_epoch_end()

    def __len__(self):
        return self.sd.shape[0] // self.no_products

    def __getitem__(self, index):
        sindex = self.indices[index]
        sds = self.sd.iloc[sindex * self.no_products : (sindex + 1) * self.no_products]
        assert (
            sds["Product ID"].nunique() == self.no_products
        ), f"survey products {sds['Product ID'].nunique()} != {self.no_products}"
        X = {}
        for key, product in self.product_names.items():
            X[f"{product}_Input"] = tf.convert_to_tensor(
                sds[sds["Product ID"] == key]
                .drop(self.sd_keys + ["Choice"], axis=1)
                .to_numpy()
                .reshape(1, self.no_survey_cols + self.no_emotion_cols),
                dtype=tf.float32,
            )
        y = np.zeros((1, self.no_products), dtype=np.int32)
        y[0, sds["Choice"].to_numpy()[0] - 1] = 1
        y = tf.convert_to_tensor(y)
        return X, y

    def on_epoch_end(self):
        if self.shuffle:
            self.indices = rng.permutation(self.indices)


class RNNPreferenceDataGenerator(DataGenerator):
    def __init__(
        self,
        reader,
        survey_variable_type,
        emotion_type,
        exposure_type,
        sequence_length,
        participants,
        shuffle=True,
    ):
        super().__init__(
            survey_variable_type, emotion_type, exposure_type, participants, shuffle
        )
        self.data_type = "preferences"
        self.model_type = "rnn"
        self.reader = reader
        self.sequence_length = sequence_length
        self.batch_size = 1024

        self.fd_keys = ["Participant ID", "Left Product ID", "Right Product ID"]
        self.fd = preference_data(self).reset_index(drop=True)

        self.md, self.md_keys, self.md_cols, self.no_windows = microexpression_data(
            self
        )

        self.sample_size = self.fd.shape[0] * self.no_windows

        self.indices = np.arange(self.__len__())
        self.on_epoch_end()

    def __len__(self):
        return np.ceil(self.sample_size / self.batch_size).astype(int)

    def __getitem__(self, sbindex):
        bindex = self.indices[sbindex]
        ibegin = bindex * self.batch_size
        iend = np.minimum((bindex + 1) * self.batch_size, self.sample_size)
        indices = np.arange(ibegin, iend)
        rng.shuffle(indices)
        findices = indices // self.no_windows
        windices = indices % self.no_windows
        fds = self.fd.iloc[findices]
        lds = fds.rename({"Left Product ID": "Product ID"}, axis=1)[self.sd_keys]
        rds = fds.rename({"Right Product ID": "Product ID"}, axis=1)[self.sd_keys]
        X = {
            "Left_ME_Input": tf.convert_to_tensor(
                pd.concat(
                    [
                        self.md.query(
                            f"PPSeqBegin <= {windex} and PPSeqEnd >= {windex} and"
                            f'`Participant ID` == {lds.iloc[i]["Participant ID"]} and'
                            f'`Product ID` == {lds.iloc[i]["Product ID"]}'
                        )[self.emotion_cols]
                        for i, windex in enumerate(windices)
                    ]
                )
                .to_numpy()
                .reshape(-1, self.sequence_length, self.no_emotion_cols),
                dtype=tf.float32,
            ),
            "Right_ME_Input": tf.convert_to_tensor(
                pd.concat(
                    [
                        self.md.query(
                            f"PPSeqBegin <= {windex} and PPSeqEnd >= {windex} and"
                            f'`Participant ID` == {rds.iloc[i]["Participant ID"]} and'
                            f'`Product ID` == {rds.iloc[i]["Product ID"]}'
                        )[self.emotion_cols]
                        for i, windex in enumerate(windices)
                    ]
                )
                .to_numpy()
                .reshape(-1, self.sequence_length, self.no_emotion_cols),
                dtype=tf.float32,
            ),
            "Left_SV_Input": tf.convert_to_tensor(
                lds.join(self.sd.set_index(self.sd_keys), on=self.sd_keys, how="left")[
                    self.survey_cols
                ]
                .to_numpy()
                .reshape(-1, self.no_survey_cols),
                dtype=tf.float32,
            ),
            "Right_SV_Input": tf.convert_to_tensor(
                rds.join(self.sd.set_index(self.sd_keys), on=self.sd_keys, how="left")[
                    self.survey_cols
                ]
                .to_numpy()
                .reshape(-1, self.no_survey_cols),
                dtype=tf.float32,
            ),
        }
        y = tf.convert_to_tensor(fds["Preference"].to_numpy())

        return X, y

    def on_epoch_end(self):
        if self.shuffle:
            self.indices = rng.permutation(self.indices)


class DensePreferenceDataGenerator(DataGenerator):
    def __init__(self, emotion_type, exposure_type, participants, shuffle=True):
        super().__init__("all", emotion_type, exposure_type, participants, shuffle)
        self.data_type = "preferences"
        self.model_type = "dense"

        self.fd_keys = ["Participant ID", "Left Product ID", "Right Product ID"]
        lsd_keys = ["Participant ID", "Left Product ID"]
        rlsd_keys = ["Participant ID", "Right Product ID"]
        pt = preference_data(self)

        self.fd = (
            pt.join(
                self.sd.drop("Choice", axis=1)
                .rename(
                    columns={col: f"Left {col}" for col in self.survey_cols}
                    | {"Product ID": "Left Product ID"}
                )
                .set_index(lsd_keys),
                on=lsd_keys,
                how="inner",
            )
            .join(
                self.sd.drop("Choice", axis=1)
                .rename(
                    columns={col: f"Right {col}" for col in self.survey_cols}
                    | {"Product ID": "Right Product ID"}
                )
                .set_index(rlsd_keys),
                on=rlsd_keys,
                how="inner",
            )
            .sort_values(self.fd_keys)
        )
        self.fd_features = self.fd.columns.difference(
            self.fd_keys + ["Preference"]
        ).tolist()
        self.fd_left_features = [
            col for col in self.fd_features if col.startswith("Left")
        ]
        self.no_left_features = len(self.fd_left_features)
        self.fd_right_features = [
            col for col in self.fd_features if col.startswith("Right")
        ]
        self.no_right_features = len(self.fd_right_features)
        self.batch_size = self.fd.groupby("Participant ID").size().unique()[0]
        self.indices = np.arange(self.__len__())
        self.on_epoch_end()

    def __len__(self):
        return self.fd.shape[0] // self.batch_size

    def __getitem__(self, index):
        sindex = self.indices[index]
        sbegin = sindex * self.batch_size
        send = (sindex + 1) * self.batch_size
        sds = self.fd.iloc[sbegin:send].sample(frac=1)
        X = {
            "Left_Input": tf.convert_to_tensor(
                sds[self.fd_left_features]
                .to_numpy()
                .reshape(self.batch_size, self.no_left_features),
                dtype=tf.float32,
            ),
            "Right_Input": tf.convert_to_tensor(
                sds[self.fd_right_features]
                .to_numpy()
                .reshape(self.batch_size, self.no_right_features),
                dtype=tf.float32,
            ),
        }
        y = tf.convert_to_tensor(sds["Preference"].to_numpy())
        return X, y

    def on_epoch_end(self):
        if self.shuffle:
            self.indices = rng.permutation(self.indices)


def make_generators(
    data_type,
    model_type,
    reader,
    survey_variable_type,
    emotion_type,
    exposure_type,
    seq_length,
    test_participants,
    train_participants,
    valid_participants,
):
    if model_type == "rnn":
        args = (reader, survey_variable_type, emotion_type, exposure_type, seq_length)
        if data_type == "choices":
            generate_data = RNNChoiceDataGenerator
        elif data_type == "preferences":
            generate_data = RNNPreferenceDataGenerator
        else:
            raise ValueError(f"Unhandled data type {model_type}")
    elif model_type == "dense" or model_type == "benchmark":
        args = (emotion_type, exposure_type)
        if data_type == "choices":
            generate_data = DenseChoiceDataGenerator
        elif data_type == "preferences":
            generate_data = DensePreferenceDataGenerator
        else:
            raise ValueError(f"Unhandled data type {model_type}")
    else:
        raise ValueError(f"Unhandled data type {model_type}")

    train_args = args + (train_participants,)
    train_gen = generate_data(*train_args)
    valid_args = args + (valid_participants,)
    valid_gen = generate_data(*valid_args)
    test_args = args + (test_participants,)
    test_gen = generate_data(*test_args)
    if model_type == "benchmark":
        train_gen.model_type = "benchmark"
        valid_gen.model_type = "benchmark"
        test_gen.model_type = "benchmark"

    return test_gen, train_gen, valid_gen
