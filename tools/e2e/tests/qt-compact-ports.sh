# shellcheck shell=bash
# hosts: sunshine
# tags: quick
# shared-host: no
# client: qt
# desc: Qt with Sunshine compact ports on default HTTP, including pairing, video, audio and quit
# shellcheck source=qt-headless.sh
. "$E2E_DIR/tests/qt-headless.sh"

e2e_test() {
    E2E_HOST_NAME="$(e2e_host_start sunshine "" "EXTRA_CONF=port_profile = compact")" || { e2e_expect "compact host starts" false; e2e_done; }
    e2e_client "$E2E_HOST_NAME" serverinfo >"$E2E_ART/profile.json" || { e2e_expect "read compact serverinfo" false; e2e_done; }
    e2e_expect "compact profile active" test "$(e2e_json "$E2E_ART/profile.json" 'd.get("HttpsPort")')" = 47988
    e2e_expect "pair harness for authenticated quit verification" e2e_pair "$E2E_HOST_NAME"
    qt_headless_session
}
