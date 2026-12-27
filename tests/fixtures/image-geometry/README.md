These tiny, synthetic test inputs are generated solid colors, not user media.

- `animated.avif`: Pillow's AVIF encoder, 16×16 red then blue, 240 ms each. `PIL.Image.open(...).n_frames` is 2. ImageMagick with a primary-item-only HEIF reader may report 1.
- `alpha.avif`: one 16×16 RGBA red image (`alpha=135`). Two coded AV1 items linked by `auxl` represent *one* displayable image.
- `still.heic` / `collection.heic`: pillow-heif 1.9.0, libheif 1.23.7, x265. One and two **independent** 16×16 stills, respectively. `len(pillow_heif.open_heif(...))` is 1 and 2.
- `sequence-poster.heic`: libheif 1.23.7, `heif_context_add_visual_sequence_track` + `heif_track_encode_sequence_image`, 64×64 red/blue HEVC frames and a red primary cover. `ffprobe -v error -count_frames -show_entries stream=codec_name,nb_read_frames -of compact sequence-poster.heic` counts two frames in the HEVC track and one cover. A primary-item-only reader returns exactly one HEIC image.
- `multipicture.jpg`: Pillow's MPO encoder, 42×28 red then blue (saved with `format='MPO', save_all=True, append_images=[second]`). Both frames can be read using Pillow's `n_frames` and `seek()`. JPEG APP2 contains the MPF index; a JPEG-only decoder reports one still even though the file is a multi-picture JPEG.
