# Repository Guidelines

Read [the contribution policy](docs/CONTRIBUTING.md) before submitting work. RenderDoc prohibits any use of LLMs or similar tools for contributed code. Leave copyright notices unchanged.

## Project Structure

- `renderdoc/` contains the capture and replay library. Graphics API backends live in `driver/`, public headers in `api/`, and shaders in `shaders/`.
- `qrenderdoc/` contains the Qt interface. Look in `Windows/` and `Widgets/` for UI code and `Resources/` for assets.
- `renderdoccmd/` implements the command-line tools. `util/test/` holds graphics demos, Python tests, and reference data. Contributor documentation lives in `docs/CONTRIBUTING/`.

## Build and Run

Run commands from the repository root. Check [build dependencies](docs/CONTRIBUTING/Dependencies.md) first.

- **Windows** — In Visual Studio Developer PowerShell, run `msbuild renderdoc.sln /m /p:Configuration=Development /p:Platform=x64`. Launch this checkout's default UI with `.\x64\Development\qgraphhelper.exe`.
- **Linux** — Configure a debug build with `cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug`, then compile with `cmake --build build -j4`. Launch `./build/bin/qrenderdoc`.

## Coding Style and Naming

Format C++ with clang-format 15.0 from `util/clangformat/` and the root `.clang-format`. CI checks formatting. Use two spaces, a 100-column limit, and opening braces on separate lines.

Prefix member variables with `m_`. Use `rdcarray` and `rdcstr` for arrays and strings. Reserve `auto` for iterators and lambdas.

## Testing

Cover the affected behavior. The project specifies no minimum coverage percentage.

- Add Catch2 unit tests near the implementation using descriptive `TEST_CASE` names and tags. On Linux, run `./build/bin/renderdoccmd test unit` for core tests and `./build/bin/qrenderdoc --unittest` for UI tests.
- For capture and replay tests, follow [the test setup](util/test/README.md) to build demos and configure matching Python bindings. Match the filename and `rdtest.TestCase` class, as in `Vulkan/VK_Simple_Triangle.py`. Run it with `python util/test/run_tests.py -t VK_Simple_Triangle`.

## Commits and Pull Requests

Use an imperative subject of at most 72 characters, such as `Fix leak in BufferViewer`. Separate any body with a blank line. Rebase onto `v1.x` and squash formatting or compilation fixes into the relevant commits.

Explain what changed and why in the PR description. Link related issues when applicable and summarize the tests you ran.
