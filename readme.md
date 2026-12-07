# WIP: Trusted Pipeline

Esse é um laboratório que busca demonstrar como implantar no Red Hat Openshift Container Platform uma solução de pipeline segura (trusted software supply chain) usando as seguintes soluções de middleware:

- Red Hat Build of Keycloak
- Red Hat Trusted Profile Analyzer
- Red Hat Trusted Artifact Signer
- Red Hat Openshift Pipelines + Tekton Chains

## Preparação do Ambiente

Antes de iniciar defina as seguintes variáveis de ambiente:

- CLUSTER_DOMAIN
- RHBK_OPERATOR_CHANNEL
- RHTAS_TUF_STORAGE_CLASS

Exemplo:

```
export CLUSTER_DOMAIN="apps.cluster-52k9v.dyn.redhatworkshops.io"
export RHBK_OPERATOR_CHANNEL="stable-v26.4"
export RHTAS_TUF_STORAGE_CLASS="ocs-external-storagecluster-cephfs"
```

> [!IMPORTANT]  
> O storage class do TUF deve suportar RWX.

Ou atualize e use o arquivo `.env`:

```
set -a
source .env
set +a
```

## Instalação do Red Hat Build of Keycloak

### Instalar o Operator

```
envsubst < rhbk/operator/1-namespace.yaml | oc apply -f -
envsubst < rhbk/operator/2-operator-group.yaml | oc apply -f -
envsubst < rhbk/operator/3-subscription.yaml | oc apply -f -
```

### Instalar o RHBK e seus pre-reqs

```
# Deploy de um banco de dados postgresql (Pré-Requisito do RHBK)
envsubst < rhbk\instance\1-tssc-rhbk-database.yaml | oc apply -f -

# Aguarde o banco de dados ficar pronto
oc wait --for=jsonpath='{.status.phase}'=Running pod -l app=tssc-rhbk-database

# Deploy do RHBK
envsubst < rhbk\instance\2-tssc-rhbk-instance.yaml | oc apply -f -
```

### Criar e preparar o realm da stack de TSSC

> [!IMPORTANT]  
> Fonte: https://github.com/guacsec/trustify/blob/main/docs/book/modules/admin/pages/infrastructure.adoc#_keycloak_config_script (Adaptado para esse laboratório)

> [!WARNING]  
> Atualize a variável `RHBK_KCADM_PATH` com o valor correspondente em sua máquina / estação de trabalho

```
RHBK_KEYCLOAK_ADMIN_USERNAME=$(oc get secret keycloak-initial-admin -n tssc-rhbk -o jsonpath='{.data.username}' | base64 --decode)
RHBK_KEYCLOAK_ADMIN_PASSWORD=$(oc get secret keycloak-initial-admin -n tssc-rhbk -o jsonpath='{.data.password}' | base64 --decode)
RHBK_TSSC_REALM_NAME=tssc
RHBK_HOSTNAME=$(echo https://tssc-rhbk.$CLUSTER_DOMAIN)
RHBK_KCADM_PATH=/path/to/kcadm.sh
#RHBK_KCADM_PATH=/home/gfilho/Documents/lab/rhbk-26.4.10/bin/kcadm.sh
TPA_NAMESPACE=tssc

./rhbk/keycloak-setup.sh \
  --kcadm-path $RHBK_KCADM_PATH \
  --keycloak-url $RHBK_HOSTNAME \
  --keycloak-admin $RHBK_KEYCLOAK_ADMIN_USERNAME \
  --keycloak-admin-password $RHBK_KEYCLOAK_ADMIN_PASSWORD \
  --base-hostname $CLUSTER_DOMAIN \
  --namespace $TPA_NAMESPACE \
  --realm $RHBK_TSSC_REALM_NAME \
  --init-data ./rhbk/artifacts/realm_setup
```

O script irá indicar o arquivo onde as secrets dos clients criados foram armazenadas. Faça o source desse arquivo e delete o mesmo antes de prosseguir:
```
set -a
source /tmp/keycloak-123123.txt #ajuste o nome do arquivo de acordo com o seu ambiente
set +a
rm /tmp/keycloak-123123.txt
```

> [!WARNING]  
> Não esqueça de remover o arquivo com credenciais de clientes antes de prosseguir.

## Instalação do Red Hat Trusted Profile Analyzer

### Instalar o Operator
```
envsubst < rhtpa/operator/1-namespace.yaml | oc apply -f -
envsubst < rhtpa/operator/2-operator-group.yaml | oc apply -f -
envsubst < rhtpa/operator/3-subscription.yaml | oc apply -f -
```

### Instalar o RHTPA e seus pre-reqs

#### Deploy de um banco de dados postgresql (Pré-Requisito do RHTAP)

Crie uma instância de banco de dados postgres

```
envsubst < rhtpa/instance/0-tssc-tpa-database.yaml | oc apply -f -
```

Crie as secrets com as credenciais de banco de dados
```
envsubst < rhtpa/instance/1-tssc-tpa-database-user-credentials.yaml | oc apply -f -
envsubst < rhtpa/instance/2-tssc-tpa-database-admin-credentials.yaml | oc apply -f -
```

#### Bucket S3

Crie um bucket para o Rekor e secret com dados de acesso ao bucket
```
# Criação de um bucket no ODF
envsubst < rhtpa/instance/3-tssc-tpa-storage.yaml | oc apply -f -

# Define o HOSTNAME do Bucket S3 com o dns interno do odf 
# Se você tiver problemas com certificado auto-assinado, tente utilizar o DNS externo com o comando abaixo ou configurar a cadeia de confiança do RHTPA
# noobaa status -n openshift-storage |& grep 'Address\|DNS'
export TPA_BUCKET_HOST=$(oc get configmap tssc-tpa-bucket -n trusted-profile-analyzer -o jsonpath='{.data.BUCKET_HOST'})
#export TPA_BUCKET_HOST=$(noobaa status -n openshift-storage 2>&1 | grep 'Address\|DNS' | grep 'S3 Add' -A 2 | grep External | sed -E 's/.*https?:\/\/([^:]+):[0-9]+.*/\1/')
export TPA_BUCKET_NAME=$(oc get configmap tssc-tpa-bucket -n trusted-profile-analyzer -o jsonpath='{.data.BUCKET_NAME'})
export TPA_BUCKET_PORT=$(oc get configmap tssc-tpa-bucket -n trusted-profile-analyzer -o jsonpath='{.data.BUCKET_PORT'})
export TPA_BUCKET_ACCESS_KEY=$(oc get secret tssc-tpa-bucket -n trusted-profile-analyzer -o go-template='{{index .data "AWS_ACCESS_KEY_ID"}}')
export TPA_BUCKET_SECRET=$(oc get secret tssc-tpa-bucket -n trusted-profile-analyzer -o go-template='{{index .data "AWS_SECRET_ACCESS_KEY"}}')

# Valida que todas as variavéis acima foram preenchidas corretamente
printenv TPA_BUCKET_HOST
printenv TPA_BUCKET_NAME
printenv TPA_BUCKET_PORT
printenv TPA_BUCKET_ACCESS_KEY
printenv TPA_BUCKET_SECRET

# Cria a secret com as credenciais de acesso ao bucket s3
envsubst < rhtpa/instance/4-tssc-tpa-storage-credentials.yaml | oc apply -f -
```

#### Secret com client-secret do client oidc do RHBK
```
# Atualize com o client secret do client tssc-tpa-cli do realm tssc-tpa
envsubst < rhtpa/instance/5-tssc-tpa-oidc-cli-credentials.yaml | oc apply -f -
```

#### Deploy do RHTPAS

Cria a instância do TPA
```
envsubst < rhtpa/instance/6-tssc-tpa-instance.yaml | oc apply -f -
```

### Validação do RHTPA

Valide se o client `tssc-tpa-cli` está com permissão para realizar o upload de SBOMs:

```
TPA_SERVER_URL="https://$(oc get route -l app.kubernetes.io/component=server -n trusted-profile-analyzer -o json | jq -r '.items[0].spec.host')"
RHBK_SERVER_URL="https://$(oc get route -n tssc-rhbk -o yaml -l app=keycloak -o json | jq -r '.items[0].spec.host')/realms/tssc/.well-known/openid-configuration" 

TOKEN_EP=$(curl "$RHBK_SERVER_URL" | jq -r .token_endpoint)
TOKEN=$(curl -s -X POST "$TOKEN_EP" \
  -d grant_type=client_credentials \
  -d client_id="tssc-tpa-cli" \
  -d client_secret="ATUALIZAR-SECRET" | jq -r .access_token)

curl -X POST ${TPA_SERVER_URL}/api/v3/sbom?id=test-sbom  -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" --data-binary @./rhtpa/artifacts/test-sbom.json
```
> [!NOTE]  
> Atualiza o `client_secret` no comando de obtenção de token. Você deve utilizar o cliente `tssc-tpa-cli`.

> [!WARNING]  
> Não prossiga caso ocorram erros para enviar o arquivo SBOM de exemplo.

## Instalação do Red Hat Trusted Artifact Signer

### Instalar o Operator
```
envsubst < rhtas/operator/1-namespace.yaml | oc apply -f -
envsubst < rhtas/operator/2-operator-group.yaml | oc apply -f -
envsubst < rhtas/operator/3-subscription.yaml | oc apply -f -
```

> [!IMPORTANT]  
> Aprove MANUALMENTE a instalação do operator antes de prosseguir.

### Instalar o RHTAS e seus pre-reqs

#### Deploy de um banco de dados postgresql (Pré-Requisito do RHTAS para o Trillian)

Crie uma instância de banco de dados postgres
```
envsubst < rhtas/instance/0-tssc-tas-database.yaml | oc apply -f -
```

Após a criação do banco de dados é necessário inicializar o `schema` do mesmo:

```
# obtenha o nome do pod
oc project tssc-tas-database
POD_NAME=$(oc get pods -n tssc-tas-database --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')

#acesse o pod via rsh
oc rsh $POD_NAME

# inicialize o banco de dados
curl https://raw.githubusercontent.com/securesign/trillian/main/storage/postgresql/schema/storage.sql  | psql -h localhost -p 5432 -U postgresql -d postgresql -f -
```

Crie a secret com os dados de acesso ao banco de dados
```
envsubst < rhtas/instance/1-tssc-tas-database-secret.yaml | oc apply -f -
```

#### Certificados (Fulcio, TSA)

Use o script `rhtas/create-certs.sh` para gerar os certificados necessários:
```
chmod +x rhtas/create-certs.sh
./create-certs.sh
```

> serão gerados certificados em `rhtas/artifacts/rhtas-pki`

*Criar secret com a cadeia de certificado (CA) e chave do Fucio*
```
oc create secret generic fulcio-custom-ca \
  --from-file=private=rhtas/artifacts/rhtas-pki/fulcio-intermediate.key \
  --from-file=cert=rhtas/artifacts/rhtas-pki/fulcio-chain.pem \
  -n trusted-artifact-signer
```

*Criar secret com o certificado (leaf) e chave do TSA*

```
oc create secret generic tsa-custom-cert \
  --from-file=private=rhtas/artifacts/rhtas-pki/tsa-leaf.key \
  --from-file=cert=rhtas/artifacts/rhtas-pki/tsa-chain.pem \
  -n trusted-artifact-signer
```

#### Bucket S3

Crie um bucket para o Rekor e secret com dados de acesso ao bucket
```
# Criação de um bucket no ODF
envsubst < rhtas/instance/2-tssc-tas-storage.yaml | oc apply -f -

# Define o HOSTNAME do Bucket S3 com o dns interno do odf 
# Se você tiver problemas com certificado auto-assinado, tente utilizar o DNS externo com o comando abaixo ou configurar a cadeia de confiança do RHTAS
# noobaa status -n openshift-storage |& grep 'Address\|DNS'
export TAS_BUCKET_HOST=$(oc get configmap tssc-tas-rekor-bucket -n trusted-artifact-signer -o jsonpath='{.data.BUCKET_HOST'})
#export TAS_BUCKET_HOST=$(noobaa status -n openshift-storage 2>&1 | grep 'Address\|DNS' | grep 'S3 Add' -A 2 | grep External | sed -E 's/.*https?:\/\/([^:]+):[0-9]+.*/\1/')
export TAS_BUCKET_NAME=$(oc get configmap tssc-tas-rekor-bucket -n trusted-artifact-signer -o jsonpath='{.data.BUCKET_NAME'})
export TAS_BUCKET_PORT=$(oc get configmap tssc-tas-rekor-bucket -n trusted-artifact-signer -o jsonpath='{.data.BUCKET_PORT'})
export TAS_BUCKET_ACCESS_KEY=$(oc get secret tssc-tas-rekor-bucket -n trusted-artifact-signer -o go-template='{{index .data "AWS_ACCESS_KEY_ID"}}')
export TAS_BUCKET_SECRET=$(oc get secret tssc-tas-rekor-bucket -n trusted-artifact-signer -o go-template='{{index .data "AWS_SECRET_ACCESS_KEY"}}')

# Valida que todas as variavéis acima foram preenchidas corretamente
printenv TAS_BUCKET_HOST
printenv TAS_BUCKET_NAME
printenv TAS_BUCKET_PORT
printenv TAS_BUCKET_ACCESS_KEY
printenv TAS_BUCKET_SECRET

# Cria a secret com as credenciais de acesso ao bucket s3
envsubst < rhtas/instance/3-tssc-tas-storage-credentials.yaml | oc apply -f -
```

#### Deploy do SecureSign

```
envsubst < rhtas/instance/4-tssc-tas-securesign.yaml | oc apply -f -
```

### Validação do RHTAS 

```
# Export service configuration
export TUF_URL=$(oc get tuf -o jsonpath='{.items[0].status.url}' -n trusted-artifact-signer)
export COSIGN_OIDC_CLIENT_ID="trusted-artifact-signer"
export COSIGN_YES="true"
export ROOT_CHECKSUM=$(curl -s "$TUF_URL/1.root.json" | sha256sum | awk '{print $1}')

# Initialize TUF root
cosign initialize --mirror "$TUF_URL" --root "$TUF_URL/1.root.json" --root-checksum "$ROOT_CHECKSUM"
```
> [!IMPORTANT]  
> As configurações realizadas acima serão utilizadas para validação de assinatura tanto de commits quanto de imagem. Garanta que as variáveis acima foram corretamentas definidas antes de prosseguir.


#### Assinar um commit do git

> [!IMPORTANT]  
> Serão necessárias as ferramentas `cosign`, `gitsign` e `git`
> Fonte: https://docs.redhat.com/pt-br/documentation/red_hat_trusted_artifact_signer/1.5/secure-signing_and_verifying_commits_by_using_gitsign_from_the_command_line_interface

Crie um repositório git local para tester
```
cd ..
mkdir repo-test
cd repo-test
git init
```

Configure o git, no repo local, para realizar assinatura do commit
```
git config --local commit.gpgsign true
git config --local tag.gpgsign true
git config --local gpg.x509.program gitsign
git config --local gpg.format x509
git config --local gitsign.clientID trusted-artifact-signer
```

Crie e commit um arquivo. O navegador será aberto para autenticação com o RHBK.
```
echo tssc > tssc.ok
git add .
git commit -S -m "Test of a signed commit"
```

Sete as variáveis com e-mail do responsável pelo commit e issuer url do RHBK:
```
SIGNING_EMAIL_ADDR=tpa-admin@example.com 
OIDC_ISSUER_URL="https://$(oc get route -n tssc-rhbk -o yaml -l app=keycloak -o json | jq -r '.items[0].spec.host')/realms/tssc" 
```

Realize a validação de que o commit foi assinado:
```
gitsign initialize --mirror "$TUF_URL" --root "$TUF_URL/root.json"
gitsign verify --certificate-identity=$SIGNING_EMAIL_ADDR --certificate-oidc-issuer=$OIDC_ISSUER_URL HEAD
```

> [!IMPORTANT]  
> Altere SIGNING_EMAIL_ADDR pelo e-mail do usuário do RHBK utilizado no commit.

> [!IMPORTANT]  
> Não prossiga caso ocorram erros para realizar a assinatura.

O resultado deverá ser similar ao abaixo:

```
tlog index: 0
gitsign: Signature made using certificate ID 0xab04894370ed713edb18197581a98fc454af2b74 | CN=Fulcio Intermediate CA,O=Red Hat Consulting,C=BR
gitsign: Good signature from [tpa-admin@example.com](https://tssc-rhbk.apps.cluster-52k9v.dyn.redhatworkshops.io/realms/tssc)
Validated Git signature: true
Validated Rekor entry: true
Validated Certificate claims: true
```

#### Assinar uma imagem

> [!IMPORTANT]  
> Serão necessárias as ferramentas `cosign`, `rekor-cli` e `podman`
> Fonte: https://docs.redhat.com/pt-br/documentation/red_hat_trusted_artifact_signer/1.5/secure-signing_and_verifying_containers_by_using_cosign_from_the_command_line_interface

Crie e faça o push de uma imagem de container
```
echo "FROM scratch" > ./tmp.Dockerfile
podman build . -f ./tmp.Dockerfile -t ttl.sh/rhtas/test-image:1h
podman push ttl.sh/rhtas/test-image:1h
```

Assine a Imagem. O navegador será aberto para autenticação com o RHBK.
```
cosign sign --oidc-client-id trusted-artifact-signer ttl.sh/rhtas/test-image:1h
```

Remova o arquivo temporário
```
rm ./tmp.Dockerfile
```

Sete as variáveis com e-mail do responsável pela assinatura e issuer url do RHBK:
```
SIGNING_EMAIL_ADDR=tpa-admin@example.com 
OIDC_ISSUER_URL="https://$(oc get route -n tssc-rhbk -o yaml -l app=keycloak -o json | jq -r '.items[0].spec.host')/realms/tssc" 
```

Verifique a imagem assinada
```
cosign verify --certificate-identity=SIGNING_EMAIL_ADDR --certificate-oidc-issuer=OIDC_ISSUER_URL test-image:1h
```

> [!IMPORTANT]  
> Altere SIGNING_EMAIL_ADDR pelo e-mail do usuário do RHBK utilizado no commit.

> [!IMPORTANT]  
> Não prossiga caso ocorram erros para realizar a assinatura.

O resultado deverá ser similar ao abaixo:

```
COMPLETAR
```

Consulte o rekor log:
```
export REKOR_URL=$(oc get rekor -o jsonpath='{.items[0].status.url}' -n trusted-artifact-signer)
rekor-cli get --log-index 0 --rekor_server $REKOR_URL --format json | jq
rekor-cli get --log-index 1 --rekor_server $REKOR_URL --format json | jq
rekor-cli search --email $SIGNING_EMAIL_ADDR --rekor_server $REKOR_URL --format json | jq
```

## Instalação do Red Hat Openshift Pipelines Operator

```
envsubst < operator/1-subscription.yaml | oc apply -f -
```

Continua ...