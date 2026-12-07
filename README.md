[![Compile and run tests](https://github.com/alessandrocandolini/onebrc-hs/actions/workflows/ci.yml/badge.svg)](https://github.com/alessandrocandolini/onebrc-hs/actions/workflows/ci.yml)

# onebrc-hs

## How to build and run locally

The project uses the [Haskell tool stack](https://docs.haskellstack.org/en/stable/README/). The recommended way to install stack is by using [ghcup](https://www.haskell.org/ghcup/).
It's also possible to use [the nix package manager](https://nixos.org/), but this project does not provide a nix configuration file.

Assuming `stack` is installed in the system, to **build** the project use
```
stack build
```
To **build and run the tests**, run
```
stack test
```
or equivalently
```
stack build --test
```
For **faster feedback loop** during development, it's possible to run tests continuously on every file change:
```
stack test --fast --file-watch
```
To run tests with **test coverage** instrumentation,
```
stack test --coverage
```
which generates a textual and HTML report.

Note: Tests are run in the CI and test coverage reports are automatically uploaded to codecov.

To **run** the executable via stack,
```
stack exec onebrc-hs
```
or passing arguments
```
stack exec onebrc-hs -- -v doctor
```
Use the `run` command with `-f` (or `--file`) to specify the input file:
```
stack exec onebrc-hs -- run -f path/to/measurements.txt
```
The input path defaults to `measurements.txt`. The `doctor` command remains available to check the CLI.

Select an implementation with `--method` (default: `fold`):
```
stack exec onebrc-hs -- run -f resources/sample.txt --method conduit
stack exec onebrc-hs -- run -f resources/sample.txt --method list
stack exec onebrc-hs -- run -f resources/sample.txt --method fold
stack exec onebrc-hs -- run -f resources/sample.txt --method external-fold
```
`conduit` streams parsed measurements into a map, `list` builds a list before aggregation, and `fold` accumulates the map directly inside the parser. `external-fold` runs the single-record parser repeatedly and updates a strict accumulator outside the parser, using the remaining input returned by Attoparsec. Its `foldRecords` function accepts an arbitrary accumulator and update function. All four currently read the whole input file into a `ByteString`.

For example, to benchmark the Conduit implementation using the local executable:
```
./onebrc-hs run -f resources/sample2.txt --method conduit +RTS -N1 -s
```

To **install** the executable under `~/.local/bin`,
```
stack install
```
and the executable can be run with `onebrc-hs` assuming `~/.local/bin` is in the `$PATH` variable.

To get runtime performance statistics from the Haskell RTS:
```
onebrc-hs run -f path/to/measurements.txt +RTS -s -N1
```
For example, using the sample file via Stack:
```
stack exec onebrc-hs -- run -f resources/sample.txt +RTS -s -N1
```
`-s` prints allocation, garbage collection, and timing statistics. `-N1` uses one RTS capability, overriding the executable's default `-N` setting.

To record a **heap profile** alongside the runtime statistics, without a profiling build:
```
stack exec onebrc-hs -- run -f path/to/measurements.txt +RTS -N1 -s -hT -l -i1
```
`-hT` samples live heap usage by closure type, including data constructors and thunks. `-l` enables event logging, recording the profile in `onebrc-hs.eventlog` in the current directory. `-i1` sets the sampling interval to one second instead of the default 0.1 seconds, reducing profiling overhead at the cost of a less detailed timeline. For timing comparisons, omit `-hT -l -i1` and use only `+RTS -N1 -s`.

With [eventlog2html](https://hackage.haskell.org/package/eventlog2html) installed, render the profile:
```
eventlog2html onebrc-hs.eventlog
```
Then open `onebrc-hs.eventlog.html` in a web browser.

To build with **time and allocation profiling** enabled and copy the executable into the project directory:
```
stack build --profile --force-dirty --ghc-options=-fforce-recomp --copy-bins --local-bin-path .
./onebrc-hs +RTS --info
./onebrc-hs run -f path/to/measurements.txt +RTS -N1 -p -s -hc -l -i1
```
`--profile` enables profiling for the executable and libraries, adding cost centres to attribute execution time and allocation to the code. Dependencies may need rebuilding. `--force-dirty` makes Stack rebuild the local package, and `-fforce-recomp` forces GHC to recompile and relink; this avoids retaining a stale executable when switching build modes. `--copy-bins --local-bin-path .` copies the result into the current directory. Run `./onebrc-hs` explicitly to select that binary rather than an installed executable on `PATH`.

Check that `--info` reports a profiling runtime: for this threaded executable, `RTS way` should be `rts_thr_p` rather than `rts_thr`. `-p` writes the time and allocation report to `onebrc-hs.prof`. `-hc -l -i1` records a heap profile grouped by cost-centre stack at one-second intervals in `onebrc-hs.eventlog`, which can be rendered with `eventlog2html` as above. Use `-hT` instead of `-hc` to group by closure type.

To return to a regular optimized build for benchmarking:
```
stack build --no-library-profiling --no-executable-profiling --force-dirty --ghc-options=-fforce-recomp --copy-bins --local-bin-path .
./onebrc-hs run -f path/to/measurements.txt +RTS -N1 -s
```
`--no-library-profiling` disables profiling builds of libraries; `--no-executable-profiling` disables profiling builds of executables. Neither flag disables RTS options: the executable is configured with `-rtsopts`, so `-s` statistics and `-hT -l` heap profiling remain available. Cost-centre profiling options such as `-p` and `-hc` require a profiling build. Disable both library and executable profiling when returning to ordinary timing measurements.

To run a version of **ghci** compatible with the resolver
```
stack ghci
```
For more information about how to use `stack`, refer to the [official docs](https://docs.haskellstack.org/en/stable/).

This projects uses [optparse-applicative](https://hackage.haskell.org/package/optparse-applicative) to implement command-line arguments parsing. Optparse-applicative automatically generates an helper from code. It's recommended to use the generated helper to explore all the available CLI options.
