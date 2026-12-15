"""Run with matplotlib installed: python3 docs/performance/plot.py."""
import csv
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

root = Path(__file__).parent
before = list(csv.DictReader((root / 'before.csv').open()))
after = list(csv.DictReader((root / 'after.csv').open()))
fig, axes = plt.subplots(1, 3, figsize=(11, 4.5))
for ax, old, new in zip(axes, before, after):
    values = [float(old['navigation_ms']), float(new['navigation_ms'])]
    bars = ax.bar(['Before', 'After'], values, color=['#9a9da8', '#4585ef'], width=.58)
    ax.bar_label(bars, labels=[f'{v:.2f} ms' for v in values], padding=5)
    ax.set_ylim(0, max(values) * 1.25)
    ax.set_title(f"{old['devices']} running device(s)")
    ax.set_ylabel('UI thread time (ms)')
    ax.spines[['top', 'right']].set_visible(False)
fig.suptitle('Hesh: 20 navigation updates per device + final save', fontsize=15)
fig.text(.5, .025, 'Core device-management benchmark; lower is better. Excludes browser rendering and network time.', ha='center', fontsize=9)
fig.tight_layout(rect=(0, .07, 1, .92))
fig.savefig(root / 'comparison.png', dpi=180)
fig.savefig(root / 'comparison.svg')
