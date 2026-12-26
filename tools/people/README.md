# The lifelike people

Nobody in `assets/people/` exists. Each portrait was made by an image model from a written description (`prompts.py`), then prepared for the phone:

| File | What it is |
|---|---|
| `scene.webp` | their room, with them removed |
| `person.webp` | them, cut out |
| `mouth.webp` | 36 photographs of the lower face: 3 moods × 3 lip shapes × 4 jaw positions |
| `eyes.webp` | 19 of the eyes and brows: 5 moods × 3 lid positions, plus 4 directions of gaze |
| `map.json` | where those belong, and where the head, chin and shoulders are |

The phone does no AI work for this. `lib/features/live/person/` bends the cut-out over a light mesh and mixes the photographs, a few thousand vertices per frame.

## Making one

Everything runs on an ordinary PC with a 4 GB graphics card.

1. **Portrait.** [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) (Vulkan build in `sd/`) with [Z-Image-Turbo Q4](https://huggingface.co/leejet/Z-Image-Turbo-GGUF), Qwen3-4B Q4_K_M as text encoder and the FLUX VAE, all in `models/` (names in `prompts.py`). Then `python prompts.py vyra 7 512 896`, about 2.5 minutes. On a small card set `GGML_VK_DISABLE_ASYNC=1`, or Windows may reset the driver.
2. **Expressions.** [LivePortrait](https://github.com/KwaiVGI/LivePortrait) code in `lpcode/`, its four human base models in `lp/`, PyTorch (CPU is fine), OpenCV and PyYAML. `python bake.py vyra out/vyra_7.png cx,eyeY,mouthY,chinY,faceWidth "{}"` with the five numbers read off the portrait in pixels. About 9 seconds per picture, 55 pictures; it resumes if stopped.
3. Copy `people/<id>/` to `assets/people/<id>/`.

Only make people who do not exist. Do not feed it photographs of real ones.
