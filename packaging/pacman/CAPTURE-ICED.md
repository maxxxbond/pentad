# Standalone Capture Rust preview distribution

`capture-iced.pin` is separate from the legacy `capture.pin`. The legacy pin remains disabled; the separately approved iced pin names the exact alpha.
The preview does not replace the Qt editor or change the Shell's capture defaults.
A disabled preview is never fetched, signed, advertised, or silently removed if it
was previously published.

## Reviewed public prerelease

- Tag: [iced-v0.1.0-alpha.1](https://github.com/maxxxbond/pentad-capture/releases/tag/iced-v0.1.0-alpha.1)
- Source: `cd81654f2913078cfd8ca7fa932484b1de0887f3`
- Package: `pentad-capture-iced-0.1.0alpha1-1-x86_64.pkg.tar.zst`
- Package SHA256: `58cd8626f137bc787450e48e1867befd6e0d24a8cab5cd59cf67df3e11737832`
- Executable SHA256: `2cf325b74dc73f8e97e70d9dbd21c73b51cdaa61a8705a3f112e89a6d3986d21`
- [Exact main package CI](https://github.com/maxxxbond/pentad-capture/actions/runs/52594805541)

The GitHub release is an unsigned alpha. Its separate repository-signed distribution is verified only after the existing Pacman repository workflow deploys.
The CI built and installed the exact binary in a container, checked its actual
GUI/clipboard against a synthetic image on a private X11 server, and removed it.
These results do not replace physical Wayland compatibility or default parity.

## Activation and verification

1. Verify the public release tag and archive checksum against the reviewed
   source, package metadata and benchmarked executable. A version change needs
   a new immutable package rather than overwriting the reviewed bytes.
2. The approved pin is the exact line below. Any later update requires separate review:

   ```text
   enabled 0.1.0alpha1 1 x86_64 58cd8626f137bc787450e48e1867befd6e0d24a8cab5cd59cf67df3e11737832 cd81654f2913078cfd8ca7fa932484b1de0887f3
   ```

3. Use the existing **Pacman repository** Actions workflow. It fetches the exact
   prerelease filename, validates the SHA256 and .PKGINFO, checks the existing
   configured signing key against the published public key
   (`BAA6670DFC93673A500A22139E24C4499A8B4410`), signs the package and repository
   database, and deploys to the existing GitHub Pages repository. No new key
   or signing bypass is needed.
4. Verify the deployed package, package signature, database signature and exact
   hash at the official repository. In a disposable up-to-date Arch test
   installation, configure the verified existing public key and [pentad]
   repository per the [repository instructions](https://maxxxbond.github.io/pentad/),
   then install and remove the preview using normal signature policy.
   The signed package and its detached signature will be served separately by
   the repository; the checksummed GitHub release remains an unsigned copy.

Only after signed deployment and successful checks should an existing
configured repository user use:

```sh
sudo pacman -Syu pentad/pentad-capture-iced
pentad-capture-iced --help
```

Source-build and GUI support questions belong to the Capture project's release
and support matrix. Do not instruct users to disable signature checks or
install the entire Shell for the standalone preview.
