#!/usr/bin/env bash
# Check this host's prerequisites for the workspace (Linux or macOS) and print how to
# install whatever is missing. Exit status: 0 = all required items present, 1 = something
# required is missing. Optional items only warn.
#   tools/doctor.sh [--no-android] [--no-qt] [--no-ios] [--offline]
#     --no-android  don't require JDK / Android SDK (Android builds)
#     --no-ios      don't require Xcode + iOS/tvOS SDKs (iOS builds; macOS only, skipped on Linux)
#     --no-qt       don't require the Qt build toolchain (container engine / Xcode)
#     --offline     skip network checks (ssh to github.com, gh auth)
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

WANT_ANDROID=1; WANT_QT=1; WANT_IOS=1; ONLINE=1
for a in "$@"; do
    case "$a" in
        --no-android) WANT_ANDROID=0 ;;
        --no-qt) WANT_QT=0 ;;
        --no-ios) WANT_IOS=0 ;;
        --offline) ONLINE=0 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

OS="$(os_name)"
DISTRO=""
if [[ "$OS" == linux && -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    DISTRO="$(. /etc/os-release; echo "${ID:-} ${ID_LIKE:-}")"
fi
MISSING=0; WARNED=0

ok()   { printf '  [ok]   %-22s %s\n' "$1" "${2:-}"; }
miss() { printf '  [MISS] %-22s %s\n         install: %s\n' "$1" "${2:-}" "$3"; MISSING=$((MISSING + 1)); }
warn() { printf '  [warn] %-22s %s\n' "$1" "$2"; [[ -n "${3:-}" ]] && printf '         install: %s\n' "$3"; WARNED=$((WARNED + 1)); }
# req|opt NAME DETAIL INSTALL  -> miss or warn
absent() { if [[ "$1" == req ]]; then miss "$2" "$3" "$4"; else warn "$2" "$3" "$4"; fi; }

# Package-manager install hint for a package (names differ per distro; best effort).
pkg() {
    if [[ "$OS" == macos ]]; then echo "brew install $*"
    else
        case "$DISTRO" in
            *arch*) echo "sudo pacman -S --needed $*" ;;
            *fedora*|*rhel*) echo "sudo dnf install $*" ;;
            *debian*|*ubuntu*) echo "sudo apt install $*" ;;
            *) echo "install with your package manager: $*" ;;
        esac
    fi
}

ver_of() { "$@" 2>&1 | head -1 | cut -c1-70; }

echo "Workspace : $WS_ROOT"
echo "Host      : $OS $(uname -m) ($(uname -r)), bash $BASH_VERSION"
echo

echo "== Core =="
if [[ "$OS" == macos ]]; then
    if xcode-select -p >/dev/null 2>&1; then ok "Xcode CLT" "$(xcode-select -p)"
    else miss "Xcode CLT" "(compilers, make, git)" "xcode-select --install"; fi
    # shellcheck disable=SC2016  # install command is printed literally
    if have brew; then ok "Homebrew" "$(brew --prefix)"
    else miss "Homebrew" "(used for gh, cmake, ...)" '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'; fi
fi
for t in git curl make; do
    if have "$t"; then ok "$t" "$(ver_of "$t" --version)"
    else absent req "$t" "" "$(pkg "$t")"; fi
done
if have python3; then ok python3 "$(python3 --version 2>&1)"
else miss python3 "(aqtinstall, setup-deps.py)" "$(pkg python3)"; fi
if have cmake; then ok cmake "$(ver_of cmake --version)"
else miss cmake "(moonlight-common-c tests in merge-feature.sh)" "$(pkg cmake)"; fi
if have gh; then ok gh "$(ver_of gh --version)"
else miss gh "(GitHub CLI: PRs, CI runs)" "$(pkg gh)"; fi
if have claude; then ok "Claude Code" "$(ver_of claude --version)"
else miss "Claude Code" "(claude CLI)" "curl -fsSL https://claude.ai/install.sh | bash   (or: npm install -g @anthropic-ai/claude-code)"; fi
if have node; then ok "node (optional)" "$(node --version) — for workflow syntax checks"
else warn "node (optional)" "only for 'node --check' of .claude/workflows/*.js" "$(pkg node)"; fi
if have shellcheck; then ok "shellcheck (opt.)" "$(shellcheck --version | sed -n 2p)"
else warn "shellcheck (opt.)" "lint tools/*.sh" "$(pkg shellcheck)"; fi

if (( ONLINE )); then
    echo
    echo "== GitHub access =="
    if have gh; then
        if gh auth status >/dev/null 2>&1; then ok "gh auth" "$(gh api user --jq .login 2>/dev/null || echo 'logged in')"
        else miss "gh auth" "(not logged in)" "gh auth login   (GitHub.com, SSH, upload your key)"; fi
    fi
    SSH_OUT="$(ssh -T -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new git@github.com 2>&1 | tr -d '\r' || true)"
    case "$SSH_OUT" in
        *"successfully authenticated"*) ok "ssh github.com" "$(echo "$SSH_OUT" | sed -nE 's/^Hi ([^!]+)!.*/\1/p' | head -1)" ;;
        *) miss "ssh github.com" "($(echo "$SSH_OUT" | tail -1))" 'ssh-keygen -t ed25519 && gh ssh-key add ~/.ssh/id_ed25519.pub   (repos.tsv uses git@github.com: URLs)' ;;
    esac
fi

if (( WANT_QT )); then
    echo
    echo "== Qt build (tools/build-qt.sh) =="
    if [[ "$OS" == macos ]]; then
        dev="$(xcode-select -p 2>/dev/null || true)"
        case "$dev" in
            *Xcode*.app*) ok "Xcode" "$dev" ;;
            *) warn "Xcode (full)" "only CLT selected ($dev); Qt's qmake/macdeployqt work best with full Xcode" "install Xcode from the App Store, then: sudo xcode-select -s /Applications/Xcode.app" ;;
        esac
        if [[ -n "${QT_DIR:-}" ]]; then
            if [[ -x "$QT_DIR/bin/qmake" ]]; then ok "Qt (QT_DIR)" "$("$QT_DIR/bin/qmake" -query QT_VERSION)"
            else miss "Qt (QT_DIR)" "QT_DIR=$QT_DIR has no bin/qmake" "unset QT_DIR to let build-qt.sh install Qt via aqtinstall"; fi
        else
            # shellcheck disable=SC2012
            q="$(ls -d "$WS_TOOLS"/qt/*/macos/bin/qmake 2>/dev/null | tail -1)"
            if [[ -n "$q" ]]; then ok "Qt (tools/qt)" "$("$q" -query QT_VERSION)"
            else ok "Qt" "not installed yet — build-qt.sh installs it via aqtinstall into tools/qt/"; fi
        fi
        if python3 -c 'import venv, ensurepip' >/dev/null 2>&1; then ok "python3 venv" ""
        else miss "python3 venv" "(needed for aqtinstall)" "brew install python"; fi
    else
        eng="$(container_engine)"
        if [[ -n "$eng" ]]; then ok "container engine" "$(ver_of "$eng" --version)"
        else miss "container engine" "(podman or docker; default BUILD_MODE=container)" "$(pkg podman)"; fi
        if have qmake6; then ok "qmake6 (optional)" "BUILD_MODE=native possible"; fi
    fi
fi

if (( WANT_ANDROID )); then
    echo
    echo "== Android build (tools/build-android.sh) =="
    jdk=""
    for c in "${JAVA_HOME:-}" "$WS_TOOLS/jdk/current"; do
        [[ -n "$c" && -x "$c/bin/java" ]] && { jdk="$c"; break; }
    done
    if [[ -z "$jdk" && "$OS" == macos ]]; then
        jdk="$(/usr/libexec/java_home -v 17+ 2>/dev/null || true)"
        [[ -z "$jdk" && -x "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java" ]] && jdk="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
    fi
    if [[ -z "$jdk" && "$OS" == linux ]]; then
        for c in /usr/lib/jvm/java-2[0-9]-openjdk* /usr/lib/jvm/java-17-openjdk*; do
            [[ -x "$c/bin/java" ]] && { jdk="$c"; break; }
        done
    fi
    jmaj=""; [[ -n "$jdk" ]] && jmaj="$("$jdk/bin/java" -version 2>&1 | sed -nE '1s/.*version "([0-9]+).*/\1/p')"
    if [[ -n "$jmaj" && "$jmaj" -ge 17 ]]; then ok "JDK >= 17" "$jdk (java $jmaj)"
    else
        if [[ "$OS" == macos ]]; then h="brew install --cask temurin@21   (or JDK_DOWNLOAD=1 tools/build-android.sh)"
        else h="$(pkg jdk21-openjdk)   (or JDK_DOWNLOAD=1 tools/build-android.sh)"; fi
        miss "JDK >= 17" "${jdk:+found $jdk (java $jmaj)}" "$h"
    fi
    sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
    if [[ -z "$sdk" ]]; then
        for c in "$HOME/Library/Android/sdk" "$HOME/Android/Sdk" /opt/homebrew/share/android-commandlinetools /usr/local/share/android-commandlinetools; do
            [[ -d "$c" ]] && { sdk="$c"; break; }
        done
    fi
    if [[ "$OS" == macos ]]; then
        sdkhint='brew install --cask android-commandlinetools   (SDK root: /opt/homebrew/share/android-commandlinetools) or install Android Studio (~/Library/Android/sdk)'
    else
        sdkhint='install Android Studio, or unpack https://developer.android.com/studio#command-line-tools-only to ~/Android/Sdk/cmdline-tools/latest'
    fi
    if [[ -n "$sdk" && -d "$sdk" ]]; then
        ok "Android SDK" "$sdk"
        sm=""
        for c in "$sdk"/cmdline-tools/latest/bin/sdkmanager "$sdk"/cmdline-tools/*/bin/sdkmanager "$(command -v sdkmanager || true)"; do
            [[ -n "$c" && -x "$c" ]] && { sm="$c"; break; }
        done
        if [[ -n "$sm" ]]; then ok "sdkmanager" "$sm"
        else miss "sdkmanager" "(cmdline-tools; installs NDK/platforms on demand)" "$sdkhint"; fi
        # shellcheck disable=SC2012
        ndks="$(ls "$sdk/ndk" 2>/dev/null | tr '\n' ' ')"
        if [[ -n "$ndks" ]]; then ok "Android NDK" "$ndks"
        else ok "Android NDK" "none yet — build-android.sh installs the version app/build.gradle wants"; fi
    else
        miss "Android SDK" "(ANDROID_HOME unset / not found)" "$sdkhint"
    fi
fi

if (( WANT_IOS )); then
    echo
    echo "== iOS build (tools/build-ios.sh) =="
    if [[ "$OS" != macos ]]; then
        ok "iOS" "not buildable on Linux — alantian/moonlight-ios CI builds the IPAs"
    else
        dev="$(xcode-select -p 2>/dev/null || true)"
        case "$dev" in
            *Xcode*.app*) ok "Xcode" "$(xcodebuild -version 2>/dev/null | head -1)" ;;
            *) miss "Xcode (full)" "only ${dev:-nothing} selected; iOS/tvOS need full Xcode" "install Xcode from the App Store, then: sudo xcode-select -s /Applications/Xcode.app" ;;
        esac
        sdks="$(xcodebuild -showsdks 2>/dev/null || true)"
        for p in "iphoneos:iOS" "appletvos:tvOS"; do
            if grep -q -- "-sdk ${p%%:*}" <<<"$sdks"; then ok "${p#*:} SDK" "$(grep -o -- "-sdk ${p%%:*}[0-9.]*" <<<"$sdks" | head -1 | cut -c6-)"
            else miss "${p#*:} SDK" "" "xcodebuild -downloadPlatform ${p#*:}"; fi
        done
    fi
fi

echo
echo "== Workspace =="
if [[ -d "$WS_ROOT/mine/moonlight-qt/.git" ]]; then ok "repos cloned" "mine/ present"
else warn "repos cloned" "mine/ missing" "tools/bootstrap.sh"; fi


echo
echo "== Windows VM (optional: tools/build-qt-winvm.sh, e2e qt-windows) =="
. "$WS_TOOLS/lib/winvm.sh"
if [[ -z "$(winvm_target)" ]]; then
    ok "Windows VM" "not configured (WINVM_SSH unset: those steps SKIP)"
elif ! (( ONLINE )); then
    ok "Windows VM" "configured (--offline: not contacted)"
elif ! winvm_ssh 'exit 0' >/dev/null 2>&1 </dev/null; then
    warn "Windows VM" "WINVM_SSH is set but the VM does not answer over ssh (key auth, BatchMode)" ""
else
    vm="$(printf '%s\n' "\$q = @(Get-ChildItem 'C:\\Qt\\*\\msvc2022_64\\bin\\qmake.exe' -ErrorAction SilentlyContinue | ForEach-Object { \$_.FullName.Split('\\')[2] }) -join ','; \$vs = & \"\${env:ProgramFiles(x86)}\\Microsoft Visual Studio\\Installer\\vswhere.exe\" -latest -products * -property catalog_productDisplayVersion 2>\$null; Write-Output \"Qt [\$q], VS Build Tools [\$vs]\"" | winvm_ps 2>/dev/null | tr -d '\r' | tail -1)"
    ok "Windows VM" "reachable; ${vm:-?}; session (state:name, Active sessions of others): $(winvm_session_info 2>/dev/null)"
    if why="$(winvm_busy)"; then warn "Windows VM busy" "$why" ""; fi
fi

echo
if (( MISSING > 0 )); then
    echo "doctor: $MISSING required item(s) missing, $WARNED warning(s)."
    exit 1
fi
echo "doctor: all required items present ($WARNED warning(s))."
