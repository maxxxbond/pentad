# AutoEq headphone presets

Source: AutoEq by Jaakko Pasanen, https://github.com/jaakkopasanen/AutoEq, commit `7ae0f56d53074872b028649617a22bbb4232feb7`, MIT ([license text](../../LICENSES/autoeq-MIT.txt)).

`quickshell/assets/sound/headphones.tsv` holds the parametric equalizer settings of the results AutoEq recommends, one per headphone, in a compact form. Each line names who measured the headphone (oratory1990, crinacle, Rtings and others), and the shell shows that name with the preset. The measurements themselves are not included.

`scripts/generate-headphone-presets.py` rebuilds the file from an AutoEq checkout; the commit it used is in the file's first line.
