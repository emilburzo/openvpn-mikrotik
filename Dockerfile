# OpenVPN server for MikroTik clients, on Alpine. Nothing else: no entrypoint script, no config, no keys.
#
# OpenVPN 2.6, built from Alpine's own package recipe with one upstream commit reverted. See README.md.
# - RouterOS doesn't negotiate data ciphers and its client defaults to BF-CBC ("blowfish128"). 2.6
#   still serves that through OpenSSL's legacy provider; 2.8 drops it.
# - RouterOS v6 sends a second reset packet on every connect. 2.6.22 and 2.7.6 started ignoring it,
#   so its handshake never finishes. patches/revert-hard-reset-check.patch undoes that.
# Instead of publishing an image MikroTiks can't connect to, the build fails when the Alpine release
# has no OpenVPN 2.6, when the patch no longer applies, or when upstream's unit tests fail.
FROM alpine:3.23 AS build
RUN apk upgrade --no-cache && apk add --no-cache abuild build-base git
# Alpine's recipe from the base image's release: the version, build flags, Alpine's own patches and
# its checksum of the upstream tarball. From Alpine's GitHub mirror, since gitlab.alpinelinux.org
# turns CI runners away.
RUN branch="$(cut -d. -f1,2 /etc/alpine-release)-stable" \
 && git clone -q --depth 1 --filter=blob:none --sparse --branch "$branch" \
      https://github.com/alpinelinux/aports.git /aports \
 && git -C /aports sparse-checkout set main/openvpn \
 && . /aports/main/openvpn/APKBUILD \
 && case "$pkgver" in 2.6.*) ;; *) echo "Alpine $branch has OpenVPN $pkgver, not 2.6" >&2; exit 1 ;; esac
WORKDIR /aports/main/openvpn
COPY patches/revert-hard-reset-check.patch .
# The patch goes last, its checksum next to Alpine's. abuild also runs upstream's unit tests.
RUN printf '\nsource="$source revert-hard-reset-check.patch"\nsha512sums="$sha512sums\n%s\n"\n' \
      "$(sha512sum revert-hard-reset-check.patch)" >> APKBUILD \
 && . ./APKBUILD \
 && apk add --no-cache $makedepends $checkdepends \
 && abuild-keygen -a -n && cp /root/.abuild/*.rsa.pub /etc/apk/keys/ \
 && abuild -F -d \
 && mv "/root/packages/main/$(apk --print-arch)/openvpn-$pkgver-r$pkgrel.apk" /openvpn.apk

FROM alpine:3.23
COPY --from=build /openvpn.apk /tmp/
# Upgrade first: the base image can lag behind Alpine's repo (e.g. OpenSSL), and the weekly
# rebuild is there to pick up those fixes.
RUN apk upgrade --no-cache \
 && apk add --no-cache --allow-untrusted /tmp/openvpn.apk \
 && rm /tmp/openvpn.apk
