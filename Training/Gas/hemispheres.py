import numpy as np
import torch


def vertical(names):
    return [i for i, name in enumerate(names) if name in ('view', 'height', 'up')]


def paired(names, probes):
    sites = list(map(tuple, probes))
    start = len(names) - len(sites)
    for i, (axis, distance, point) in enumerate(sites):
        if axis == 'up':
            opposite = sites.index((axis, -distance, point))
            if distance > 0:
                yield start + i, start + opposite


def bounds(x, low, high, names, pairs):
    for i in vertical(names):
        limit = np.quantile(np.abs(x[:, i]), .9996)
        low[i], high[i] = -limit, limit
    for a, b in pairs:
        lo, hi = np.quantile(x[:, [a, b]], [.0002, .9998])
        low[a] = low[b] = lo
        high[a] = high[b] = hi


def moments(x, mean, deviation, names, pairs):
    for i in vertical(names):
        mean[i] = 0.0
        deviation[i] = max(.025, np.sqrt(np.mean(np.square(x[:, i]), dtype='d')))
    for a, b in pairs:
        samples = x[:, [a, b]]
        mean[a] = mean[b] = samples.mean(dtype='d')
        deviation[a] = deviation[b] = max(.025, samples.std(dtype='d'))


def reflect(batch, axes, pairs):
    # Reflecting the vertical axis swaps the two escape probabilities.
    sign = torch.randint(2, (len(batch),), dtype=batch.dtype) * 2.0 - 1.0
    for axis in axes:
        batch[:, axis] *= sign
    for a, b in [*pairs, (-4, -3)]:
        above = batch[:, a].clone()
        below = batch[:, b].clone()
        batch[:, a] = torch.where(sign > 0, above, below)
        batch[:, b] = torch.where(sign > 0, below, above)
