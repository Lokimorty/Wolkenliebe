"""Angular response of water droplets after a second scattering event."""

import numpy as np
from numpy.polynomial import legendre, polynomial

# Draine parameters for 20 micrometer droplets.
g = 0.59379
alpha = 27.114


def coefficients():
    # The cosine-squared term couples Legendre orders two apart.
    degree = np.arange(41, dtype=np.float64)
    lower = degree * (degree - 1) / ((2 * degree + 1) * (2 * degree - 1))
    upper = (degree + 1) * (degree + 2) / ((2 * degree + 1) * (2 * degree + 3))
    square = (
        upper * g ** (degree + 2) + (1 - upper - lower) * g**degree + lower * g ** (degree - 2)
    )
    moment = (g**degree + alpha * square) / (1 + alpha * (1 + 2 * g * g) / 3)
    mu = np.linspace(-1, 1, 2048)
    lobe = legendre.legval(mu, (2 * degree + 1) * moment**2)

    denominator = (1 + g**4 - 2 * g * g * mu) ** 1.5
    return polynomial.polyfit(mu, lobe * denominator, 5).astype(np.float32)


def relative(mu):
    return polynomial.polyval(mu, coefficients()) / (1 + g**4 - 2 * g * g * mu) ** 1.5
