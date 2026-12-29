#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="Whisperloom Local Dev"
LOGIN_KC="${HOME}/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning "${LOGIN_KC}" 2>/dev/null | grep -Fq "\"${CERT_NAME}\""; then
    echo "Signing identity '${CERT_NAME}' is already installed and trusted in ${LOGIN_KC}."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

cat > "${TMP_DIR}/cert.cnf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_dn
x509_extensions    = codesign_ext
prompt             = no

[ req_dn ]
CN = ${CERT_NAME}
O  = Whisperloom Local

[ codesign_ext ]
basicConstraints       = critical,CA:FALSE
keyUsage               = critical,digitalSignature
extendedKeyUsage       = critical,codeSigning
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid,issuer
EOF

echo "Generating 10-year local code-signing certificate '${CERT_NAME}' ($0 free, keeps macOS TCC permissions across rebuilds)..."
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "${TMP_DIR}/key.pem" \
    -out "${TMP_DIR}/cert.pem" \
    -days 3650 \
    -config "${TMP_DIR}/cert.cnf" >/dev/null 2>&1

/usr/bin/openssl pkcs12 -export \
    -inkey "${TMP_DIR}/key.pem" \
    -in "${TMP_DIR}/cert.pem" \
    -out "${TMP_DIR}/cert.p12" \
    -passout pass:whisperloom \
    -name "${CERT_NAME}" >/dev/null 2>&1

security import "${TMP_DIR}/cert.p12" \
    -k "${LOGIN_KC}" \
    -P "whisperloom" \
    -T /usr/bin/codesign \
    -T /usr/bin/security >/dev/null

echo "Trusting '${CERT_NAME}' for local code signing (macOS may prompt once for your login password)..."
security add-trusted-cert -d -r trustRoot -p codeSign -k "${LOGIN_KC}" "${TMP_DIR}/cert.pem"

if security find-identity -v -p codesigning "${LOGIN_KC}" | grep -Fq "\"${CERT_NAME}\""; then
    echo "Success: '${CERT_NAME}' is active. Future rebuilds will preserve Microphone & Accessibility permissions."
else
    echo "Warning: Certificate imported into Keychain, awaiting trust confirmation in Keychain Access."
fi
