#!/bin/sh
# Builds build/Aside.app. With --install, moves it to /Applications.
set -eu
cd "$(dirname "$0")/.."

swift build -c release
app=build/Aside.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Aside" "$app/Contents/MacOS/Aside"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Signed for this Mac only. Sharing the app needs an Apple Developer ID.
# Always with the same certificate, because macOS ties permissions, such as for the calendar, to it. It is made here on
# the first run and is in a keychain of its own, so it needs no password from the user and changes no other keychain.
signing="$HOME/Library/Application Support/Aside/Signing"
keychain="$signing/aside.keychain-db"
if [ ! -f "$keychain" ]; then
    mkdir -p "$signing"
    chmod 700 "$signing"
    new=$(mktemp -d "$signing/new.XXXXXX")
    trap 'rm -rf "$new"' EXIT
    openssl rand -hex 24 > "$signing/password"
    password=$(cat "$signing/password")
    printf '%s\n' '[req]' 'distinguished_name=name' 'x509_extensions=use' 'prompt=no' '[name]' 'CN=Aside on this Mac' '[use]' \
        'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' > "$new/config"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$new/config" -keyout "$new/key" -out "$new/certificate" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$new/key" -in "$new/certificate" -out "$new/both.p12" -passout "pass:$password"
    security create-keychain -p "$password" "$new/keychain-db"
    security import "$new/both.p12" -k "$new/keychain-db" -P "$password" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$new/keychain-db" >/dev/null 2>&1
    # Only a finished keychain gets the name that the next run looks for.
    mv "$new/keychain-db" "$keychain"
fi
security unlock-keychain -p "$(cat "$signing/password")" "$keychain"
identity=$(security find-identity -p codesigning "$keychain" | awk '/Aside on this Mac/ { print $2; exit }')
# macOS 26 finds the certificate only if its keychain is in the search list, so it is there while signing.
search=$(security list-keychains -d user | tr '\n' ' ')
eval "security list-keychains -d user -s $search \"\$keychain\""
status=0
codesign --force --keychain "$keychain" --sign "$identity" "$app" || status=$?
eval "security list-keychains -d user -s $search"
[ "$status" = 0 ] || exit "$status"
echo "Built $PWD/$app"

if [ "${1:-}" = "--install" ]; then
    rm -rf /Applications/Aside.app
    # Not a copy, because Spotlight and Start at login could then open the wrong one.
    mv "$app" /Applications/Aside.app
    echo "Installed /Applications/Aside.app"
fi
