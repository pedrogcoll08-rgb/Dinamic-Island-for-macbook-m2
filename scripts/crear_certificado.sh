#!/bin/bash
# OPCIONAL. Crea un certificado de firma LOCAL («IslaDinamica Local») en tu llavero. Con él, los permisos que concedes a Isla
# (Calendarios, Accesibilidad…) se conservan al recompilar; sin él, macOS los pide de nuevo tras cada compilación.
# No sale de tu Mac ni se sube a ningún sitio.
set -e
ID="IslaDinamica Local"
if security find-identity -p codesigning 2>/dev/null | grep -q "$ID"; then echo "Ya existe «$ID»."; exit 0; fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/c.cnf" <<'CNF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=IslaDinamica Local
[ext]
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
basicConstraints=critical,CA:false
CNF
PASS=$(uuidgen)
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$T/k.pem" -out "$T/c.pem" -days 3650 -config "$T/c.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$T/k.pem" -in "$T/c.pem" -out "$T/i.p12" -passout "pass:$PASS" -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1
security import "$T/i.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$PASS" -T /usr/bin/codesign
echo "Certificado «$ID» creado. Ejecuta ./install.sh otra vez para firmar con él."
