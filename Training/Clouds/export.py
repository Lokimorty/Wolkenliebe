"""Export the cloud lighting models to GLSL."""

import argparse
from pathlib import Path

import numpy as np

import phase

root = Path(__file__).resolve().parent
lanes = 4


def scalar(x):
    if not np.isfinite(x):
        raise ValueError("Nonfinite lighting coefficient")
    number = format(float(x), ".9g")
    if "." not in number and "e" not in number:
        number += ".0"
    return number


def vector(values):
    if len(values) != lanes:
        raise ValueError("Expected four lanes")
    numbers = ", ".join(scalar(x) for x in values)
    return "vec4" + "(" + numbers + ")"


def chunks(values):
    for start in range(0, len(values), lanes):
        yield values[start : start + lanes]


def project(params, indices, layer, name, lines):
    # The first layer absorbs the input mean and scale.
    matrix = params[layer + ".weight"].copy()
    columns = matrix[:, -len(indices):]
    columns /= params["deviation"][indices]
    params[layer + ".weight"] = matrix
    offset = np.sum(columns * params["mean"][indices], axis=1, dtype=np.float64)
    params[layer + ".bias"] = (params[layer + ".bias"] - offset).astype(matrix.dtype)
    inputs = []
    for part in chunks(indices):
        pad = lanes - len(part)
        fields = ["p." + params["fields"][key] for key in part]
        sample = "vec4(" + ", ".join(fields + ["0.0"] * pad) + ")"
        low, high = [vector(np.pad(params[key][part], (0, pad))) for key in ("low", "high")]
        group = f"{name}{len(inputs)}"
        lines += [
            f"    vec4 {group} = clamp({sample},",
            f"        {low}, {high});",
        ]
        inputs.append(group)
    return inputs


def affine(params, layer, inputs, name, lines, activate=True):
    # Each column scales one input across the output channels.
    matrix = params[layer + ".weight"]
    bias = params[layer + ".bias"]
    if len(bias) != len(matrix) or len(inputs) != (matrix.shape[1] + 3) // 4:
        raise ValueError(f"Inconsistent dimensions in {layer}")
    rows = -len(bias) % lanes
    cols = -matrix.shape[1] % lanes
    weights = np.pad(matrix, ((0, rows), (0, cols)))
    biases = np.pad(bias, (0, rows))
    outputs = []
    lines.append("")
    for offset in chunks(biases):
        result = f"{name}{len(outputs)}"
        lines.append(f"    vec4 {result} = {vector(offset)};")
        outputs.append(result)
    for lane, column in enumerate(weights.T):
        value = inputs[lane // lanes] + "." + "xyzw"[lane % lanes] * lanes
        for values, result in zip(chunks(column), outputs, strict=True):
            if np.any(values):
                lines.append(f"    {result} = fma({value}, {vector(values)}, {result});")
    if activate:
        for result in outputs:
            lines.append(f"    {result} = HardSwish({result});")
    return outputs


def angular_response():
    terms = list(phase.coefficients())
    polynomial = scalar(terms.pop())
    while terms:
        polynomial = f"({scalar(terms.pop())} + mu * {polynomial})"
    base = scalar(1 + phase.g**4)
    slope = scalar(2 * phase.g * phase.g)
    return f"""// Twice-scattered droplet phase function relative to isotropic light.
float SecondOrder(float cosine)
{{
    float mu = clamp(cosine, -1.0, 1.0);
    float denominator = {base} - {slope} * mu;
    float numerator = {polynomial};
    return numerator / (denominator * sqrt(denominator));
}}"""


def model(layer, params):
    params = dict(params)
    label = layer.title()
    record = "WaterInputs" if layer == "canopy" else label + "Inputs"
    names = params["fields"]
    if len(set(names)) != len(names) or len(names) != len(params["mean"]):
        raise ValueError("Each input requires a unique name")
    lines = []
    if layer != "canopy":
        lines += [f"struct {record}", "{"]
        lines += [f"    float {name};" for name in names]
        lines += ["};", ""]
    lines += [f"Light Scatter{label}({record} p, float veil)", "{"]

    split = len(params["space"]) - int(params.get("detail", 0))
    hidden = project(params, params["space"][:split], "hidden.0", "space", lines)
    for i in range(int(params["layers"])):
        hidden = affine(params, f"hidden.{i}", hidden, f"local{i}_", lines)

    beam = "focus.weight" in params
    if beam:
        detail = project(params, params["space"][split:], "focus", "detail", lines)
        near = affine(params, "focus", hidden + detail, "near", lines)
        correction = affine(params, "correction", near, "correction", lines, False)[0]

    direct = affine(params, "beam", hidden, "beam", lines, False)[0]
    lines.append("")
    direction = project(params, params["rays"], "angular", "ray", lines)
    view = affine(params, "angular", hidden + direction, "view", lines)
    result = affine(params, "energy", view, "energy", lines, False)[0]
    if beam:
        lines.append(f"    {direct}.x += {correction}.x;")
    units = vector(np.r_[params["scale"], 0]) + ".xyz"
    lines += [
        "",
        f"    vec3 fraction = Logistic(vec3({direct}.yzw));",
        "    vec3 lobes = vec3(1.0) + fraction * (SecondOrder(p.viewSun) - 1.0);",
        f"    vec4 logits = vec4({result});",
        f"    vec3 sources = Positive(logits.xyz) * lobes * {units};",
        "    float bounce = dot(sources, vec3(veil, 1.0, 1.0));",
        f"    vec2 visible = Logistic(vec2(logits.w, {direct}.x));",
        "    return Light(bounce, visible.x, visible.y);",
        "}",
    ]
    return "\n".join(lines)


def write(weights, target):
    sections = [angular_response()]
    for layer in ("water", "canopy", "upper"):
        with np.load(weights / (layer + ".npz")) as network:
            if layer == "water":
                common = set(network["fields"])
            if layer == "canopy" and not common.issuperset(network["fields"]):
                raise ValueError("The canopy model requests a missing water measurement")
            sections.append(model(layer, network))
    target.write_text("\n\n".join(sections) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--weights", type=Path, default=root / "weights")
    cli.add_argument(
        "--output",
        type=Path,
        default=root / "Weights.glsl",
    )
    args = cli.parse_args()
    write(args.weights, args.output)
