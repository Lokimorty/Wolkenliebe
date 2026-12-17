"""Fit the sky escape estimates for cloud samples beyond the solar tangent."""

from pathlib import Path

import numpy as np


def moments(model):
    path = Path(__file__).parent / "data" / f"{model}.npz"
    with np.load(path) as archive:
        # A stride of seven cycles through all four positions across ray pairs.
        samples = archive["samples"][::7].astype(np.float32)
        fields = archive["fields"]
    samples = samples[samples[:, -6] > 0]
    column = dict(zip(fields, samples[:, :-11].T, strict=True))
    height = column["height"]
    view = column["viewUp"]
    shape = column["profile"]
    rise = column["upperMass"] - column["lowerMass"]
    bias = np.ones_like(height)
    if model == "upper":
        terms = [bias, height, view, shape, rise, view * shape, column["through"]]
    if model in ("water", "canopy"):
        terms = [bias, height, shape, rise, view * shape, column["sphere380MassRise"], column["localDensity"]]
    basis = np.column_stack(terms).astype(np.float64)
    sky = samples[:, -8]
    weight = samples[:, -6]
    weighted = basis.T * (weight / weight.sum())
    return weighted @ basis, weighted @ sky


def fit(*models):
    gram, projection = zip(*(moments(model) for model in models), strict=True)
    return np.linalg.solve(sum(gram), sum(projection))


if __name__ == "__main__":
    print("Upper", fit("upper").round(5))
    print("Water", fit("water", "canopy").round(5))
