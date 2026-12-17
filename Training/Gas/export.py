"""Export the smoke and exhaust models to GLSL."""

import argparse
import json
from pathlib import Path

import numpy as np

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
    return "vec4(" + numbers + ")"


def chunks(values):
    for start in range(0, len(values), lanes):
        yield values[start:start + lanes]


def standardize(params, indices, name, lines):
    inputs = []
    transforms = [params[key] for key in ("low", "high", "mean")]
    transforms.append(1.0 / params["deviation"])
    for part in chunks(indices):
        pad = lanes - len(part)
        fields = [params["fields"][key] for key in part]
        sample = "vec4(" + ", ".join(fields + ["0.0"] * pad) + ")"
        low, high, mean, scale = [vector(np.pad(term[part], (0, pad))) for term in transforms]
        group = f"{name}{len(inputs)}"
        lines += [
            f"    vec4 {group} = NormalizeInputs(",
            f"        {sample},",
            f"        {low}, {high},",
            f"        {mean}, {scale});"
        ]
        inputs.append(group)
    return inputs


def affine(params, layer, inputs, name, lines, activate=True):
    # Each mat4 column scales one input across four output channels.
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
    for block, offset in zip(chunks(weights), chunks(biases), strict=True):
        result = f"{name}{len(outputs)}"
        start = "HardSwish(" if activate else "("
        lines.append(f"    vec4 {result} = {start}")
        terms = []
        for columns, source in zip(chunks(block.T), inputs, strict=True):
            numbers = ",\n            ".join(vector(column) for column in columns)
            terms.append(f"mat4(\n            {numbers}) * {source}")
        terms.append(vector(offset))
        lines.append("        " + "\n        + ".join(terms) + ");")
        outputs.append(result)
    return outputs


def measure(points):
    offsets = [
        f'g.{site} + (g.radius * {offset}) * ({direction})'
        for direction, offset, site in points
    ]
    lines = [
        f'float column[{len(points)}];',
        f'vec3 points[{len(points)}] = vec3[](',
        '    ' + ',\n        '.join(offsets) + ');',
        '[[dont_unroll]]',
        f'for (int i = 0; i < {len(points)}; i++)',
        '    column[i] = GasAhead(points[i], g, planet, base, jitter, noise, segmentsSeen, cache);',
    ]
    return ['    ' + line for line in lines]


def gas(kind, layout, params):
    names = layout['fields']
    if list(params['names']) != layout['names'] or len(names) != len(params['mean']):
        raise ValueError(f'Input mismatch in {kind}')
    params['fields'] = names
    lines = [
        '// Output channels are indirect light, sky, ground and direct transmission.',
        f'vec4 Scatter{kind}(Gas g, vec3 sun, vec3 planet, int base, float jitter,',
        '    inout float noise, inout float segmentsSeen, inout vec3 cache)',
        '{',
        *measure(layout['probes']),
    ]
    inputs = standardize(params, np.arange(len(names)), 'inputGroup', lines)
    for i in range(int(params['layers'])):
        inputs = affine(params, f'hidden.{i}', inputs, f'hidden{i}_', lines)
    energy = affine(params, 'energy', inputs, 'light', lines, False)[0]
    lines += [
        '', f'    vec4 response = {energy};',
        '    float lobe = 0.45 + 0.55 * SecondOrder(g.angles.x);',
        '    float indirect = 0.04 * lobe * Positive(response.xxx).x;',
        '    vec3 visibility = Logistic(response.yzw);',
        '    float sky = visibility.x * visibility.y;',
        '    return vec4(indirect, sky, visibility.x - sky, visibility.z);',
        '}',
    ]
    return '\n'.join(lines) + '\n'


def export(weights, output):
    layouts = json.loads((root / 'inputs.json').read_text())
    output.mkdir(exist_ok=True, parents=True)
    for kind, layout in layouts.items():
        with np.load(weights / f'{kind}.npz') as params:
            text = gas(kind, layout, dict(params))
        target = output / f'{kind}.glsl'
        target.write_text(text, encoding="utf-8", newline="\n")
        print('Wrote', target)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--weights', type=Path, default=root / 'weights')
    parser.add_argument('--output', type=Path, default=root / 'generated')
    export(**vars(parser.parse_args()))
