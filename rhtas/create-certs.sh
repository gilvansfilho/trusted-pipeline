#!/usr/bin/env bash
set -euo pipefail

WORKDIR="rhtas/artifacts/rhtas-pki"
mkdir -p "${WORKDIR}"
cd "${WORKDIR}"

echo "=== Generating RHTAS PKI Hierarchy ==="

# -------------------------------------------------------------
# 1. Enterprise Root CA
# -------------------------------------------------------------
echo "[1/5] Generating Enterprise Root CA..."
openssl ecparam -genkey -name prime256v1 -noout -out root-ca.key

openssl req -new -x509 -sha256 -days 3650 \
  -key root-ca.key \
  -out root-ca.crt \
  -subj "/C=BR/O=Red Hat Consulting/CN=Red Hat Consulting Lab Root Ca" \
  -addext "basicConstraints = critical, CA:TRUE" \
  -addext "keyUsage = critical, keyCertSign, cRLSign" \
  -addext "subjectKeyIdentifier = hash"

# -------------------------------------------------------------
# 2. Fulcio Intermediate CA (Signed by Root CA)
# -------------------------------------------------------------
echo "[2/5] Generating Fulcio Intermediate CA..."
openssl ecparam -genkey -name prime256v1 -noout -out fulcio-intermediate.key

openssl req -new -sha256 \
  -key fulcio-intermediate.key \
  -out fulcio-intermediate.csr \
  -subj "/C=BR/O=Red Hat Consulting/CN=Fulcio Intermediate CA"

cat <<EOF > fulcio-ext.cnf
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, digitalSignature, keyCertSign, cRLSign
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always,issuer
EOF

openssl x509 -req -sha256 -days 1825 \
  -in fulcio-intermediate.csr \
  -CA root-ca.crt \
  -CAkey root-ca.key \
  -CAcreateserial \
  -out fulcio-intermediate.crt \
  -extfile fulcio-ext.cnf

# Fulcio chain bundle: [Issuing CA] + [Root CA]
cat fulcio-intermediate.crt root-ca.crt > fulcio-chain.pem

# -------------------------------------------------------------
# 3. TSA Intermediate CA (Signed by Root CA)
# -------------------------------------------------------------
echo "[3/5] Generating TSA Intermediate CA..."
openssl ecparam -genkey -name prime256v1 -noout -out tsa-intermediate.key

openssl req -new -sha256 \
  -key tsa-intermediate.key \
  -out tsa-intermediate.csr \
  -subj "/C=BR/O=Red Hat Consulting/CN=TSA Intermediate CA"

cat <<EOF > tsa-intermediate-ext.cnf
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, digitalSignature, cRLSign, keyCertSign
extendedKeyUsage = critical, timeStamping
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always,issuer
EOF

openssl x509 -req -sha256 -days 1825 \
  -in tsa-intermediate.csr \
  -CA root-ca.crt \
  -CAkey root-ca.key \
  -CAcreateserial \
  -out tsa-intermediate.crt \
  -extfile tsa-intermediate-ext.cnf

# -------------------------------------------------------------
# 4. TSA Leaf Certificate (Signed by TSA Intermediate CA)
# -------------------------------------------------------------
echo "[4/5] Generating TSA Leaf Certificate..."
openssl ecparam -genkey -name prime256v1 -noout -out tsa-leaf.key

openssl req -new -sha256 \
  -key tsa-leaf.key \
  -out tsa-leaf.csr \
  -subj "/C=BR/O=Red Hat Consulting/CN=TSA Signer Leaf Certificate"

cat <<EOF > tsa-leaf-ext.cnf
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, nonRepudiation
extendedKeyUsage = critical, timeStamping
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always,issuer
EOF

openssl x509 -req -sha256 -days 730 \
  -in tsa-leaf.csr \
  -CA tsa-intermediate.crt \
  -CAkey tsa-intermediate.key \
  -CAcreateserial \
  -out tsa-leaf.crt \
  -extfile tsa-leaf-ext.cnf

# TSA chain bundle: [Leaf Cert] + [Intermediate CA] + [Root CA]
cat tsa-leaf.crt tsa-intermediate.crt root-ca.crt > tsa-chain.pem

# Clean up temporary CSRs and ext files
rm -f *.csr *.cnf *.srl

echo "=== Generation Complete ==="
echo "Files created in ${WORKDIR}/:"
echo " - root-ca.crt / root-ca.key"
echo " - fulcio-intermediate.crt / fulcio-intermediate.key / fulcio-chain.pem"
echo " - tsa-intermediate.crt / tsa-intermediate.key"
echo " - tsa-leaf.crt / tsa-leaf.key / tsa-chain.pem"
