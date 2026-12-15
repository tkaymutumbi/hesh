# Device management performance

Measured locally on 2026-12-15 using the release build and temporary settings.
Each CSV is one run on this machine, so timings vary with filesystem and load.

![Navigation management before and after](comparison.png)

| Running web devices | Before | After |
| --- | ---: | ---: |
| 1 | 8.36 ms | 0.84 ms |
| 10 | 122.33 ms | 1.80 ms |
| 50 | 1223.90 ms | 6.65 ms |

The workload sends 20 navigation updates to every running device, then stops the
last device to include the final synchronous save. It measures elapsed core
management time on the UI thread, including settings serialization and disk
synchronization. It excludes browser/window creation, page rendering, network
latency, steady-state CPU and memory. The device count is model instances,
not live browser windows. These results do not establish end-to-end opening speed.
The CSVs also retain device-record creation times for reference.

Device changes now share a bounded 100 ms save window rather than saving the
entire collection on each redirect/status signal. UI changes remain immediate;
explicit lifecycle and appearance operations save immediately, and manager
shutdown flushes pending changes. A forced process termination can lose changes
within that short pending window.

DevTools browser surfaces are now created only while DevTools is open. A normal
standalone window previously created the page and two unused inspector views;
it now creates only the page. Black-frame monitoring allows at most one pending
grab per guard and ignores callbacks after its target stops or changes. The
existing repaint/recovery behavior is retained. These changes are not timed by
the core benchmark.

Build and reproduce the workload:

```sh
cmake --build build --target hesh_device_performance
./build/hesh_device_performance
```

`before.csv` was recorded before the source changes, and `after.csv` after them.
To redraw the graph with matplotlib installed:

```sh
python3 docs/performance/plot.py
```

Validation: release build, CTest (23 test cases including setup/cleanup), and
`python3 tests/control_smoke.py build/hesh`. The socket smoke test uses isolated
settings and Qt's offscreen platform and opens three web device hosts, then
reopens an existing host. It does not assess compositor rendering or DevTools
interaction on a real desktop. No Android devices or emulators are used.
