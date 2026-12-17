"""Train a cloud lighting model for one layer."""

import argparse
from pathlib import Path
import time

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

import phase

root = Path(__file__).resolve().parent
scale = np.array([0.025, 0.035, 0.020], dtype=np.float32)


class Scattering(nn.Module):
    """Predict solar transmission, three zones of scattered light and sky visibility."""

    def __init__(self, recipe):
        super().__init__()
        self.spatial = len(recipe["space"])
        self.split = self.spatial - int(recipe.get("detail", 0))
        width = int(recipe["wide"])
        sizes = [self.split] + [width] * (int(recipe["layers"]) - 1)
        self.hidden = nn.ModuleList(nn.Linear(size, width) for size in sizes)
        self.beam = nn.Linear(width, 4)
        self.angular = nn.Linear(width + len(recipe["rays"]), width)
        self.energy = nn.Linear(width, 4)
        self.bearing = nn.Linear(width, 4)

        self.focus = None
        if "branch" in recipe:
            branch = int(recipe["branch"])
            self.focus = nn.Linear(width + self.spatial - self.split, branch)
            self.correction = nn.Linear(branch, 1)

    def forward(self, x):
        local = x[:, : self.split]
        for layer in self.hidden:
            local = F.hardswish(layer(local))
        incoming = self.beam(local)
        view = x[:, self.spatial : -1]
        hidden = F.hardswish(self.angular(torch.cat((local, view), dim=1)))
        field = self.energy(hidden)

        if self.focus is not None:
            point = torch.cat((local, x[:, self.split : self.spatial]), dim=1)
            correction = self.correction(F.hardswish(self.focus(point)))
            incoming = incoming + F.pad(correction, (0, 3))

        lobe = 1 + torch.sigmoid(incoming[:, 1:]) * (x[:, -1:] - 1)
        light = F.softplus(field[:, :3]) * lobe
        return light, torch.sigmoid(field[:, 3]), incoming[:, 0], self.bearing(hidden)


def normalize(x):
    low, high = np.quantile(x, [0.0001, 0.9999], axis=0).astype(np.float32)
    np.clip(x, low, high, out=x)
    mean = x.mean(axis=0, dtype=np.float64).astype(np.float32)
    deviation = x.std(axis=0, dtype=np.float64).astype(np.float32).clip(1e-4)
    x -= mean
    x /= deviation
    return dict(low=low, high=high, mean=mean, deviation=deviation)


def targets(labels):
    # The first three input labels store cumulative radiance.
    labels[:, 1] = np.maximum(labels[:, 0], labels[:, 1])
    labels[:, 1:3] = np.diff(labels[:, :3], axis=1)
    labels[:, :3] /= scale

    # The last four channels train the auxiliary direction head.
    labels[:, 7:9] /= scale[1]
    labels[:, 9:] /= scale[2]
    return torch.from_numpy(labels)


def radiance(prediction, target, variance, poisson):
    if poisson:
        return 2 * (prediction - target * torch.log(prediction.clamp_min(1e-8)))
    return (prediction - target).square() / (variance + prediction.detach())


def single_scattering(cosine):
    g, alpha = phase.g, phase.alpha
    width = (1 + g * g - 2 * g * cosine) ** 1.5
    shape = (1 + alpha * cosine**2) / (1 + alpha * (1 + 2 * g * g) / 3)
    return ((1 - g * g) / (4 * np.pi * 0.08)) * shape / width


def neighbors(
    zones,
    truth,
    weight,
    gradient,
    integrate,
    proximity=None,
    strength=0.0,
    middle=0.0,
    far=0.0,
    exponent=1.0,
    slopes=0.0,
    near=0.0,
):
    # Each group contains two opacity samples on each of two parallel rays.
    predicted = zones.sum(dim=1)
    expected = truth.sum(dim=1)
    active = (weight > 0).reshape(-1, 2, 2)
    differences = (predicted - expected).reshape(-1, 2, 2)
    error = (active * differences).mean(dim=2)
    light = (active * predicted.detach().reshape(-1, 2, 2)).mean(dim=2)
    confidence = weight.reshape(-1, 4).mean(dim=1) / (0.28 + light.mean(dim=1))
    slope = error[:, 0] - error[:, 1]
    both = active.any(dim=2).all(dim=1)
    cost = integrate * error.square().mean(dim=1) + gradient * both * slope.square()
    if proximity is not None:
        def variation(light, window):
            a, b, c, d = light.reshape(-1, 4).unbind(dim=1)
            difference = torch.stack([a - b, a - c, a - d, b - c, b - d, c - d], dim=1)
            return (window * difference.square()).mean(dim=1)

        local = proximity.pow(exponent) if exponent != 1 else proximity
        if strength:
            cost = cost + strength * variation(predicted, local)
        if near:
            cost = cost + near * variation(zones[:, 0], local)
        if slopes:
            # Equal quantiles isolate the difference between rays.
            a, b = differences.unbind(dim=1)
            error = (a - b).square()
            nearError = (zones[:, 0] - truth[:, 0]).reshape(-1, 2, 2)
            x, y = nearError.unbind(dim=1)
            combined = error + 0.4 * (x - y).square()
            cost = cost + slopes * (local[:, 1:5:3] * combined).mean(dim=1)
        if middle:
            cost = cost + middle * variation(zones[:, 1], local)
        if far:
            cost = cost + far * variation(zones[:, 2], proximity)
    return (confidence * cost).mean()


def lighting_groups(x, fields):
    bins = dict(
        sunUp=(0.25, 0.55),
        viewSun=(-0.65, -0.1, 0.65),
        viewUp=(-0.3, 0.3),
        sunDepth=(0.6, 2.6),
        diffuseMean=(0.3, 0.65),
    )
    index = np.zeros(len(x), dtype=np.int64)
    count = 1
    for name, edges in bins.items():
        value = x[:, list(fields).index(name)]
        index += count * np.searchsorted(edges, value)
        count *= len(edges) + 1
    return torch.from_numpy(index), count


def calibration(prediction, weight, identity, count, measured):
    residual = weight * (prediction - measured)
    variance = weight * (0.18 + prediction.detach())
    samples = torch.stack((residual, variance), dim=1)
    groups = samples.new_zeros((count, 2)).index_add_(0, identity, samples)
    difference, mass = groups.unbind(dim=1)
    return (difference.square() / mass.clamp_min(1e-6)).sum() / len(weight)


def objective(
    prediction,
    target,
    weight,
    veil,
    factors,
    supervision,
    poisson,
    illumination,
    pair,
    dim,
    groups,
):
    paths, sky, direct, moments = prediction
    # Only the nearest scattering zone shares the cirrus shadow.
    clear = torch.ones_like(veil)
    paths = paths * torch.stack((veil, clear, clear), dim=1)
    truth = target[:, :3]
    zones = (radiance(paths, truth, 0.35, poisson) * factors).sum(dim=1)
    total = (paths * factors).sum(dim=1)
    sunlight = radiance(total, (truth * factors).sum(dim=1), 0.18, poisson)
    environment = 15 * (sky - target[:, 3]).square()
    beam = F.binary_cross_entropy_with_logits(direct, target[:, 4], reduction="none") * veil
    variance = 0.25 + paths[:, 1:].detach().repeat_interleave(2, dim=1)
    direction = ((moments - target[:, 7:]).square() / variance).mean(dim=1)
    indirect = zones + sunlight + supervision * direction
    if dim:
        indirect = indirect * (1.20 / (0.20 + total.detach())).pow(dim)
    loss = (weight * (indirect + environment + 1.5 * beam)).mean()

    along_ray = truth * factors
    if groups is not None:
        strength, identity, count, measured, transport = groups
        loss = loss + strength * calibration(total, weight, identity, count, measured.sum(dim=1))
        if transport:
            along_ray = torch.lerp(along_ray, measured, transport)
    if pair:
        loss = loss + neighbors(paths * factors, along_ray, weight, *pair)
    if illumination is not None:
        brightness, strength = illumination
        prediction = total + brightness * torch.sigmoid(direct)
        reference = (truth * factors).sum(dim=1) + brightness * target[:, 4]
        loss = loss + strength * (weight * radiance(prediction, reference, 0.18, poisson)).mean()
    return loss


def fit(samples, recipe):
    recipe = dict(recipe)
    proximity = recipe.pop("proximity", None)
    if proximity is not None:
        proximity = torch.from_numpy(proximity.astype("f"))
        if len(proximity) * 4 != len(samples):
            raise ValueError("Incomplete ray pairs")
        exponent = (float(recipe["far_radius"]) / float(recipe["radius"])) ** 2
        penalties = (
            float(recipe["diffusion"]),
            float(recipe["middle"]),
            float(recipe["far"]),
            exponent,
            float(recipe["slopes"]),
            float(recipe["near"]),
        )

    torch.manual_seed(int(recipe["seed"]))
    torch.set_num_threads(3)
    batch = int(recipe["batch"])
    epochs = int(recipe["epochs"])
    x = samples[:, :-11].astype(np.float32)
    y = samples[:, -11:].astype(np.float32)
    calibrate = float(recipe.get("calibrate", 0))
    transport = float(recipe.get("transport", 0))
    if calibrate:
        identity, classes = lighting_groups(x, recipe["fields"])
        measured = torch.from_numpy(recipe.pop("physical"))

    intensity = float(recipe.get("intensity", 0))
    if intensity:
        scattering = torch.from_numpy(single_scattering(x[:, 0]))
    weights = y[:, 5].copy()
    weights *= 1 + (float(recipe["grazing"]) - 1) * np.exp(-10 * x[:, 2] ** 2)
    weights /= weights.mean()
    veil = torch.from_numpy(np.exp(-np.expm1(y[:, 6])))
    normalization = normalize(x)

    twice = phase.relative(samples[:, 0].astype(np.float32))
    columns = np.concatenate((recipe["space"], recipe["rays"]))
    inputs = torch.from_numpy(np.column_stack((x[:, columns], twice)).astype(np.float32))
    labels = targets(y)
    importance = torch.from_numpy(weights)
    factors = torch.from_numpy(scale / 0.08)
    supervision = float(recipe["supervise"])
    dim = float(recipe.get("dim", 0))
    poisson = bool(recipe.get("poisson", False))
    steps = len(x) // batch
    model = Scattering(recipe)
    optimizer = torch.optim.AdamW(model.parameters(), lr=0.004, weight_decay=0.01)
    scheduler = torch.optim.lr_scheduler.OneCycleLR(
        optimizer, max_lr=0.005, total_steps=epochs * steps, pct_start=0.07
    )
    start = time.monotonic()
    for epoch in range(epochs):
        if proximity is not None:
            groups = torch.randperm(len(x) // 4)[: steps * batch // 4]
            order = (groups[:, None] * 4 + torch.arange(4)).flatten()
        else:
            order = torch.randperm(len(x))[: steps * batch]
        for ids in order.split(batch):
            light = (scattering[ids] * veil[ids], intensity) if intensity else None
            local = None
            if proximity is not None:
                local = (
                    float(recipe["gradient"]),
                    float(recipe["integrate"]),
                    proximity[ids[::4] // 4],
                    *penalties,
                )
            group = (
                (calibrate, identity[ids], classes, measured[ids], transport)
                if calibrate
                else None
            )
            loss = objective(
                model(inputs[ids]),
                labels[ids],
                importance[ids],
                veil[ids],
                factors,
                supervision,
                poisson,
                light,
                local,
                dim,
                group,
            )
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            optimizer.step()
            scheduler.step()
        if (epoch + 1) % 10 == 0 or epoch + 1 == epochs:
            print(f"Epoch {epoch + 1}/{epochs} in {time.monotonic() - start:.1f} s", flush=True)
    state = {
        key: value.detach().numpy()
        for key, value in model.state_dict().items()
        if not key.startswith("bearing")
    }
    if not all(np.isfinite(value).all() for value in state.values()):
        raise ValueError("Nonfinite network coefficients")
    return dict(**normalization, scale=scale, **recipe, **state)


def train(name, output):
    with np.load(root / "data" / (name + ".npz")) as data:
        recipe = {key: data[key] for key in data.files if key != "samples"}
        result = fit(data["samples"], recipe)
    output.mkdir(parents=True, exist_ok=True)
    np.savez(output / (name + ".npz"), **result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layer", choices=["water", "canopy", "upper"])
    parser.add_argument("--out", type=Path, default=root / "trained")
    args = parser.parse_args()
    train(args.layer, args.out)
