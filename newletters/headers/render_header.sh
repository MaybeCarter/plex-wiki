#!/bin/zsh
# Draws the newsletter's header, hyperdrive-header.png, from header-source.html.
# Run it again only when the drawing changes; the build just links the PNG.
#
#     zsh headers/render_header.sh
#
# It captures the page with WebKit (the engine Apple Mail uses), via snap.swift,
# which is compiled the first time this runs. Needs the Xcode command line tools.
set -e
cd "${0:A:h}"
# The layout (see header-source.html for what each setting does): the wordmark
# large and centered, the streaks running behind it, on one flat navy.
LAYOUT='{size:72, clear:0, even:"#061440"}'
[[ -x .snap && .snap -nt snap.swift ]] || swiftc -O snap.swift -o .snap
sed "s|<head>|<head><script>window.HEADER=$LAYOUT</script>|" header-source.html > .header.html
./.snap .header.html hyperdrive-header.png 584 220
rm .header.html
