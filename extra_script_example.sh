#!/usr/bin/env sh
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

#
# An example for build_wine_container --extra. It runs on the host, as you, after Wine is installed and before the
# image is committed. The working container's name is the first argument; act on it with buildah. Package lists are
# still present, so apt-get install works without an apt-get update.
#
# Copy it into extra/ (ignored by git) and adapt it there:
#   build_wine_container -e extra/my_app.sh -n my-app
#
set -eu

WORKING_NAME="$1"

echo "*** Customizing $WORKING_NAME"

# Install packages without debconf prompts, e.g. fonts many old apps expect (the base image enables only main):
# buildah run --env DEBIAN_FRONTEND=noninteractive "$WORKING_NAME" -- \
#     apt-get install -y --no-install-recommends fonts-liberation fonts-dejavu-core

# Copy files from the host into the image:
# buildah copy "$WORKING_NAME" ./my_app.reg /opt/my_app/

# Set image configuration, e.g. silence Wine's debug output:
# buildah config --env WINEDEBUG=-all "$WORKING_NAME"

echo "*** Custom configuration done."
