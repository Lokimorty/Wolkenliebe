# Cloud lighting

Extract [Wolkenliebe-training.zip](https://github.com/Lokimorty/Wolkenliebe/releases/download/v1/Wolkenliebe-training.zip) at the repository root. In `Training/Clouds`, run `uv run --frozen python export.py` to export the supplied weights.

## Retrain

```sh
uv run --frozen python fit.py water
uv run --frozen python fit.py canopy
uv run --frozen python fit.py upper
uv run --frozen python export.py --weights trained --output trained/Weights.glsl
```
