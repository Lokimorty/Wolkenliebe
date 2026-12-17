"""Train a smoke or exhaust lighting model."""

import argparse
import json
from pathlib import Path

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

import phase
import hemispheres

root = Path(__file__).resolve().parent


class Light(nn.Module):
    def __init__(self, inputs, width, layers):
        super().__init__()
        sizes = [inputs] + [width] * (layers - 1)
        self.hidden = nn.ModuleList(nn.Linear(size, width) for size in sizes)
        self.energy = nn.Linear(width, 4)

    def forward(self, x):
        for layer in self.hidden:
            x = F.hardswish(layer(x))
        return self.energy(x)


def samples(kind, layout):
    batches = []
    for name in layout['batches']:
        with np.load(root/'data'/kind/name) as batch:
            batches.append(batch['rays'])
    data = np.concatenate(batches).astype('f')
    return data[:, :-5].copy(), data[:, -5:-1].copy(), data[:, -1].clip(0, 1)


def prepare(kind, layout, pairs):
    x, energy, opacity = samples(kind, layout)
    low, high = np.quantile(x, [.0002, .9998], axis=0).astype('f')
    if layout['training']['reflect']:
        hemispheres.bounds(x, low, high, layout['names'], pairs)
    x = np.clip(x, low, high)
    # The shader restores the angular factor after inference.
    cosine = x[:, layout['names'].index('cos')]
    energy[:, 0] /= .04 * (.45 + .55 * phase.relative(cosine))
    mean = x.mean(axis=0, dtype='d').astype('f')
    deviation = np.maximum(x.std(axis=0, dtype='d'), .025).astype('f')
    if layout['training']['reflect']:
        hemispheres.moments(x, mean, deviation, layout['names'], pairs)
    x -= mean
    x /= deviation
    weight = .15 + .85 * opacity**.65
    records = torch.from_numpy(np.column_stack([x, energy, weight]))
    calibration = dict(low=low, high=high, mean=mean, deviation=deviation)
    return records, calibration


def objective(model, batch, power, solar):
    target = batch[:, -5:-1]
    weight = batch[:, -1]
    predicted = model(batch[:, :-5])
    escape = (target[:, 1] + target[:, 2]).clamp(max=1.)
    sky = target[:, 1] / escape.clamp(min=1e-7)
    probabilities = torch.stack((escape, sky, target[:, 3]), dim=1)
    terms = F.binary_cross_entropy_with_logits(predicted[:, 1:], probabilities, reduction='none')
    indirect = F.softplus(predicted[:, 0])
    bounce = (indirect - target[:, 0]).square() / (.14 + indirect.detach()).pow(power)
    return (weight * (solar*bounce + terms[:, 0]*2.0 + terms[:, 1]*escape*2.0 + terms[:, 2]*1.6)).mean()


def fit(kind, output, threads):
    layout = json.loads((root/'inputs.json').read_text())[kind]
    recipe = layout['training']
    axes = hemispheres.vertical(layout['names'])
    pairs = list(hemispheres.paired(layout['names'], layout['probes'])) if recipe['reflect'] else []
    torch.set_num_threads(threads)
    torch.manual_seed(recipe['seed'])
    records, calibration = prepare(kind, layout, pairs)
    if len(records) != layout['rays']:
        raise ValueError(f'Incomplete training set for {kind}')
    print(f'{kind} uses {len(records):,} path samples in {layout["cameras"]} views', flush=True)
    model = Light(len(layout['names']), recipe['width'], recipe['layers'])
    optimizer = torch.optim.AdamW(model.parameters(), lr=.002, weight_decay=.002)
    size = recipe['size']
    steps = len(records) // size
    schedule = torch.optim.lr_scheduler.OneCycleLR(
        optimizer, max_lr=.0045, epochs=recipe['epochs'], steps_per_epoch=steps,
        pct_start=.09, div_factor=6, final_div_factor=30,
    )
    for epoch in range(recipe['epochs']):
        order = torch.randperm(len(records))
        for indices in order[:steps*size].split(size):
            batch = torch.index_select(records, 0, indices)
            if recipe['reflect']:
                hemispheres.reflect(batch, axes, pairs)
            loss = objective(model, batch, recipe['power'], recipe['solar'])
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            optimizer.step()
            schedule.step()
        if (epoch + 1) % 10 == 0:
            print(f'Epoch {epoch + 1} of {recipe["epochs"]}', flush=True)
    weights = {k: v.detach().numpy() for k, v in model.state_dict().items()}
    if not all(np.isfinite(a).all() for a in weights.values()):
        raise ValueError('Nonfinite coefficients')
    output.mkdir(exist_ok=True, parents=True)
    target = output/f'{kind}.npz'
    np.savez(target, **calibration, **weights, **recipe, rays=len(records),
             names=layout['names'], cameras=layout['cameras'])
    print('Wrote', target)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kind', choices=['Smoke', 'Exhaust'])
    parser.add_argument('--output', type=Path, default=root/'trained')
    parser.add_argument('--threads', type=int, default=3)
    fit(**vars(parser.parse_args()))
