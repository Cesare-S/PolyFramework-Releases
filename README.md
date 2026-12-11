# PolyFramework releases

Install the native `poly` command, engine and PHP/Python worker SDKs. Downloads are public. The default installer selects the latest stable release.

**Linux and macOS** (AMD64 or ARM64, curl, and sha256sum or shasum)

```sh
curl -fsSL https://raw.githubusercontent.com/Cesare-S/PolyFramework-Releases/main/install.sh | sh
```

**Windows** (AMD64 or ARM64, Windows PowerShell 5.1+ or PowerShell 7)

```powershell
$installer = (Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/Cesare-S/PolyFramework-Releases/main/install.ps1 -ErrorAction Stop).Content
& ([scriptblock]::Create($installer))
```

Rerun the installer to update or repair the installation. Unix selects a writable standard bin directory and prints shell activation instructions when needed. Windows installs under `%LOCALAPPDATA%\PolyFramework\bin` and updates the user PATH. Set `POLY_VERSION` to an exact version (for example `0.1.0-dev` for a published preview) before running the installer to pin a release. Stop running instances of the Windows CLI before replacing the executable.

```sh
poly --version
poly create my-app
cd my-app
poly dev
```

Install PHP CLI 8+ with JSON for the default native starter. Open http://127.0.0.1:8080 or try the controller at /greet/Mario. Run `docker compose up --build` in the same project to use the optional container with PHP included. For a Python application use `poly new my-python-app --language python --type web` and install Python 3.8+.

Each tagged release includes six native binaries, a version marker and SHA-256 checksums. The CLI embeds the redistributable SDKs, templates and license notices. Unix systems manage worker process groups. Windows support is experimental and currently manages direct worker processes only. Consult the release notes for validation coverage. [Downloads](https://github.com/Cesare-S/PolyFramework-Releases/releases)
