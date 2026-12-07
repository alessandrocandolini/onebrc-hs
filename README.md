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
stack exec onebrc-hs -- run -f path/to/measurements.txt --method conduit
```
The input path defaults to `measurements.txt`. The `doctor` command remains available to check the CLI.

To run a version of **ghci** compatible with the resolver
```
stack ghci
```
For more information about how to use `stack`, refer to the [official docs](https://docs.haskellstack.org/en/stable/).

To **install** the executable under `~/.local/bin`,
```
stack install
```
and the executable can be run with `onebrc-hs` assuming `~/.local/bin` is in the `$PATH` variable: 
```
onebrc-hs run -f resources/sample.txt --method conduit
onebrc-hs run -f resources/sample.txt --method list
onebrc-hs run -f resources/sample.txt --method fold
onebrc-hs run -f resources/sample.txt --method external-fold
onebrc-hs run -f resources/sample.txt --method bytestring-lexing
onebrc-hs run -f resources/sample.txt --method flatparse
```
`conduit` streams parsed measurements into a map, `list` builds a list before aggregation, and `fold` accumulates the map directly inside the parser. `external-fold` runs the single-record parser repeatedly and updates a strict accumulator outside the parser, using the remaining input returned by Attoparsec. Its `foldRecords` function accepts an arbitrary accumulator and update function. `bytestring-lexing` finds the station delimiter with `ByteString.break`, reads the temperature with `readSigned readDecimal`, and folds over the remaining bytes. `flatparse` uses a byte-oriented station scan and a parser for integer tenths, also with an external strict fold. Both keep the same `Map`, `Double` statistics, and output formatting as the Attoparsec methods, without an intermediate list. These experiments assume the same controlled, newline-terminated input.

All methods use `ByteString.readFile` by default; add `--mmap` for read-only memory mapping. Compare parsers with the same loading mode and a non-profiling build:
```
./onebrc-hs run -f resources/sample3.txt --method external-fold --mmap +RTS -N1 -s
./onebrc-hs run -f resources/sample3.txt --method bytestring-lexing --mmap +RTS -N1 -s
./onebrc-hs run -f resources/sample3.txt --method flatparse --mmap +RTS -N1 -s
```

To get runtime performance statistics from the Haskell RTS:
```
onebrc-hs run -f resources/sample2.txt --method conduit +RTS -N1 -s
```
* `-s` prints allocation, garbage collection, and timing statistics
* `-N1` uses one RTS capability, overriding the executable's default `-N` setting.

To record a **heap profile** alongside the runtime statistics, without a profiling build:
```
stack build --profile --force-dirty --ghc-options=-fforce-recomp --copy-bins --local-bin-path .
./onebrc-hs run -f resources/sample3.txt  --method external-fold +RTS -N1 -p -s -hc -l -i1
```
`-hT` samples live heap usage by closure type, including data constructors and thunks. `-l` enables event logging, recording the profile in `onebrc-hs.eventlog` in the current directory. `-i1` sets the sampling interval to one second instead of the default 0.1 seconds, reducing profiling overhead at the cost of a less detailed timeline. For timing comparisons, omit `-hT -l -i1` and use only `+RTS -N1 -s`.

With [eventlog2html](https://hackage.haskell.org/package/eventlog2html) installed, render the profile:
```
eventlog2html onebrc-hs.eventlog
```
Then open `onebrc-hs.eventlog.html` in a web browser.

To return to a regular optimized build for benchmarking:
```
stack build --no-library-profiling --no-executable-profiling --force-dirty --ghc-options=-fforce-recomp --copy-bins --local-bin-path .
./onebrc-hs run -f path/to/measurements.txt +RTS -N1 -s
```

This projects uses [optparse-applicative](https://hackage.haskell.org/package/optparse-applicative) to implement command-line arguments parsing. Optparse-applicative automatically generates an helper from code. It's recommended to use the generated helper to explore all the available CLI options.
