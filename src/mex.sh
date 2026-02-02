#!/bin/bash
#SBATCH --nodes=1
#SBATCH --time=2-23:59:00
#SBATCH --partition=
#SBATCH --gpus-per-node=
#SBATCH --ntasks=10
#SBATCH --cpus-per-task=10
#SBATCH --job-name=mex

RANDOM=42
NO_SEEDS=100
CURRENT_DIR=`pwd`
WORKING_DIR="${CURRENT_DIR}/.."
DATA_PATH="${WORKING_DIR}/out"
LOG_PATH="${WORKING_DIR}/logs"
FIGURE_PATH="${WORKING_DIR}/fig"

# module load R TensorFlow ImageMagick/7.1.0-37-GCCcore-11.3.0 GTK3/3.24.33-GCCcore-11.3.0

cd ${WORKING_DIR}
mkdir -p ${DATA_PATH}
mkdir -p ${LOG_PATH}
mkdir -p ${FIGURE_PATH}

cd ${CURRENT_DIR}

declare -a fold_seeds=()
for i in $(seq 1 ${NO_SEEDS}); do
    fold_seeds+=( $RANDOM )
done

declare -a data_types=("choices" "preferences")
declare -a model_types=("benchmark" "dense" "rnn")
declare -a exposure_types=("all" "picture" "video")
declare -a emotion_types=("core" "synthetic")

declare -a tasks=()

add_estimation_tasks () {
    export DATA_TYPE=$1
    export MODEL=$2
    export VALIDATION_FOLDS=$3
    for exposure_type in "${exposure_types[@]}"; do
        for emotion_type in "${emotion_types[@]}"; do
            for i in $(seq 1 ${VALIDATION_FOLDS}); do
                filename="${LOG_PATH}/${DATA_TYPE}_${MODEL}_${emotion_type}_${exposure_type}_$(printf "%02d" $i).log"
                if [ -f $filename ]; then
                    echo "Skipping estimation for ${filename%.*}"
                    continue
                fi
                LOG_FILE="${LOG_PATH}/${DATA_TYPE}_${MODEL}_${emotion_type}_${exposure_type}_$(printf "%02d" $i).log"
                echo "Adding task: ${LOG_FILE}"
                tasks+=("python3.10 mex.py execution_mode=estimation data_type=${DATA_TYPE} model_type=$MODEL emotion_type=$emotion_type exposure_type=$exposure_type validation_fold=$i seed=${fold_seeds[$i-1]} > '${LOG_FILE}'")
            done
        done
    done
}

no_validation_folds () {
    export DATA_TYPE=$1
    export MODEL=$2
    if [[ "${DATA_TYPE}" == "preferences" && "${MODEL}" == "rnn" ]]; then
        echo 10
    else
        echo 100
    fi
}

if [[ -z "${SLURM_NTASKS}" ]]; then
    SLURM_NTASKS=10
fi

for DATA_TYPE in "${data_types[@]}"; do
    for MODEL in "${model_types[@]}"; do
        add_estimation_tasks $DATA_TYPE $MODEL $(no_validation_folds $DATA_TYPE $MODEL)
    done
done

parallel -j $SLURM_NTASKS ::: "${tasks[@]}"

for DATA_TYPE in "${data_types[@]}"; do
    for MODEL in "${model_types[@]}"; do
        for exposure_type in "${exposure_types[@]}"; do
            for emotion_type in "${emotion_types[@]}"; do
                LOG_FILE="${LOG_PATH}/${DATA_TYPE}_${MODEL}_${emotion_type}_${exposure_type}_consolidation.log"
                python3.10 mex.py execution_mode=consolidation data_type=${DATA_TYPE} model_type=$MODEL emotion_type=$emotion_type exposure_type=$exposure_type > "${LOG_FILE}"
            done
        done
    done
done
