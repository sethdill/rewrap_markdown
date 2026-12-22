# Releasing

Rewrap Markdown uses simple source tags plus GitHub Releases.

## Versioning

The public version is stored in `VERSION` and exposed by both command-line
implementations:

```sh
swift run rewrap-markdown --version
python3 Reference/rewrap_markdown.py --version
```

Before a release, update:

- `VERSION`
- `RewrapMarkdown.version` in `Sources/RewrapMarkdownCore/RewrapMarkdown.swift`
- `VERSION` in `Reference/rewrap_markdown.py`
- the current version note in `README.md`
- `RELEASE_NOTES.md`

The test suite checks that the implementations report the version from
`VERSION`.

## Build Artifacts

Create local release artifacts with:

```sh
make dist
```

On macOS this creates:

- `dist/rewrap-markdown-VERSION-macos-ARCH`
- `dist/rewrap-markdown-VERSION.py`
- `dist/Rewrap Markdown (Swift)`
- `dist/Markdown-Hard-Wrap-Menu-Action.applescript`
- `dist/rewrap-markdown-commit-msg`

The standalone menu script uses a width prompt when the dialog helper is
absent. The installer includes the standalone helper.

On Linux, `make dist` stages a native `linux-ARCH` executable plus the Python
script and Git hook; it excludes BBEdit files. These native builds are not
necessarily portable to another distribution. `make dist-cli` stages only this
portable target set on either platform. Installer and BBEdit targets require
macOS.

Build and verify a local unsigned installer with:

```sh
make pkg-unsigned
Packaging/pkg/verify-installer.sh "dist/rewrap-markdown-$(cat VERSION)-unsigned.pkg"
```

Run `scripts/macos-clt-install.sh` to test both BBEdit source installation
targets in temporary folders with the standalone Command Line Tools.
The release workflow requires this check on Intel and Apple silicon.
It does not change the system developer directory or your BBEdit installation.

Local builds produce a command-line binary for the current machine
architecture. The Hard Wrap dialog helper includes Intel and Apple Silicon
slices so it can run on either architecture. The GitHub Actions release
workflow builds both command-line binaries:

- `rewrap-markdown-VERSION-macos-x86_64`
- `rewrap-markdown-VERSION-macos-arm64`

Linux CI first runs `make test-executable` on native x86_64 and aarch64 runners,
covering the Swift core, CLI, Python compatibility cases, and hook safety. The
reusable `linux-release.yml` workflow builds with Swift 6.2.1 and the matching
[official Static Linux SDK](https://www.swift.org/documentation/articles/static-linux-getting-started.html).
Its SDK URL and SHA-256 are pinned in that workflow, using Swift.org's release
metadata. To reproduce, install that toolchain and SDK, then run:

```sh
make dist-linux LINUX_ARCH=x86_64
make dist-linux LINUX_ARCH=aarch64
```

This produces `rewrap-markdown-VERSION-linux-x86_64` and
`rewrap-markdown-VERSION-linux-aarch64`, each with a `.sha256` file. SHA files
contain the basename so `sha256sum -c BINARY.sha256` works after downloading.
The build requires Make and `shasum` (on Debian/Ubuntu: `libdigest-sha-perl`).
SDK and toolchain versions must match; use the open-source toolchain rather
than Xcode's compiler for static cross-compilation.

The workflow rejects ELF interpreters and shared-library dependencies, runs the
full compatibility suite against each produced binary, then downloads the
artifacts into separate runtime tests. Both architectures execute natively
inside Ubuntu 22.04/24.04, Debian 12, and Alpine 3.22 containers without Swift.
Smoke tests verify checksums, wrap/unwrap, Unicode, protected Markdown, commit
mode, and successful/failing hooks invoked by Git for both implementations.
This is userland coverage on GitHub-hosted kernels, not a test of every distro
kernel or every Linux distribution.

Separate native Ubuntu VM jobs on x86_64 and aarch64 follow the README's
installation steps: verify the downloaded checksum, install into
`~/.local/bin`, invoke the command through `PATH` from outside the checkout,
exercise wrapping/unwrapping/commit mode and the installed Git hook, then remove
the binary and confirm it is no longer available. They also reject a deliberately
corrupted download before installation. These jobs run without a job container
and are required by the reusable release workflow alongside the distro tests.

The `Linux` workflow runs on pull requests and builds these same artifacts. The
`Release` workflow reuses the build and smoke jobs and waits for them before
publishing, alongside the unchanged macOS installer pipeline.

The workflow also uploads:

- `rewrap-markdown-VERSION-unsigned.pkg`, universal for Intel and Apple Silicon
- `rewrap-markdown-VERSION-unsigned.pkg.sha256`
- `rewrap-markdown-VERSION-linux-x86_64` and its `.sha256`
- `rewrap-markdown-VERSION-linux-aarch64` and its `.sha256`
- `rewrap-markdown-VERSION.py`
- `Rewrap-Markdown-Swift`
- `Markdown-Hard-Wrap-Menu-Action.applescript`
- `rewrap-markdown-commit-msg`

Before opening the release pull request, run the `Release` workflow manually
from the release branch with **Publish** disabled and leave **Tag** empty. This
builds the release-candidate artifacts without creating a GitHub Release.

Before publishing Linux binaries, confirm the build and every runtime smoke job
and native installation jobs passed for the exact release commit. A separate
Linux host is not required for these checks. Older kernels and distributions
outside the CI matrix remain unvalidated; test them before extending the
compatibility claim.

After publishing v0.3 or later, run **Actions > Verify published Linux
installation > Run workflow**, selecting the release tag as the **tag** input.
This downloads the actual GitHub Release binary, checksum, and commit-msg hook
on both architectures, then runs the same installation/removal test. It only
reads release assets and does not publish or modify a release. The workflow
must be present on the default branch for manual dispatch, and the selected
release tag must include the installation test scripts. For example:

```sh
gh workflow run linux-install.yml --ref main -f tag=v0.3
```

This final download-to-install check can only run after the release assets
exist; the pre-publication jobs exercise the exact workflow artifacts instead.

The installer is currently unsigned and not notarized. Before publishing a
release, download the Actions-built package to a Mac and perform this manual
Gatekeeper test:

1. Verify the checksum with `shasum -a 256 -c PACKAGE.sha256`.
2. Double-click the downloaded package and confirm macOS initially blocks it.
3. Use **System Settings > Privacy & Security > Open Anyway** and confirm the
   installer opens after authentication.
4. Check the default component selections, install, and smoke-test both BBEdit
   Hard Wrap commands.
5. Run the installer again and confirm previously installed optional
   components are selected.
6. Run the installed uninstaller and confirm the BBEdit integrations and
   `/usr/local/bin/rewrap-markdown` link are removed.

The Python file can be installed directly as a BBEdit text filter. The Swift
BBEdit wrapper should be installed alongside a downloaded Swift binary or
configured to point at it.

## Tagging

For version `0.3`, tag the tested merge commit as:

```sh
git tag v0.3
git push origin main v0.3
```

Pushing the tag runs the release workflow. If the GitHub Release already exists,
the workflow uploads or replaces the assets. If the release does not exist, the
workflow creates it.

For a tag that already exists, run the `Release` workflow manually from GitHub
Actions, enable **Publish**, and enter the tag name, such as `v0.3`.

## v0.3 publishing checklist

- [x] Publish [v0.3](https://github.com/sethdill/rewrap_markdown/releases/tag/v0.3)
  and verify [installation from the published Linux assets](https://github.com/sethdill/rewrap_markdown/actions/runs/42052232676)
  on x86_64 and ARM64.
- [x] Run `scripts/update-homebrew.py` for `0.3` at commit
  `edbe983f49e62535004e32bd2c1edefb0bd4dd7f` and independently verify the
  archive SHA-256.
- [x] Pass style, strict online audit, source install, formula tests, linkage,
  and removal on all four runners in the
  [final-pin Homebrew matrix](https://github.com/sethdill/rewrap_markdown/actions/runs/42052159448).
- [x] Publish the tested formula through the
  [tap PR](https://github.com/sethdill/homebrew-tap/pull/1).
- [x] Verify `brew install sethdill/tap/rewrap-markdown` on clean native macOS
  and Linux runners and update the project README and roadmap.
  [Public installation matrix](https://github.com/sethdill/homebrew-tap/actions/runs/42054876568)

## Homebrew maintenance

Never move a published source tag or overwrite an archive to fix a release.
The formula pins commit archives; a changed digest requires investigation.
The unsigned installer is ineligible for a cask: require signing, notarization,
and normal Gatekeeper acceptance before proposing one.

On Linux, this formula deliberately retains Homebrew Swift as a runtime
dependency. Recheck the formula after Swift upgrades; if runtime compatibility
changes, rebuild and increment the formula revision in the tap. A successful
upstream Swift-container test alone does not validate Homebrew's toolchain or
runtime linkage.

### Initial Homebrew validation

The [native Homebrew matrix](https://github.com/sethdill/rewrap_markdown/actions/runs/41961286964)
passed at implementation commit `9047e8b` using the provisional 0.3 formula
pinned to source commit `97b8ff23352ce8b46fcdc372404d3d0300265edb`:

| Native runner | Style | Strict online audit | Source install | Formula test | Linkage | Removal |
| --- | --- | --- | --- | --- | --- | --- |
| macOS 26 Apple Silicon | Pass | Pass | Pass | Pass | Pass | Pass |
| macOS 26 Intel | Pass | Pass | Pass | Pass | Pass | Pass |
| Ubuntu 24.04 x86_64 | Pass | Pass | Pass | Pass | Pass | Pass |
| Ubuntu 24.04 ARM64 | Pass | Pass | Pass | Pass | Pass | Pass |

Linux used Homebrew Swift 6.4.2, not a preinstalled Swift container toolchain.
The formula test covers version reporting, ordinary wrapping, unwrap, and
commit mode with subject/trailer preservation. The separate
[Linux regression workflow](https://github.com/sethdill/rewrap_markdown/actions/runs/41961286874)
also passed, including the existing static-build and distribution checks.

A local Intel Mac with macOS 13, Homebrew 5.0.6, and Apple Swift 5.9.2 passed
source installation, style, strict online audit, all formula assertions, and
linkage; the temporary CLI and local tap were removed afterward. This older
host is outside current Homebrew Tier 1, so use the native matrix as the main
supported-platform evidence.

The updater reproduced the formula from the real pinned GitHub archive with
no diff. A separate check using the same archive confirmed that a mismatched
requested VERSION is rejected before writing. These results cover the
provisional pin. The publishing checklist above records the final release pin
and public tap verification.
