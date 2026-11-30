#
# MIT License
#
# Copyright (c) 2021-2026 Tony Walker
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#
# shellcheck shell=bash
#
# Sourced by build_wine_container and run_wine_container. Only what both scripts must agree on lives here.
#

# Defaults the two scripts must share, so that a plain build followed by a plain run finds the same image and volume
# shellcheck disable=SC2034
IMAGE_NAME="wine_container"
# shellcheck disable=SC2034
HOME_VOLUME="wine_volume"

die() {
    echo "Error: $*" >&2
    exit 1
}

warn() {
    echo "Warning: $*" >&2
}

display_help_footer() {
    echo ""
    echo "For more information, see: https://github.com/tonywalker1/wine-container"
}

# check_dependencies COMMAND...: exit unless every COMMAND is on PATH
check_dependencies() {
    local missing=() command
    for command in "$@"; do
        command -v "$command" >/dev/null 2>&1 || missing+=("$command")
    done
    if [ ${#missing[@]} -gt 0 ]; then
        die "dependencies missing: ${missing[*]}"
    fi
}

# require_argument OPTION VALUE: exit unless OPTION was given a value
require_argument() {
    if [ -z "${2:-}" ] || [[ "$2" == -* ]]; then
        die "$1 requires an argument"
    fi
}

# reject_argument ARGUMENT: exit with a message that names the unrecognized ARGUMENT
reject_argument() {
    if [[ "$1" == -* ]]; then
        die "unknown option '$1'; see --help"
    fi
    die "unexpected argument '$1'; see --help"
}

ensure_volume_exists() {
    local volume_name="$1"
    if ! podman volume exists "$volume_name"; then
        echo "* Creating volume $volume_name..."
        podman volume create "$volume_name" >/dev/null || die "failed to create volume $volume_name"
    fi
}
