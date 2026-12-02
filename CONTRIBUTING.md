# Contributing to Orchard Explorer

For prerequisites and a release build, follow the [build and installation guide](docs/INSTALL.md). Run the test commands below from the repository root.

## Run the full test suite

The ZIP tests exercise archives produced by Windows Explorer and the Mac’s `ditto` and `zip` tools. Use Python 3 and the bundled synthetic Windows archive to generate the fixtures in a fresh temporary directory. Set `MAXPLORER_ZIP_PRODUCER_CORPUS` as shown to include all five archive cases in the test run.

```sh
(
  set -e
  run_dir="$(mktemp -d "${TMPDIR:-/tmp}/orchard-explorer-tests.XXXXXX")"
  python3 -B validation/preview-zip-operations/make-producer-corpus.py \
    --output "$run_dir/producer-corpus" \
    --windows-input validation/preview-zip-operations/producer-inputs/windows-explorer-updated.zip
  MAXPLORER_ZIP_PRODUCER_CORPUS="$run_dir/producer-corpus" bash app/test.sh --no-parallel
)
```

The script also accepts Swift Testing filters. For example, `bash app/test.sh --filter OneDriveRetentionTests` runs a focused set of OneDrive tests. Build the release app with `bash app/build.sh release`.

## Open a pull request

The filesystem and archive code lives in `app/Sources/ExplorerCore`, and the native interface lives in `app/Sources/ExplorerApp`. Each has a matching test target. See the [source map](docs/ARCHITECTURE.md) for individual components.

1. Start a topic branch from the current `main` of [Elis-Org/orchard-explorer](https://github.com/Elis-Org/orchard-explorer). Contributors with write access can push the branch to this repository. Other contributors can push it to their fork.
2. Run the tests affected by your change. Use disposable files for tests that rename, overwrite, or remove data.
3. Open a pull request against `main` for review by the project’s code owner, `@EliPulsifer`. Describe the behavior change, the checks you ran, and anything you could not verify.

For a bug report, include the macOS version, the steps that reproduce the problem, and the expected and actual result. For file operations, identify whether the location is a regular folder, a ZIP, or a cloud provider. Use synthetic filenames in examples and screenshots.

## Publish a Mac download

Publish a release or prerelease from GitHub’s **Releases** page. Choose a tag whose commit includes the macOS release workflow. Finish editing your release notes before publishing and wait for the workflow to finish before editing them again. It builds the tagged commit, attaches the Apple silicon ZIP and appends the first-launch instructions.

A draft or a bare tag does not start the build. If another workflow publishes the release, use credentials that can trigger Actions. GitHub suppresses release events created with the default workflow token. The workflow attaches the ZIP after publication and therefore requires mutable releases.

If publication fails after the build, choose **Re-run failed jobs** within seven days to reuse the verified ZIP. The workflow preserves an existing download and reports a conflict if its contents differ.
