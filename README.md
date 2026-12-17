# Wolkenliebe

Wolkenliebe gives cloud lighting path-tracer quality while being 10-30% cheaper than vanilla.

## Install

[Download Wolkenliebe.zip](https://github.com/Lokimorty/Wolkenliebe/releases/latest/download/Wolkenliebe.zip). Works on Windows, Linux, and MacOS port.

1. Copy the `Wolkenliebe` folder from the ZIP into `Documents/My Games/Kitten Space Agency/mods/`.
2. Start KSA and choose **Enable**.

## Cloud lighting

<table>
  <tr>
    <td width="33%"><a href=".github/images/cloud-deck.webp?raw=1"><img src=".github/images/cloud-deck.webp" alt="Cloud deck in vanilla KSA, the path tracer and Wolkenliebe"></a></td>
    <td width="33%"><a href=".github/images/close-up.webp?raw=1"><img src=".github/images/close-up.webp" alt="Sunlit cloud up close in vanilla KSA, the path tracer and Wolkenliebe"></a></td>
    <td width="33%"><a href=".github/images/cloud-towers.webp?raw=1"><img src=".github/images/cloud-towers.webp" alt="Cloud towers in vanilla KSA, the path tracer and Wolkenliebe"></a></td>
  </tr>
</table>

## Questions

**How is it cheaper than vanilla?**
Vanilla already spends quite a bit of time figuring out how clouds should be lit. Wolkenliebe just guesses that lighting with much fewer samples. It's really good at guessing. 

**Is this mod running a neural network on my machine?** No, there's no ML runtime at all. On export, the network is turned into a GLSL shader where weights are constants and layers are unrolled multiply-adds, so on GPU it works like an ordinary shader that just replaces vanilla GLSL shader

**Why does a cloud mod also change rocket plumes and explosions?**
That's just how KSA works. Clouds, exhaust trails and explosion smoke are all part of the same volumetric rendering system. They share lighting and shadow calculations, so it makes sense to account for all three.

**Does this affect other planets or just Earth?**
Other planets too. There's a separate network trained on KSA's upper cloud layers, including data from Mars, Venus and Jupiter.

**Does this also improve clouds from orbit?**
Yes, including low Earth orbit. On Earth, KSA starts transitioning from volumetric clouds to 2D clouds at 500 km and completes the transition at 1,500 km. Wolkenliebe only affects the volumetric clouds. The transition altitude varies between planets.

**Will Wolkenliebe's plumes work with modded engines?**
Yes, provided they use KSA's built-in system for rendering exhaust trails. There's no need for individual engine configurations or compatibility patches in that case.

**Is it compatible with other visual mods?**
It depends on what they change. The networks were trained on path-traced lighting for vanilla KSA's clouds, plumes and explosions. If another mod changes the properties of any of those, Wolkenliebe might still work, but the lighting could look considerably different. If another mod replaces the same GLSL shaders as Wolkenliebe, there's a good chance the two mods won't work together at all. Everything else should be fine.
