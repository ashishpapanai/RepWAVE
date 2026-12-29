# Rep counting benchmark

A rebuild of [RecoFit](https://www.microsoft.com/en-us/research/publication/recofit-using-wearable-sensor-find-recognize-count-repetitive-exercises/) (CHI 2014) with small decision trees, no neural network. A prototype: the apps don't use it yet.

```bash
# exercise_data.50.0000_multionly.mat (1.6 GB) from github.com/microsoft/Exercise-Recognition-from-Wearable-Sensors
pip install numpy scipy scikit-learn
bash Tests/recofit/run.sh path/to/exercise_data.50.0000_multionly.mat [work folder]
```

It prints a hash of all counts, then the accuracy. Same machine and library versions, same hash.

| Step | File |
|---|---|
| Read sessions and labels | `data.py` |
| 224 features per 5 s window | `features.py` |
| Linear set-finder | `finder.py` |
| End of set, live | `ending.py` |
| 90 simple counters | `votes.mjs`, `counter.mjs` |
| Trees choose the count | `rank.py` |
| The apps' current counter | `current.mjs` |
| Accuracy | `report.py` |

**Rules.** Five folds split by person; models, rep times and exercise statistics never include the person being scored. The end detector only uses motion up to the moment it decides. The count itself is not an input to the trees, because they would learn that people like round numbers. Design choices were made while looking at this dataset, so trust the external test more.

**External test, frozen.** Train on all of RecoFit with fold `-1`, then apply to a wrist dataset:

```bash
W=work X=mmfit_left; cd Tests/recofit
python3 external.py mmfit path/to/mm-fit $X l        # or: external.py cara path/to/CaRaCount $X
python3 features.py $X 0 1; python3 finder.py $W -1; python3 ending.py $W -1 $X
for i in 0 1 2 3 4; do node votes.mjs $X $i $W; node current.mjs $X $i; done
python3 rank.py $W -1 $X; python3 extreport.py $X
```

`degrade.py $X $X-25 25hz` (or `flipped`) makes a copy as a 25 Hz watch, or one worn the other way round, would record it. Run the steps after `external.py` on that copy.

A gyroscope is required: every supported watch has one.

For CaRa skip `features.py`, `ending.py` and `current.mjs`: it has single recordings, not workouts. MM-Fit curls alternate arms, so one wrist is scored on half the labelled count.

**Data.** RecoFit: CDLA-Permissive-2.0. CaRa: CC BY 4.0. MM-Fit sensor data: no licence stated, so research use only; don't ship anything trained on it. No data is stored here.
