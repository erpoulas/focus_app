#!/bin/zsh
# Creates the self-signed "Blocker Local Signing" code-signing identity in the login keychain.
# Every build is signed with it, so macOS remembers the Automation permission across builds.
set -euo pipefail
NAME="Blocker Local Signing"
if security find-identity -p codesigning | grep -q "$NAME"; then echo "Already exists: $NAME"; exit 0; fi
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
cat > "$D/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$D/key.pem" -out "$D/cert.pem" -days 3650 -config "$D/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$D/key.pem" -in "$D/cert.pem" -out "$D/id.p12" -passout pass:blocker -name "$NAME"
security import "$D/id.p12" -k ~/Library/Keychains/login.keychain-db -P blocker -T /usr/bin/codesign
echo "Created: $NAME"
