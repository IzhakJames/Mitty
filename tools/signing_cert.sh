#!/bin/bash
# Makes (or removes) "Mitty Local Signing": a self-signed code-signing certificate in your
# login keychain. build.sh signs with it when it's there, so every build has the same identity
# (its designated requirement names this certificate, not the build's hash), and macOS keeps
# treating new builds as the same app (Login Items, permissions). It's only trusted on this Mac;
# to share Mitty with others you'd need a Developer ID certificate and notarization instead.
#
#   tools/signing_cert.sh            create it (does nothing if it already exists)
#   tools/signing_cert.sh --status   show whether it's there
#   tools/signing_cert.sh --remove   delete it and its private key from the keychain
set -euo pipefail

NAME="Mitty Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

have() { security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; }

case "${1:-}" in
  --status)
    if have; then
      echo "✅ \"$NAME\" is in your login keychain:"
      security find-certificate -c "$NAME" -Z "$KEYCHAIN" | grep SHA-1
    else
      echo "No \"$NAME\" certificate; build.sh signs ad hoc."
    fi
    exit 0 ;;
  --remove)
    if have; then
      security delete-identity -c "$NAME" "$KEYCHAIN" >/dev/null
      echo "🗑  Removed \"$NAME\" (certificate and private key). build.sh will sign ad hoc."
    else
      echo "No \"$NAME\" certificate to remove."
    fi
    exit 0 ;;
  "") ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

if have; then
  echo "✅ \"$NAME\" already exists; nothing to do."
  exit 0
fi

# macOS's own LibreSSL: its PKCS#12 files are ones `security import` can read
# (Homebrew's OpenSSL 3 encrypts them in a way it can't).
OPENSSL=/usr/bin/openssl
TMP="$(mktemp -d)"
trap '/bin/rm -rf "$TMP"' EXIT
PASS="$("$OPENSSL" rand -hex 16)"

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout "pass:$PASS"
# -T: codesign may use the private key without asking each build
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "✅ Created \"$NAME\" (valid 20 years) in your login keychain. build.sh will sign with it."
