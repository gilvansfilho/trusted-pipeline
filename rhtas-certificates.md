# Required Certificates

## Fulcio
* Objetivo: Short-lived X.509 Certificate Authority que emite certificados efêmeros de code-signing para clientes com base em autenticação OIDC.
* Tipo: Certificate Authority (Root CA ou Issuing/Subordinate CA encadeada a uma enterprise PKI).
* Key Specifications:
  - Algorithm: ECDSA P-256 (prime256v1 / secp256r1).
* Subject & Common Name (CN):
  - Common Name (CN): ex., `Fulcio Root CA` ou `Fulcio Intermediate CA` (por exemplo, `CN=Fulcio Root CA, O=BANESTES, C=BR`).
  - Nomenclatura recomendada: Distinta de certificados TLS/server para refletir sua função específica de CA de code-signing.
* Extensões e Requisitos (X.509 Extensions & Requirements):
  - Basic Constraints: CA:TRUE (Critical).
  - Key Usage: Certificate Sign, CRL Sign (Critical).
* Certificate Chain:
  - Full PEM chain contendo o certificado da Issuing CA seguido pelo certificado da Root CA.

Para gerar o cadeia de certificado
```
cat fulcio-intermediate.pem enterprise-root.pem > fulcio-chain.pem
```

## TSA
* Objetivo: Timestamp Authority que emite timestamp tokens compatíveis com a RFC 3161 para verificar assinaturas além do tempo de vida útil dos certificados efêmeros.
* Tipo: Certificado Timestamping End-Entity (Leaf) encadeado a uma Root CA.
* Key Specifications:
  - Algorithm: ECDSA P-256 (prime256v1 / secp256r1).
* Subject & Common Name (CN):
  - Leaf/Folha CN: ex., `TSA Timestamping Signer` ou `Timestamp Authority Leaf` (por exemplo, `CN=TSA Signer, O=BANESTES, C=BR`).
  - Issuing/Root CA CN: ex., `TSA Root CA`.
* Extensões e Requisitos (X.509 Extensions & Requirements):
  - Basic Constraints: CA:FALSE (para o leaf signer).
  - Key Usage: Digital Signature, Non-Repudiation (Critical).
  - Extended Key Usage (EKU): Time Stamping (OID: 1.3.6.1.5.5.7.3.8) (Critical).
* Certificate Chain:
  - Concatenated PEM chain: Leaf certificate + Intermediate CA opcional + Root CA certificate.

Para gerar o cadeia de certificado
```
cat tsa-leaf.pem tsa-intermediate.pem enterprise-root.pem > tsa-chain.pem
```

# Estrutura PKI

```
Enterprise CA Root ──> Fulcio Intermediate CA (used by Fulcio) ──> [Ephemeral Code-Signing Leaf Certs]
  |
  |
  | ─────────────────> TSA Intermediate CA ──> TSA Leaf Certificate (used by TSA)
```

| Certificate | Basic Constraints | Key Usage | Algorithm | Extended Key Usage (EKU) |
| ----------- | ----------------- | --------- | --------- | ------------------------ |
| Fulcio Intermediate CA | CA:TRUE, pathlen:0 | Certificate Sign, CRL Sign (Critical) | ECDSA P-256 (prime256v1 / secp256r1). | codeSigning (Optional: can be unconstrained or include codeSigning) |
| TSA Leaf Certificate | CA:FALSE (Critical) | Digital Signature, Non Repudiation (Critical) | ECDSA P-256 (prime256v1 / secp256r1). | timeStamping (Critical / OID 1.3.6.1.5.5.7.3.8) |