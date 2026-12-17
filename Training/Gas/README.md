# Smoke and exhaust

Extract [Wolkenliebe-training.zip](https://github.com/Lokimorty/Wolkenliebe/releases/download/v1/Wolkenliebe-training.zip) at the repository root. In `Training/Gas`, run `uv run --frozen python export.py` to export the supplied weights.

## Retrain

```sh
uv run --frozen python fit.py Smoke
uv run --frozen python fit.py Exhaust
uv run --frozen python export.py --weights trained --output trained
```
